package pac

import (
	"fmt"
	"net"
	"net/http"
	"net/url"
	"os/exec"
	"strings"
	"sync"
	"time"

	"outline-craft/bridge/internal/config"
)

// Server serves a dynamic Proxy Auto-Config (PAC) script on 127.0.0.1:<port>/proxy.pac.
// Only domains matching enabled rules route through the local Outline HTTP/SOCKS5 proxy;
// everything else returns DIRECT so normal internet traffic bypasses the VPN.
type Server struct {
	mu          sync.RWMutex
	rules       []config.DomainRule
	httpPort    int
	socksPort   int
	port        int
	srv         *http.Server
	ln          net.Listener
	savedStates []savedProxyState
}

type savedProxyState struct {
	service string
	enabled bool
	url     string
}

func NewServer(httpPort, socksPort int, rules []config.DomainRule) *Server {
	return &Server{
		httpPort:  httpPort,
		socksPort: socksPort,
		rules:     append([]config.DomainRule(nil), rules...),
	}
}

func (s *Server) SetRules(rules []config.DomainRule) {
	s.mu.Lock()
	s.rules = append([]config.DomainRule(nil), rules...)
	s.mu.Unlock()
}

func (s *Server) Port() int {
	return s.port
}

func (s *Server) URL() string {
	return fmt.Sprintf("http://127.0.0.1:%d/proxy.pac", s.port)
}

func (s *Server) Start(preferredPort int) error {
	ln, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", preferredPort))
	if err != nil {
		ln, err = net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			return fmt.Errorf("failed to start PAC server: %w", err)
		}
	}
	s.ln = ln
	s.port = ln.Addr().(*net.TCPAddr).Port

	mux := http.NewServeMux()
	mux.HandleFunc("/proxy.pac", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/x-ns-proxy-autoconfig")
		w.Header().Set("Cache-Control", "no-store, no-cache, must-revalidate")
		_, _ = w.Write([]byte(s.GeneratePAC()))
	})

	s.srv = &http.Server{
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
	}
	go func() {
		_ = s.srv.Serve(ln)
	}()
	return nil
}

func (s *Server) Stop() error {
	s.RestoreSystemProxy()
	if s.srv != nil {
		return s.srv.Close()
	}
	return nil
}

// GeneratePAC builds a strict domain-matching PAC script.
// Exact rules (example.com) match only example.com.
// Wildcard rules (*.example.com) match subdomains (e.g. api.example.com, a.b.example.com)
// and never collide with unrelated suffixes (e.g. myexample.com).
func (s *Server) GeneratePAC() string {
	s.mu.RLock()
	rules := append([]config.DomainRule(nil), s.rules...)
	httpPort := s.httpPort
	socksPort := s.socksPort
	s.mu.RUnlock()

	var exactList []string
	var suffixList []string

	for _, r := range rules {
		if !r.Enabled {
			continue
		}
		norm := config.NormalizeDomain(r.Pattern)
		if norm == "" {
			continue
		}
		if strings.HasPrefix(norm, "*.") {
			base := strings.TrimPrefix(norm, "*.")
			suffixList = append(suffixList, fmt.Sprintf("%q", "."+base))
		} else {
			exactList = append(exactList, fmt.Sprintf("%q", norm))
		}
	}

	proxyDirective := fmt.Sprintf("PROXY 127.0.0.1:%d; SOCKS5 127.0.0.1:%d", httpPort, socksPort)
	return fmt.Sprintf(`// Managed by Tadar - Domain-Based Split Tunnel PAC
function FindProxyForURL(url, host) {
  var h = host.toLowerCase().replace(/\.$/, "");
  if (isPlainHostName(h) || h === "localhost" || h === "127.0.0.1" || h === "::1") {
    return "DIRECT";
  }

  var exact = [%s];
  for (var i = 0; i < exact.length; i++) {
    if (h === exact[i]) {
      return %q;
    }
  }

  var suffixes = [%s];
  for (var j = 0; j < suffixes.length; j++) {
    var suf = suffixes[j];
    if (h.length > suf.length && h.slice(h.length - suf.length) === suf) {
      return %q;
    }
  }

  return "DIRECT";
}
`, strings.Join(exactList, ", "), proxyDirective, strings.Join(suffixList, ", "), proxyDirective)
}

// ApplySystemProxy sets macOS Auto-Proxy URL on active network services, saving previous settings.
func (s *Server) ApplySystemProxy() ([]string, error) {
	services, err := listActiveNetworkServices()
	if err != nil {
		return nil, err
	}
	if len(services) == 0 {
		return nil, fmt.Errorf("no active macOS network services found")
	}

	pacURL := s.URL()
	var applied []string
	var saved []savedProxyState
	var lastErr error

	for _, svc := range services {
		prevEnabled, prevURL := readAutoProxyState(svc)
		// Left over from a session that never cleaned up: do not restore it later.
		if isDeadLocalPAC(prevURL) {
			prevEnabled, prevURL = false, ""
		}
		if out, err := exec.Command("/usr/sbin/networksetup", "-setautoproxyurl", svc, pacURL).CombinedOutput(); err != nil {
			detail := strings.TrimSpace(string(out))
			if detail != "" {
				lastErr = fmt.Errorf("%s: %s", svc, detail)
			} else {
				lastErr = fmt.Errorf("%s: %w", svc, err)
			}
			continue
		}
		saved = append(saved, savedProxyState{
			service: svc,
			enabled: prevEnabled,
			url:     prevURL,
		})
		if out, err := exec.Command("/usr/sbin/networksetup", "-setautoproxystate", svc, "on").CombinedOutput(); err != nil {
			detail := strings.TrimSpace(string(out))
			if detail != "" {
				lastErr = fmt.Errorf("%s: %s", svc, detail)
			} else {
				lastErr = fmt.Errorf("%s: %w", svc, err)
			}
			continue
		}
		applied = append(applied, svc)
	}

	s.mu.Lock()
	s.savedStates = saved
	s.mu.Unlock()

	if len(applied) == 0 {
		if lastErr != nil {
			return nil, fmt.Errorf("failed to configure macOS Auto-Proxy: %w", lastErr)
		}
		return nil, fmt.Errorf("failed to configure macOS Auto-Proxy on active network services (may require admin privileges)")
	}
	return applied, nil
}

// RestoreSystemProxy restores previous macOS Auto-Proxy settings for all modified services.
func (s *Server) RestoreSystemProxy() {
	s.mu.Lock()
	saved := s.savedStates
	s.savedStates = nil
	s.mu.Unlock()

	for _, st := range saved {
		if st.enabled && st.url != "" {
			_ = exec.Command("/usr/sbin/networksetup", "-setautoproxyurl", st.service, st.url).Run()
			_ = exec.Command("/usr/sbin/networksetup", "-setautoproxystate", st.service, "on").Run()
		} else {
			_ = exec.Command("/usr/sbin/networksetup", "-setautoproxystate", st.service, "off").Run()
		}
	}
}

// RefreshSystemProxy forces macOS to re-fetch the PAC URL by toggling or re-applying the URL with a cache-busting query.
func (s *Server) RefreshSystemProxy() {
	s.mu.RLock()
	saved := append([]savedProxyState(nil), s.savedStates...)
	s.mu.RUnlock()

	if len(saved) == 0 {
		return
	}
	busted := fmt.Sprintf("%s?v=%d", s.URL(), time.Now().UnixNano())
	for _, st := range saved {
		_ = exec.Command("/usr/sbin/networksetup", "-setautoproxyurl", st.service, busted).Run()
		_ = exec.Command("/usr/sbin/networksetup", "-setautoproxystate", st.service, "on").Run()
	}
}

func listActiveNetworkServices() ([]string, error) {
	out, err := exec.Command("/usr/sbin/networksetup", "-listallnetworkservices").Output()
	if err != nil {
		return nil, err
	}
	var services []string
	for _, line := range strings.Split(string(out), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "An asterisk") || strings.HasPrefix(line, "*") {
			continue
		}
		// Only configure services that currently have an IP address (active interface).
		infoOut, err := exec.Command("/usr/sbin/networksetup", "-getinfo", line).Output()
		if err != nil {
			continue
		}
		if hasActiveIPAddress(string(infoOut)) {
			services = append(services, line)
		}
	}
	return services, nil
}

// hasActiveIPAddress parses `networksetup -getinfo` line-by-line so that
// "IPv6 IP address: none" does not falsely disqualify an active IPv4 service.
func hasActiveIPAddress(info string) bool {
	for _, line := range strings.Split(info, "\n") {
		trimmed := strings.TrimSpace(line)
		for _, prefix := range []string{"IP address: ", "IPv6 IP address: "} {
			if strings.HasPrefix(trimmed, prefix) {
				addr := strings.TrimSpace(strings.TrimPrefix(trimmed, prefix))
				if addr != "" && !strings.EqualFold(addr, "none") {
					return true
				}
			}
		}
	}
	return false
}

// isDeadLocalPAC reports whether pacURL is a loopback PAC that nothing serves.
func isDeadLocalPAC(pacURL string) bool {
	u, err := url.Parse(pacURL)
	if err != nil || u.Hostname() != "127.0.0.1" || u.Path != "/proxy.pac" {
		return false
	}
	conn, err := net.DialTimeout("tcp", u.Host, time.Second)
	if err != nil {
		return true
	}
	_ = conn.Close()
	return false
}

func readAutoProxyState(service string) (bool, string) {
	out, err := exec.Command("/usr/sbin/networksetup", "-getautoproxyurl", service).Output()
	if err != nil {
		return false, ""
	}
	enabled := false
	urlStr := ""
	for _, line := range strings.Split(string(out), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "URL: ") {
			urlStr = strings.TrimPrefix(line, "URL: ")
			if urlStr == "(null)" {
				urlStr = ""
			}
		} else if strings.HasPrefix(line, "Enabled: ") {
			enabled = strings.EqualFold(strings.TrimPrefix(line, "Enabled: "), "Yes")
		}
	}
	return enabled, urlStr
}
