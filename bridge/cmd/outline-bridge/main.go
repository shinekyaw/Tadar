package main

import (
	"bufio"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"

	outlinedns "golang.getoutline.org/sdk/dns"
	"golang.getoutline.org/sdk/transport"
	"golang.getoutline.org/sdk/x/configurl"
	"golang.getoutline.org/sdk/x/connectivity"

	"outline-craft/bridge/internal/config"
	"outline-craft/bridge/internal/dns"
	"outline-craft/bridge/internal/ipc"
	"outline-craft/bridge/internal/pac"
	"outline-craft/bridge/internal/proxy"
	"outline-craft/bridge/internal/tunnel"
)

const defaultHTTPPort = 17890

type Engine struct {
	mu             sync.Mutex
	state          ipc.ConnectionState
	mode           ipc.EngineMode
	serverInfo     *config.ServerInfo
	domains        []config.DomainRule
	appliedSvcs    []string
	connectedAt    int64
	errorMessage   string
	connectivityOK bool
	latencyMs      int64
	watchProxy     bool
	proxyWarning   string

	pool           *dns.FakeIPPool
	counter        *proxy.TrafficCounter
	dialer         transport.StreamDialer
	packetListener transport.PacketListener
	socksServer    *proxy.SOCKS5Server
	httpServer     *proxy.HTTPServer
	pacServer      *pac.Server
	dnsServer      *dns.Server
	utunEngine     *tunnel.UtunEngine

	statsStopCh chan struct{}
	writeMu     sync.Mutex
	writer      io.Writer
}

func NewEngine(w io.Writer) *Engine {
	return &Engine{
		state:   ipc.StateDisconnected,
		mode:    ipc.ModePAC,
		pool:    dns.NewFakeIPPool(),
		counter: &proxy.TrafficCounter{},
		writer:  w,
	}
}

func (e *Engine) writeJSON(v any) {
	b, err := json.Marshal(v)
	if err != nil {
		return
	}
	e.writeMu.Lock()
	defer e.writeMu.Unlock()
	_, _ = e.writer.Write(append(b, '\n'))
}

func (e *Engine) emitEvent(name string, data any) {
	e.writeJSON(ipc.Event{Event: name, Data: data})
}

func (e *Engine) log(level, message string) {
	e.emitEvent("log", map[string]any{
		"timestamp": time.Now().UTC().Format(time.RFC3339),
		"level":     level,
		"message":   message,
	})
}

func (e *Engine) setState(st ipc.ConnectionState, errMsg string) {
	e.mu.Lock()
	e.state = st
	e.errorMessage = errMsg
	e.mu.Unlock()
	e.emitEvent("state_changed", e.statusSnapshot())
}

func (e *Engine) statusSnapshot() ipc.StatusSnapshot {
	e.mu.Lock()
	defer e.mu.Unlock()

	activeDomains := 0
	for _, d := range e.domains {
		if d.Enabled {
			activeDomains++
		}
	}
	snap := ipc.StatusSnapshot{
		State:          e.state,
		Mode:           e.mode,
		Server:         e.serverInfo,
		AppliedService: append([]string(nil), e.appliedSvcs...),
		ActiveDomains:  activeDomains,
		FakeIPMappings: e.pool.Count(),
		Stats:          e.counter.Snapshot(),
		ConnectedAt:    e.connectedAt,
		ErrorMessage:   e.errorMessage,
		IsRoot:         os.Geteuid() == 0,
		ConnectivityOK: e.connectivityOK,
		LatencyMs:      e.latencyMs,
		ProxyWarning:   e.proxyWarning,
	}
	if e.socksServer != nil {
		snap.SOCKSPort = e.socksServer.Port()
	}
	if e.httpServer != nil {
		snap.HTTPPort = e.httpServer.Port()
	}
	if e.pacServer != nil {
		snap.PACPort = e.pacServer.Port()
		snap.PACURL = e.pacServer.URL()
	}
	if e.dnsServer != nil {
		snap.DNSPort = e.dnsServer.Port()
	}
	if e.utunEngine != nil {
		snap.UtunInterface = e.utunEngine.InterfaceName()
	}
	return snap
}

func (e *Engine) connect(params ipc.ConnectParams) error {
	// Tear down any prior active session cleanly.
	e.disconnect()

	mode := params.Mode
	if mode == "" {
		if os.Geteuid() == 0 {
			mode = ipc.ModeUtun
		} else {
			mode = ipc.ModePAC
		}
	}

	e.mu.Lock()
	e.mode = mode
	e.domains = append([]config.DomainRule(nil), params.Domains...)
	e.connectivityOK = false
	e.latencyMs = 0
	e.mu.Unlock()

	e.setState(ipc.StateConnecting, "")
	e.log("info", fmt.Sprintf("Parsing access key (split-tunnel mode: %s)...", mode))

	parseCtx, cancelParse := context.WithTimeout(context.Background(), 15*time.Second)
	resolved, err := config.ParseAccessKey(parseCtx, params.AccessKey)
	cancelParse()
	if err != nil {
		e.setState(ipc.StateError, err.Error())
		return err
	}

	e.mu.Lock()
	e.serverInfo = &resolved.Info
	e.mu.Unlock()
	e.log("info", fmt.Sprintf("Configured server %s:%d (%s) [%s]", resolved.Info.Host, resolved.Info.Port, resolved.Info.Method, resolved.RawKeyRedacted))

	// Construct official Outline SDK StreamDialer and PacketListener via configurl.
	providers := configurl.NewDefaultProviders()
	buildCtx, cancelBuild := context.WithTimeout(context.Background(), 10*time.Second)
	dialer, err := providers.NewStreamDialer(buildCtx, resolved.TransportConfig)
	if err != nil {
		cancelBuild()
		msg := fmt.Sprintf("failed to initialize Outline transport: %v", err)
		e.setState(ipc.StateError, msg)
		return fmt.Errorf("%s", msg)
	}
	packetListener, pktErr := providers.NewPacketListener(buildCtx, resolved.TransportConfig)
	cancelBuild()
	if pktErr != nil {
		e.log("warn", fmt.Sprintf("UDP packet listener unavailable (%v); continuing TCP-only", pktErr))
	}

	// Perform a real end-to-end reachability & DNS test through the Outline server.
	testStart := time.Now()
	testCtx, cancelTest := context.WithTimeout(context.Background(), 10*time.Second)
	tcpResolver := outlinedns.NewTCPResolver(dialer, "1.1.1.1:53")
	connErr, testErr := connectivity.TestConnectivityWithResolver(testCtx, tcpResolver, "www.google.com")
	cancelTest()
	latency := time.Since(testStart).Milliseconds()

	connOK := testErr == nil && connErr == nil
	if !connOK {
		detail := "server connectivity check failed"
		if testErr != nil {
			detail = fmt.Sprintf("Could not reach server %s:%d: %v", resolved.Info.Host, resolved.Info.Port, testErr)
		} else if connErr != nil {
			errText := connErr.Error()
			lower := strings.ToLower(errText)
			if strings.Contains(lower, "connection refused") ||
				strings.Contains(lower, "dial tcp") ||
				strings.Contains(lower, "no route to host") ||
				strings.Contains(lower, "network is unreachable") ||
				strings.Contains(lower, "timeout") ||
				strings.Contains(lower, "deadline exceeded") {
				detail = fmt.Sprintf("Could not reach server %s:%d: %s", resolved.Info.Host, resolved.Info.Port, errText)
			} else {
				detail = fmt.Sprintf("Server %s:%d reachable, but DNS/tunnel probe failed: %s", resolved.Info.Host, resolved.Info.Port, errText)
			}
		}
		e.log("warn", detail)
		// Fail honestly instead of pretending to be connected!
		e.setState(ipc.StateError, detail)
		return fmt.Errorf("%s", detail)
	}
	e.log("info", fmt.Sprintf("Outline connectivity verified via remote DNS (%d ms)", latency))

	// Start real local services backed by the Outline SDK transport.
	e.pool.Reset()
	e.counter.Reset()

	proxyDialer := dns.PreferIPv4(dialer)
	socksSrv := proxy.NewSOCKS5Server(proxyDialer, packetListener, e.counter)
	if err := socksSrv.Start(params.SOCKSPort); err != nil {
		e.setState(ipc.StateError, err.Error())
		return err
	}

	// A predictable port lets command-line tools, which ignore the PAC, be
	// pointed at the proxy. Start falls back to a random port if it is taken.
	httpPort := params.HTTPPort
	if httpPort == 0 {
		httpPort = defaultHTTPPort
	}
	httpSrv := proxy.NewHTTPServer(proxyDialer, e.counter)
	if err := httpSrv.Start(httpPort); err != nil {
		_ = socksSrv.Stop()
		e.setState(ipc.StateError, err.Error())
		return err
	}

	dnsSrv := dns.NewServer(e.pool, dialer, params.Domains, func(m string) { e.log("info", m) })
	if err := dnsSrv.Start(params.DNSPort); err != nil {
		_ = socksSrv.Stop()
		_ = httpSrv.Stop()
		e.setState(ipc.StateError, err.Error())
		return err
	}

	pacSrv := pac.NewServer(httpSrv.Port(), socksSrv.Port(), params.Domains)
	if err := pacSrv.Start(params.PACPort); err != nil {
		_ = socksSrv.Stop()
		_ = httpSrv.Stop()
		_ = dnsSrv.Stop()
		e.setState(ipc.StateError, err.Error())
		return err
	}

	e.mu.Lock()
	e.dialer = dialer
	e.packetListener = packetListener
	e.socksServer = socksSrv
	e.httpServer = httpSrv
	e.dnsServer = dnsSrv
	e.pacServer = pacSrv
	e.connectivityOK = true
	e.latencyMs = latency
	e.mu.Unlock()

	var appliedSvcs []string
	if mode == ipc.ModeUtun {
		utunEng := tunnel.NewUtunEngine(e.pool, dialer, packetListener, e.counter, dnsSrv.Port(), func(m string) { e.log("info", m) })
		if err := utunEng.Start(params.Domains); err != nil {
			e.disconnect()
			e.setState(ipc.StateError, err.Error())
			return err
		}
		e.mu.Lock()
		e.utunEngine = utunEng
		e.mu.Unlock()
		appliedSvcs = []string{fmt.Sprintf("utun (%s)", utunEng.InterfaceName())}
	} else if params.ApplySystemRule {
		svcs, err := pacSrv.ApplySystemProxy()
		if err != nil {
			e.log("warn", fmt.Sprintf("System Auto-Proxy not applied: %v (local PAC/SOCKS5/HTTP remain active)", err))
		} else {
			appliedSvcs = svcs
			e.log("info", fmt.Sprintf("Applied split-tunnel PAC on: %s", strings.Join(svcs, ", ")))
		}
	}

	e.mu.Lock()
	e.appliedSvcs = appliedSvcs
	e.watchProxy = mode == ipc.ModePAC && params.ApplySystemRule
	e.connectedAt = time.Now().Unix()
	e.statsStopCh = make(chan struct{})
	stopCh := e.statsStopCh
	e.mu.Unlock()

	go e.statsLoop(stopCh)

	e.setState(ipc.StateConnected, "")
	e.log("info", fmt.Sprintf("Connected (SOCKS5 :%d, HTTP :%d, PAC :%d, DNS :%d)", socksSrv.Port(), httpSrv.Port(), pacSrv.Port(), dnsSrv.Port()))
	return nil
}

func (e *Engine) disconnect() {
	e.mu.Lock()
	prevState := e.state
	stopCh := e.statsStopCh
	e.statsStopCh = nil
	utunEng := e.utunEngine
	pacSrv := e.pacServer
	dnsSrv := e.dnsServer
	httpSrv := e.httpServer
	socksSrv := e.socksServer
	e.utunEngine = nil
	e.pacServer = nil
	e.dnsServer = nil
	e.httpServer = nil
	e.socksServer = nil
	e.dialer = nil
	e.packetListener = nil
	e.appliedSvcs = nil
	e.watchProxy = false
	e.proxyWarning = ""
	e.connectedAt = 0
	e.connectivityOK = false
	e.latencyMs = 0
	e.mu.Unlock()

	if prevState == ipc.StateConnected || prevState == ipc.StateConnecting {
		e.setState(ipc.StateDisconnecting, "")
	}
	if stopCh != nil {
		close(stopCh)
	}
	if utunEng != nil {
		_ = utunEng.Stop()
	}
	if pacSrv != nil {
		_ = pacSrv.Stop()
	}
	if dnsSrv != nil {
		_ = dnsSrv.Stop()
	}
	if httpSrv != nil {
		_ = httpSrv.Stop()
	}
	if socksSrv != nil {
		_ = socksSrv.Stop()
	}
	e.pool.Reset()
	e.setState(ipc.StateDisconnected, "")
}

func (e *Engine) updateDomains(rules []config.DomainRule) error {
	var validated []config.DomainRule
	for _, r := range rules {
		norm, err := config.ValidateDomain(r.Pattern)
		if err != nil {
			return fmt.Errorf("invalid domain %q: %w", r.Pattern, err)
		}
		r.Pattern = norm
		validated = append(validated, r)
	}

	e.mu.Lock()
	e.domains = validated
	dnsSrv := e.dnsServer
	pacSrv := e.pacServer
	utunEng := e.utunEngine
	e.mu.Unlock()

	if dnsSrv != nil {
		dnsSrv.SetRules(validated)
	}
	if pacSrv != nil {
		pacSrv.SetRules(validated)
		pacSrv.RefreshSystemProxy()
	}
	if utunEng != nil {
		if err := utunEng.SyncResolvers(validated); err != nil {
			return err
		}
	}

	e.log("info", fmt.Sprintf("Updated domain rules (%d rules configured)", len(validated)))
	e.emitEvent("state_changed", e.statusSnapshot())
	return nil
}

func (e *Engine) statsLoop(stopCh <-chan struct{}) {
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()
	for tick := 1; ; tick++ {
		select {
		case <-stopCh:
			return
		case <-ticker.C:
			// Another VPN can connect at any time, so keep checking. The first
			// check waits for macOS to publish the settings just applied.
			if tick%3 == 0 {
				e.checkSystemProxy()
			}
			e.emitEvent("stats", e.statusSnapshot())
		}
	}
}

func (e *Engine) checkSystemProxy() {
	e.mu.Lock()
	watch, pacSrv := e.watchProxy, e.pacServer
	e.mu.Unlock()
	if !watch || pacSrv == nil {
		return
	}
	warning := pac.Warning(pacSrv.URL())

	e.mu.Lock()
	// Drop the result if the session ended while we were checking.
	changed := e.pacServer == pacSrv && e.proxyWarning != warning
	if changed {
		e.proxyWarning = warning
	}
	e.mu.Unlock()
	if changed && warning != "" {
		e.log("warn", warning)
	}
}

func (e *Engine) handleRequest(req ipc.Request) ipc.Response {
	switch req.Method {
	case "ping":
		return ipc.Response{
			ID: req.ID,
			OK: true,
			Result: map[string]any{
				"version": "1.0.0",
				"isRoot":  os.Geteuid() == 0,
				"sdk":     "golang.getoutline.org/sdk v0.1.1",
			},
		}

	case "status":
		return ipc.Response{ID: req.ID, OK: true, Result: e.statusSnapshot()}

	case "parse_key":
		var p ipc.ParseKeyParams
		if err := json.Unmarshal(req.Params, &p); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: "invalid parameters"}
		}
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		resolved, err := config.ParseAccessKey(ctx, p.AccessKey)
		cancel()
		if err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: err.Error()}
		}
		return ipc.Response{
			ID: req.ID,
			OK: true,
			Result: map[string]any{
				"info":           resolved.Info,
				"rawKeyRedacted": resolved.RawKeyRedacted,
			},
		}

	case "validate_domain":
		var p ipc.DomainQueryParams
		if err := json.Unmarshal(req.Params, &p); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: "invalid parameters"}
		}
		norm, err := config.ValidateDomain(p.Domain)
		if err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: err.Error()}
		}
		return ipc.Response{
			ID: req.ID,
			OK: true,
			Result: map[string]any{
				"normalized": norm,
				"isWildcard": config.IsWildcard(norm),
				"baseDomain": config.BaseDomain(norm),
			},
		}

	case "connect":
		var p ipc.ConnectParams
		if err := json.Unmarshal(req.Params, &p); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: "invalid connect parameters"}
		}
		if err := e.connect(p); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: err.Error()}
		}
		return ipc.Response{ID: req.ID, OK: true, Result: e.statusSnapshot()}

	case "disconnect":
		e.disconnect()
		return ipc.Response{ID: req.ID, OK: true, Result: e.statusSnapshot()}

	case "update_domains":
		var p ipc.UpdateDomainsParams
		if err := json.Unmarshal(req.Params, &p); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: "invalid domain list"}
		}
		if err := e.updateDomains(p.Domains); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: err.Error()}
		}
		return ipc.Response{ID: req.ID, OK: true, Result: e.statusSnapshot()}

	case "test_domain":
		var p ipc.DomainQueryParams
		if err := json.Unmarshal(req.Params, &p); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: "invalid parameters"}
		}
		e.mu.Lock()
		rules := append([]config.DomainRule(nil), e.domains...)
		e.mu.Unlock()
		matched, rule := config.MatchRules(p.Domain, rules)
		return ipc.Response{
			ID: req.ID,
			OK: true,
			Result: map[string]any{
				"domain":      config.NormalizeDomain(p.Domain),
				"matched":     matched,
				"matchedRule": rule,
				"route":       map[bool]string{true: "VPN", false: "DIRECT"}[matched],
			},
		}

	case "resolve_domain":
		var p ipc.DomainQueryParams
		if err := json.Unmarshal(req.Params, &p); err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: "invalid parameters"}
		}
		e.mu.Lock()
		dialer := e.dialer
		e.mu.Unlock()
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		v4, v6, err := dns.ResolveRemote(ctx, dialer, p.Domain)
		cancel()
		if err != nil {
			return ipc.Response{ID: req.ID, OK: false, Error: err.Error()}
		}
		return ipc.Response{
			ID: req.ID,
			OK: true,
			Result: map[string]any{
				"domain": config.NormalizeDomain(p.Domain),
				"ipv4":   v4,
				"ipv6":   v6,
			},
		}

	case "cleanup":
		tunnel.CleanupManagedResolvers()
		return ipc.Response{ID: req.ID, OK: true}

	case "shutdown":
		e.disconnect()
		return ipc.Response{ID: req.ID, OK: true}

	default:
		return ipc.Response{ID: req.ID, OK: false, Error: fmt.Sprintf("unknown method %q", req.Method)}
	}
}

func runStreamSession(r io.Reader, w io.Writer) {
	eng := NewEngine(w)
	defer eng.disconnect()

	scanner := bufio.NewScanner(r)
	scanner.Buffer(make([]byte, 0, 64*1024), 4*1024*1024)

	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		var req ipc.Request
		if err := json.Unmarshal([]byte(line), &req); err != nil {
			eng.writeJSON(ipc.Response{ID: "", OK: false, Error: "malformed JSON request"})
			continue
		}
		resp := eng.handleRequest(req)
		eng.writeJSON(resp)
		if req.Method == "shutdown" {
			return
		}
	}
}

func main() {
	socketPath := flag.String("socket", "", "Unix domain socket path for privileged utun helper mode")
	cleanupOnly := flag.Bool("cleanup", false, "Remove any managed /etc/resolver entries left by Tadar and exit")
	flag.Parse()

	if *cleanupOnly {
		tunnel.CleanupManagedResolvers()
		return
	}

	// When the app quits, our stdout pipe closes. Without this, the next status
	// write raises SIGPIPE and kills us before the system proxy is restored.
	signal.Ignore(syscall.SIGPIPE)

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)

	if *socketPath != "" {
		_ = os.Remove(*socketPath)
		ln, err := net.Listen("unix", *socketPath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "failed to listen on unix socket %s: %v\n", *socketPath, err)
			os.Exit(1)
		}
		_ = os.Chmod(*socketPath, 0666)
		defer os.Remove(*socketPath)
		defer tunnel.CleanupManagedResolvers()

		go func() {
			<-sigCh
			_ = ln.Close()
			tunnel.CleanupManagedResolvers()
			os.Exit(0)
		}()

		conn, err := ln.Accept()
		if err != nil {
			os.Exit(1)
		}
		defer conn.Close()
		runStreamSession(conn, conn)
		return
	}

	// Default stdio JSON-RPC mode.
	go func() {
		<-sigCh
		tunnel.CleanupManagedResolvers()
		os.Exit(0)
	}()
	runStreamSession(os.Stdin, os.Stdout)
}
