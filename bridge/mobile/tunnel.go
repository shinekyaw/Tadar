// Package mobile provides a platform-neutral Outline SDK + Fake-IP + go-tun2socks
// packet tunnel engine suitable for:
//   - macOS NEPacketTunnelProvider (compiled to .xcframework via gomobile bind)
//   - Android VpnService (compiled to .aar via gomobile bind)
//
// It intentionally avoids OS-specific APIs (/etc/resolver, networksetup, water TUN),
// communicating solely via raw IP packets, JSON strings, and callback interfaces.
package mobile

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/OutlineFoundation/go-tun2socks/core"
	mdns "github.com/miekg/dns"
	outlinedns "golang.getoutline.org/sdk/dns"
	"golang.getoutline.org/sdk/transport"
	"golang.getoutline.org/sdk/x/configurl"
	"golang.getoutline.org/sdk/x/connectivity"
	"golang.org/x/net/dns/dnsmessage"

	"outline-craft/bridge/internal/config"
	"outline-craft/bridge/internal/dns"
	"outline-craft/bridge/internal/proxy"
)

const (
	defaultFakeTTL = 30
	udpIdleTimeout = 45 * time.Second
)

// PacketWriter receives outbound IP packets produced by the lwIP stack so the host
// OS tunnel (macOS NEPacketTunnelFlow or Android VpnService FileOutputStream) can
// inject them back into the device network stack.
type PacketWriter interface {
	WritePacket(packet []byte) error
}

// EventListener receives lifecycle and diagnostic events from the Go engine.
type EventListener interface {
	OnStateChange(state string, message string)
	OnLog(level string, message string)
}

// TunnelConfig constants exported for Swift / Kotlin tunnel setup.
func FakeIPv4Subnet() string  { return "198.18.0.0" }
func FakeIPv4CIDR() string    { return dns.FakeIPv4CIDR }
func FakeIPv4Mask() string    { return dns.FakeIPv4Mask }
func FakeIPv4Gateway() string { return dns.FakeIPv4GW }
func FakeIPv4Client() string  { return "198.18.0.2" }

func FakeIPv6Subnet() string  { return "fd00:198:18::" }
func FakeIPv6CIDR() string    { return dns.FakeIPv6CIDR }
func FakeIPv6Gateway() string { return dns.FakeIPv6GW }
func FakeIPv6Client() string  { return "fd00:198:18::2" }
func FakeIPv6Prefix() int     { return 64 }

// globalOutputMu guards go-tun2socks's package-global lwIP handler registration.
var (
	globalOutputMu sync.Mutex
	activeSession  *TunnelSession
)

// TunnelSession owns one Outline SDK split-tunnel packet session.
type TunnelSession struct {
	writer   PacketWriter
	listener EventListener

	mu             sync.RWMutex
	running        bool
	connectedAt    int64
	rules          []config.DomainRule
	pool           *dns.FakeIPPool
	counter        *proxy.TrafficCounter
	dialer         transport.StreamDialer
	packetListener transport.PacketListener
	remoteResolver outlinedns.Resolver
	lwip           core.LWIPStack
	udpSessions    map[core.UDPConn]*udpSession
	udpMu          sync.Mutex
	serverInfo     *config.ServerInfo
	upstreamDNS    string
	latencyMs      int64
}

type udpSession struct {
	remote    net.PacketConn
	fakeIPMap map[string]net.IP
	mu        sync.Mutex
}

// NewTunnelSession constructs a packet-tunnel session with host callbacks.
func NewTunnelSession(writer PacketWriter, listener EventListener) *TunnelSession {
	return &TunnelSession{
		writer:      writer,
		listener:    listener,
		pool:        dns.NewFakeIPPool(),
		counter:     &proxy.TrafficCounter{},
		udpSessions: make(map[core.UDPConn]*udpSession),
		upstreamDNS: "1.1.1.1:53",
	}
}

// SetUpstreamDNS overrides the fallback DNS server (host:port) used for
// non-matching domain queries that still reach the tunnel DNS listener.
func (s *TunnelSession) SetUpstreamDNS(hostPort string) {
	trimmed := strings.TrimSpace(hostPort)
	if trimmed == "" {
		return
	}
	if _, _, err := net.SplitHostPort(trimmed); err != nil {
		trimmed = net.JoinHostPort(trimmed, "53")
	}
	s.mu.Lock()
	s.upstreamDNS = trimmed
	s.mu.Unlock()
}

// ParseAccessKeyJSON validates and parses an ss://, ssconf://, YAML/JSON, or SDK configurl key.
// Returns JSON containing redacted display metadata (never raw credentials).
func ParseAccessKeyJSON(rawKey string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	resolved, err := config.ParseAccessKey(ctx, rawKey)
	if err != nil {
		return "", err
	}
	payload := map[string]any{
		"info":           resolved.Info,
		"rawKeyRedacted": resolved.RawKeyRedacted,
	}
	b, err := json.Marshal(payload)
	if err != nil {
		return "", err
	}
	return string(b), nil
}

// Start initializes the Outline SDK transport, verifies remote DNS connectivity,
// and prepares the lwIP stack to process raw IP packets via WritePacket.
func (s *TunnelSession) Start(accessKey string, domainsJSON string) error {
	s.Stop()
	s.emitState("connecting", "")

	rules, err := decodeDomainRules(domainsJSON)
	if err != nil {
		s.emitState("error", err.Error())
		return err
	}

	parseCtx, cancelParse := context.WithTimeout(context.Background(), 15*time.Second)
	resolved, err := config.ParseAccessKey(parseCtx, accessKey)
	cancelParse()
	if err != nil {
		s.emitState("error", err.Error())
		return err
	}

	providers := configurl.NewDefaultProviders()
	buildCtx, cancelBuild := context.WithTimeout(context.Background(), 10*time.Second)
	dialer, err := providers.NewStreamDialer(buildCtx, resolved.TransportConfig)
	if err != nil {
		cancelBuild()
		msg := fmt.Sprintf("failed to initialize Outline transport: %v", err)
		s.emitState("error", msg)
		return errors.New(msg)
	}
	packetListener, pktErr := providers.NewPacketListener(buildCtx, resolved.TransportConfig)
	cancelBuild()
	if pktErr != nil {
		s.emitLog("warn", fmt.Sprintf("UDP packet listener unavailable (%v); continuing TCP-only", pktErr))
	}

	// Verify real tunnel reachability via remote DNS before reporting connected.
	testStart := time.Now()
	remoteResolver := outlinedns.NewTCPResolver(dialer, "1.1.1.1:53")
	testCtx, cancelTest := context.WithTimeout(context.Background(), 10*time.Second)
	connErr, testErr := connectivity.TestConnectivityWithResolver(testCtx, remoteResolver, "www.google.com")
	cancelTest()
	if testErr != nil || connErr != nil {
		detail := "server connectivity check failed"
		if testErr != nil {
			detail = fmt.Sprintf("Could not reach server %s:%d: %v", resolved.Info.Host, resolved.Info.Port, testErr)
		} else {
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
				detail = fmt.Sprintf("Server %s:%d reachable, but DNS probe failed: %s", resolved.Info.Host, resolved.Info.Port, errText)
			}
		}
		s.emitState("error", detail)
		return errors.New(detail)
	}
	latencyMs := time.Since(testStart).Milliseconds()

	s.pool.Reset()
	s.counter.Reset()

	lwip := core.NewLWIPStack()

	s.mu.Lock()
	s.rules = rules
	s.dialer = dialer
	s.packetListener = packetListener
	s.remoteResolver = remoteResolver
	s.lwip = lwip
	s.serverInfo = &resolved.Info
	s.connectedAt = time.Now().Unix()
	s.latencyMs = latencyMs
	s.running = true
	s.mu.Unlock()

	globalOutputMu.Lock()
	activeSession = s
	core.RegisterTCPConnHandler(&sessionTCPHandler{})
	core.RegisterUDPConnHandler(&sessionUDPHandler{})
	core.RegisterOutputFn(func(data []byte) (int, error) {
		globalOutputMu.Lock()
		sess := activeSession
		globalOutputMu.Unlock()
		if sess == nil || sess.writer == nil {
			return 0, errors.New("packet writer unavailable")
		}
		// Copy slice because lwIP reuses internal buffers after Write returns.
		cp := make([]byte, len(data))
		copy(cp, data)
		if err := sess.writer.WritePacket(cp); err != nil {
			return 0, err
		}
		return len(cp), nil
	})
	globalOutputMu.Unlock()

	s.emitLog("info", fmt.Sprintf("Outline packet tunnel verified (%d ms, %d rules)", latencyMs, countEnabled(rules)))
	s.emitState("connected", "")
	return nil
}

// Stop tears down the active lwIP stack, UDP sessions, and Fake-IP state.
func (s *TunnelSession) Stop() {
	s.mu.Lock()
	if !s.running {
		s.mu.Unlock()
		return
	}
	s.running = false
	lwip := s.lwip
	s.lwip = nil
	s.dialer = nil
	s.packetListener = nil
	s.remoteResolver = nil
	s.connectedAt = 0
	s.latencyMs = 0
	s.mu.Unlock()

	globalOutputMu.Lock()
	if activeSession == s {
		activeSession = nil
	}
	globalOutputMu.Unlock()

	s.udpMu.Lock()
	sessions := make([]core.UDPConn, 0, len(s.udpSessions))
	for c := range s.udpSessions {
		sessions = append(sessions, c)
	}
	s.udpMu.Unlock()
	for _, c := range sessions {
		s.closeUDPSession(c)
	}

	if lwip != nil {
		_ = lwip.Close()
	}
	s.emitState("disconnected", "")
}

// WritePacket feeds an inbound IPv4/IPv6 packet from the OS TUN interface into lwIP.
func (s *TunnelSession) WritePacket(packet []byte) error {
	if len(packet) == 0 {
		return nil
	}
	s.mu.RLock()
	running := s.running
	lwip := s.lwip
	s.mu.RUnlock()
	if !running || lwip == nil {
		return errors.New("tunnel session is not running")
	}
	_, err := lwip.Write(packet)
	return err
}

// UpdateDomainsJSON hot-reloads active domain split-tunnel rules without reconnecting.
func (s *TunnelSession) UpdateDomainsJSON(domainsJSON string) error {
	rules, err := decodeDomainRules(domainsJSON)
	if err != nil {
		return err
	}
	s.mu.Lock()
	s.rules = rules
	s.mu.Unlock()
	s.emitLog("info", fmt.Sprintf("Hot-reloaded %d enabled domain rules", countEnabled(rules)))
	return nil
}

// HandleDNSQuery processes a raw DNS wire-format query:
//   - Matching domains return synthetic Fake-IP A/AAAA records mapped in FakeIPPool.
//   - HTTPS/SVCB queries for matching domains return empty NOERROR to prevent ECH/IP bypass.
//   - Other query types for matching domains resolve remotely through the Outline tunnel.
//   - Non-matching domains forward to the configured upstream DNS resolver.
func (s *TunnelSession) HandleDNSQuery(query []byte) ([]byte, error) {
	req := new(mdns.Msg)
	if err := req.Unpack(query); err != nil {
		return nil, fmt.Errorf("invalid DNS query: %w", err)
	}

	resp := new(mdns.Msg)
	resp.SetReply(req)
	resp.RecursionAvailable = true

	if len(req.Question) == 0 {
		return resp.Pack()
	}

	q := req.Question[0]
	domain := config.NormalizeDomain(q.Name)

	s.mu.RLock()
	rules := append([]config.DomainRule(nil), s.rules...)
	remoteResolver := s.remoteResolver
	upstream := s.upstreamDNS
	s.mu.RUnlock()

	matched, _ := config.MatchRules(domain, rules)
	if matched {
		switch q.Qtype {
		case mdns.TypeA:
			fakeIP := s.pool.AllocateIPv4(domain)
			resp.Answer = append(resp.Answer, &mdns.A{
				Hdr: mdns.RR_Header{Name: q.Name, Rrtype: mdns.TypeA, Class: mdns.ClassINET, Ttl: defaultFakeTTL},
				A:   fakeIP.To4(),
			})
			return resp.Pack()
		case mdns.TypeAAAA:
			fakeIP := s.pool.AllocateIPv6(domain)
			resp.Answer = append(resp.Answer, &mdns.AAAA{
				Hdr:  mdns.RR_Header{Name: q.Name, Rrtype: mdns.TypeAAAA, Class: mdns.ClassINET, Ttl: defaultFakeTTL},
				AAAA: fakeIP.To16(),
			})
			return resp.Pack()
		case mdns.TypeHTTPS, mdns.TypeSVCB:
			return resp.Pack()
		default:
			if remoteResolver != nil {
				if remoteResp, err := queryRemoteDNS(remoteResolver, q); err == nil {
					remoteResp.Id = req.Id
					return remoteResp.Pack()
				}
			}
		}
	}

	if upstream == "" {
		upstream = "1.1.1.1:53"
	}
	client := &mdns.Client{Timeout: 4 * time.Second}
	upResp, _, err := client.Exchange(req, upstream)
	if err != nil {
		resp.Rcode = mdns.RcodeServerFailure
		return resp.Pack()
	}
	upResp.Id = req.Id
	return upResp.Pack()
}

// ResolveDomainJSON resolves A/AAAA records for domain remotely through the Outline tunnel.
func (s *TunnelSession) ResolveDomainJSON(domain string) (string, error) {
	s.mu.RLock()
	dialer := s.dialer
	s.mu.RUnlock()
	if dialer == nil {
		return "", errors.New("not connected to an Outline server")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	ipv4, ipv6, err := dns.ResolveRemote(ctx, dialer, domain)
	if err != nil {
		return "", err
	}
	b, err := json.Marshal(map[string]any{
		"domain": config.NormalizeDomain(domain),
		"ipv4":   ipv4,
		"ipv6":   ipv6,
	})
	if err != nil {
		return "", err
	}
	return string(b), nil
}

// StatsJSON returns a JSON snapshot compatible with the Swift BridgeStatusSnapshot model.
func (s *TunnelSession) StatsJSON() string {
	s.mu.RLock()
	state := "disconnected"
	if s.running {
		state = "connected"
	}
	activeDomains := countEnabled(s.rules)
	connectedAt := s.connectedAt
	latencyMs := s.latencyMs
	fakeMappings := s.pool.Count()
	stats := s.counter.Snapshot()
	s.mu.RUnlock()

	snap := map[string]any{
		"state":          state,
		"mode":           "utun",
		"activeDomains":  activeDomains,
		"fakeIpMappings": fakeMappings,
		"stats":          stats,
		"connectedAt":    connectedAt,
		"isRoot":         false,
		"connectivityOk": state == "connected",
		"latencyMs":      latencyMs,
	}
	b, _ := json.Marshal(snap)
	return string(b)
}

func (s *TunnelSession) emitState(state, message string) {
	if s.listener != nil {
		s.listener.OnStateChange(state, message)
	}
}

func (s *TunnelSession) emitLog(level, message string) {
	if s.listener != nil {
		s.listener.OnLog(level, message)
	}
}

func (s *TunnelSession) closeUDPSession(conn core.UDPConn) {
	s.udpMu.Lock()
	sess, ok := s.udpSessions[conn]
	delete(s.udpSessions, conn)
	s.udpMu.Unlock()
	if ok && sess != nil && sess.remote != nil {
		_ = sess.remote.Close()
	}
	_ = conn.Close()
}

func isFakeDNSAddress(ip net.IP, port int) bool {
	if port != 53 || ip == nil {
		return false
	}
	return ip.Equal(net.ParseIP(dns.FakeIPv4GW)) || ip.Equal(net.ParseIP(dns.FakeIPv6GW))
}

func queryRemoteDNS(resolver outlinedns.Resolver, q mdns.Question) (*mdns.Msg, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
	defer cancel()
	name := q.Name
	if !strings.HasSuffix(name, ".") {
		name += "."
	}
	dq, err := outlinedns.NewQuestion(name, dnsmessage.Type(q.Qtype))
	if err != nil {
		return nil, err
	}
	msg, err := resolver.Query(ctx, *dq)
	if err != nil {
		return nil, err
	}
	packed, err := msg.Pack()
	if err != nil {
		return nil, err
	}
	out := new(mdns.Msg)
	if err := out.Unpack(packed); err != nil {
		return nil, err
	}
	return out, nil
}

func decodeDomainRules(domainsJSON string) ([]config.DomainRule, error) {
	trimmed := strings.TrimSpace(domainsJSON)
	if trimmed == "" || trimmed == "null" {
		return nil, nil
	}
	var rules []config.DomainRule
	if err := json.Unmarshal([]byte(trimmed), &rules); err != nil {
		return nil, fmt.Errorf("invalid domain rules JSON: %w", err)
	}
	return rules, nil
}

func countEnabled(rules []config.DomainRule) int {
	n := 0
	for _, r := range rules {
		if r.Enabled {
			n++
		}
	}
	return n
}

// --- lwIP TCP Handler ---

type sessionTCPHandler struct{}

func (h *sessionTCPHandler) Handle(conn net.Conn, target *net.TCPAddr) error {
	globalOutputMu.Lock()
	s := activeSession
	globalOutputMu.Unlock()
	if s == nil {
		_ = conn.Close()
		return errors.New("no active tunnel session")
	}

	s.mu.RLock()
	dialer := s.dialer
	pool := s.pool
	counter := s.counter
	s.mu.RUnlock()
	if dialer == nil {
		_ = conn.Close()
		return errors.New("tunnel dialer unavailable")
	}

	destAddr := target.String()
	if domain, ok := pool.Lookup(target.IP); ok {
		destAddr = net.JoinHostPort(domain, strconv.Itoa(target.Port))
	} else if pool.IsFakeIP(target.IP) {
		_ = conn.Close()
		return fmt.Errorf("stale Fake-IP %s has no active domain mapping", target.IP)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	remote, err := dialer.DialStream(ctx, destAddr)
	cancel()
	if err != nil {
		_ = conn.Close()
		return err
	}

	counter.ConnOpened()
	go func() {
		defer conn.Close()
		defer remote.Close()
		defer counter.ConnClosed()
		proxy.RelayBiDirectional(conn, remote, counter)
	}()
	return nil
}

// --- lwIP UDP Handler (intercepts Fake-IP DNS on 198.18.0.1:53 / fd00:198:18::1:53) ---

type sessionUDPHandler struct{}

func (h *sessionUDPHandler) Connect(conn core.UDPConn, target *net.UDPAddr) error {
	globalOutputMu.Lock()
	s := activeSession
	globalOutputMu.Unlock()
	if s == nil {
		return errors.New("no active tunnel session")
	}

	// DNS packets aimed at the virtual tunnel DNS gateway are handled in-process.
	if target != nil && isFakeDNSAddress(target.IP, target.Port) {
		s.udpMu.Lock()
		s.udpSessions[conn] = &udpSession{}
		s.udpMu.Unlock()
		return nil
	}

	s.mu.RLock()
	pl := s.packetListener
	counter := s.counter
	s.mu.RUnlock()
	if pl == nil {
		return errors.New("UDP packet listener unavailable")
	}

	remote, err := pl.ListenPacket(context.Background())
	if err != nil {
		return err
	}

	sess := &udpSession{
		remote:    remote,
		fakeIPMap: make(map[string]net.IP),
	}
	s.udpMu.Lock()
	s.udpSessions[conn] = sess
	s.udpMu.Unlock()

	go func() {
		defer s.closeUDPSession(conn)
		buf := make([]byte, 65535)
		for {
			_ = remote.SetReadDeadline(time.Now().Add(udpIdleTimeout))
			n, from, err := remote.ReadFrom(buf)
			if err != nil {
				return
			}
			srcAddr, ok := from.(*net.UDPAddr)
			if !ok {
				continue
			}
			sess.mu.Lock()
			if fakeIP, mapped := sess.fakeIPMap[srcAddr.String()]; mapped {
				srcAddr = &net.UDPAddr{IP: fakeIP, Port: srcAddr.Port}
			}
			sess.mu.Unlock()
			if _, err := conn.WriteFrom(buf[:n], srcAddr); err != nil {
				return
			}
			counter.AddDown(uint64(n))
		}
	}()
	return nil
}

func (h *sessionUDPHandler) ReceiveTo(conn core.UDPConn, data []byte, addr *net.UDPAddr) error {
	globalOutputMu.Lock()
	s := activeSession
	globalOutputMu.Unlock()
	if s == nil {
		return errors.New("no active tunnel session")
	}

	// Answer DNS queries addressed to the virtual tunnel DNS gateway in-process.
	if addr != nil && isFakeDNSAddress(addr.IP, addr.Port) {
		respBytes, err := s.HandleDNSQuery(data)
		if err != nil {
			return err
		}
		_, err = conn.WriteFrom(respBytes, addr)
		return err
	}

	s.udpMu.Lock()
	sess, ok := s.udpSessions[conn]
	s.udpMu.Unlock()
	if !ok || sess.remote == nil {
		return errors.New("UDP session not found")
	}

	dst := addr
	if domain, isFake := s.pool.Lookup(addr.IP); isFake {
		resolved, err := net.ResolveUDPAddr("udp", net.JoinHostPort(domain, strconv.Itoa(addr.Port)))
		if err != nil {
			return err
		}
		sess.mu.Lock()
		sess.fakeIPMap[resolved.String()] = append(net.IP(nil), addr.IP...)
		sess.mu.Unlock()
		dst = resolved
	}

	if _, err := sess.remote.WriteTo(data, dst); err != nil {
		return err
	}
	s.counter.AddUp(uint64(len(data)))
	return nil
}
