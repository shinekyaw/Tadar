package dns

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"net"
	"strings"
	"sync"
	"time"

	mdns "github.com/miekg/dns"
	outlinedns "golang.getoutline.org/sdk/dns"
	"golang.getoutline.org/sdk/transport"
	"golang.org/x/net/dns/dnsmessage"

	"outline-craft/bridge/internal/config"
)

const (
	// RFC 2544 benchmarking range for synthetic IPv4 Fake-IP mapping.
	// Only this subnet is routed into utun, preventing shared-CDN IP collisions.
	FakeIPv4CIDR = "198.18.0.0/15"
	FakeIPv4Base = 0xC6120000 // 198.18.0.0
	FakeIPv4GW   = "198.18.0.1"
	FakeIPv4Mask = "255.254.0.0"
	FakeIPv4Min  = 10 // Start allocating at 198.18.0.10
	FakeIPv4Max  = 0x0001FFF0

	// Unique Local Address (ULA) range for synthetic IPv6 Fake-IP mapping.
	FakeIPv6CIDR   = "fd00:198:18::/64"
	FakeIPv6GW     = "fd00:198:18::1"
	FakeIPv6Prefix = "64"

	defaultFakeTTL = 30 // Low TTL keeps OS DNS caches fresh when domain rules change.
)

// FakeIPPool manages bidirectional domain <-> synthetic IPv4/IPv6 mappings.
// This ensures:
//  1. Shared CDN IPs (e.g. Cloudflare) never collide between VPN and direct domains.
//  2. DNS rotation / TTL changes never break routing rules.
//  3. Both IPv4 (A) and IPv6 (AAAA) destinations resolve cleanly into the tunnel.
type FakeIPPool struct {
	mu          sync.RWMutex
	nextV4      uint32
	nextV6      uint64
	domainToV4  map[string]net.IP
	v4ToDomain  map[string]string
	domainToV6  map[string]net.IP
	v6ToDomain  map[string]string
}

func NewFakeIPPool() *FakeIPPool {
	return &FakeIPPool{
		nextV4:     FakeIPv4Min,
		nextV6:     10,
		domainToV4: make(map[string]net.IP),
		v4ToDomain: make(map[string]string),
		domainToV6: make(map[string]net.IP),
		v6ToDomain: make(map[string]string),
	}
}

func (p *FakeIPPool) AllocateIPv4(domain string) net.IP {
	norm := config.NormalizeDomain(domain)
	p.mu.Lock()
	defer p.mu.Unlock()

	if ip, ok := p.domainToV4[norm]; ok {
		return append(net.IP(nil), ip...)
	}

	offset := p.nextV4
	p.nextV4++
	if p.nextV4 > FakeIPv4Max {
		p.nextV4 = FakeIPv4Min
	}

	ip := make(net.IP, 4)
	binary.BigEndian.PutUint32(ip, FakeIPv4Base+offset)
	key := ip.String()
	if oldDomain, exists := p.v4ToDomain[key]; exists {
		delete(p.domainToV4, oldDomain)
	}
	p.domainToV4[norm] = ip
	p.v4ToDomain[key] = norm
	return append(net.IP(nil), ip...)
}

func (p *FakeIPPool) AllocateIPv6(domain string) net.IP {
	norm := config.NormalizeDomain(domain)
	p.mu.Lock()
	defer p.mu.Unlock()

	if ip, ok := p.domainToV6[norm]; ok {
		return append(net.IP(nil), ip...)
	}

	suffix := p.nextV6
	p.nextV6++
	if p.nextV6 > 0xFFFFFFFFFFFF {
		p.nextV6 = 10
	}

	ip := make(net.IP, 16)
	ip[0] = 0xfd
	ip[1] = 0x00
	ip[2] = 0x01
	ip[3] = 0x98
	ip[4] = 0x00
	ip[5] = 0x18
	binary.BigEndian.PutUint64(ip[8:], suffix)

	key := ip.String()
	if oldDomain, exists := p.v6ToDomain[key]; exists {
		delete(p.domainToV6, oldDomain)
	}
	p.domainToV6[norm] = ip
	p.v6ToDomain[key] = norm
	return append(net.IP(nil), ip...)
}

func (p *FakeIPPool) Lookup(ip net.IP) (string, bool) {
	if ip == nil {
		return "", false
	}
	p.mu.RLock()
	defer p.mu.RUnlock()

	if v4 := ip.To4(); v4 != nil {
		domain, ok := p.v4ToDomain[v4.String()]
		return domain, ok
	}
	domain, ok := p.v6ToDomain[ip.To16().String()]
	return domain, ok
}

func (p *FakeIPPool) IsFakeIP(ip net.IP) bool {
	if ip == nil {
		return false
	}
	if v4 := ip.To4(); v4 != nil {
		return v4[0] == 198 && (v4[1] == 18 || v4[1] == 19)
	}
	v6 := ip.To16()
	return v6 != nil && v6[0] == 0xfd && v6[1] == 0x00 && v6[2] == 0x01 && v6[3] == 0x98 && v6[4] == 0x00 && v6[5] == 0x18
}

func (p *FakeIPPool) Reset() {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.nextV4 = FakeIPv4Min
	p.nextV6 = 10
	p.domainToV4 = make(map[string]net.IP)
	p.v4ToDomain = make(map[string]string)
	p.domainToV6 = make(map[string]net.IP)
	p.v6ToDomain = make(map[string]string)
}

func (p *FakeIPPool) Count() int {
	p.mu.RLock()
	defer p.mu.RUnlock()
	return len(p.v4ToDomain) + len(p.v6ToDomain)
}

// Server serves local split-DNS queries on 127.0.0.1:<port> (UDP & TCP).
// - Queries matching an enabled DomainRule receive a synthetic Fake-IP (IPv4 or IPv6).
// - Queries NOT matching an enabled rule (e.g. apex/sibling under a /etc/resolver/<base> file)
//   are forwarded directly to the real system upstream DNS resolver so they bypass the VPN.
type Server struct {
	pool           *FakeIPPool
	remoteResolver outlinedns.Resolver
	rulesMu        sync.RWMutex
	rules          []config.DomainRule
	upstreamAddr   string
	udpServer      *mdns.Server
	tcpServer      *mdns.Server
	addr           string
	port           int
	logFn          func(string)
}

func NewServer(pool *FakeIPPool, dialer transport.StreamDialer, rules []config.DomainRule, logFn func(string)) *Server {
	var remote outlinedns.Resolver
	if dialer != nil {
		// Remote DNS over TCP through the Outline tunnel prevents plaintext DNS leaks.
		remote = outlinedns.NewTCPResolver(dialer, "1.1.1.1:53")
	}
	return &Server{
		pool:           pool,
		remoteResolver: remote,
		rules:          append([]config.DomainRule(nil), rules...),
		upstreamAddr:   detectSystemUpstreamDNS(),
		logFn:          logFn,
	}
}

func (s *Server) SetRules(rules []config.DomainRule) {
	s.rulesMu.Lock()
	s.rules = append([]config.DomainRule(nil), rules...)
	s.rulesMu.Unlock()
}

func (s *Server) Port() int {
	return s.port
}

func (s *Server) Start(preferredPort int) error {
	listenAddr := fmt.Sprintf("127.0.0.1:%d", preferredPort)
	pc, err := net.ListenPacket("udp4", listenAddr)
	if err != nil {
		// Fall back to ephemeral port if preferred port is busy.
		pc, err = net.ListenPacket("udp4", "127.0.0.1:0")
		if err != nil {
			return fmt.Errorf("failed to bind local DNS UDP socket: %w", err)
		}
	}
	udpAddr := pc.LocalAddr().(*net.UDPAddr)
	s.port = udpAddr.Port
	s.addr = fmt.Sprintf("127.0.0.1:%d", s.port)

	tcpLn, err := net.Listen("tcp4", s.addr)
	if err != nil {
		_ = pc.Close()
		return fmt.Errorf("failed to bind local DNS TCP socket: %w", err)
	}

	mux := mdns.NewServeMux()
	mux.HandleFunc(".", s.handleQuery)

	s.udpServer = &mdns.Server{
		PacketConn: pc,
		Handler:    mux,
	}
	s.tcpServer = &mdns.Server{
		Listener: tcpLn,
		Handler:  mux,
	}

	errCh := make(chan error, 2)
	go func() {
		if err := s.udpServer.ActivateAndServe(); err != nil {
			errCh <- err
		}
	}()
	go func() {
		if err := s.tcpServer.ActivateAndServe(); err != nil {
			errCh <- err
		}
	}()

	select {
	case err := <-errCh:
		_ = s.Stop()
		return err
	case <-time.After(40 * time.Millisecond):
		return nil
	}
}

func (s *Server) Stop() error {
	var firstErr error
	if s.udpServer != nil {
		if err := s.udpServer.Shutdown(); err != nil && firstErr == nil {
			firstErr = err
		}
	}
	if s.tcpServer != nil {
		if err := s.tcpServer.Shutdown(); err != nil && firstErr == nil {
			firstErr = err
		}
	}
	return firstErr
}

func (s *Server) handleQuery(w mdns.ResponseWriter, r *mdns.Msg) {
	resp := new(mdns.Msg)
	resp.SetReply(r)
	resp.RecursionAvailable = true

	if len(r.Question) == 0 {
		_ = w.WriteMsg(resp)
		return
	}

	q := r.Question[0]
	domain := config.NormalizeDomain(q.Name)

	s.rulesMu.RLock()
	rules := s.rules
	s.rulesMu.RUnlock()

	matched, rule := config.MatchRules(domain, rules)
	if matched {
		switch q.Qtype {
		case mdns.TypeA:
			fakeIP := s.pool.AllocateIPv4(domain)
			resp.Answer = append(resp.Answer, &mdns.A{
				Hdr: mdns.RR_Header{
					Name:   q.Name,
					Rrtype: mdns.TypeA,
					Class:  mdns.ClassINET,
					Ttl:    defaultFakeTTL,
				},
				A: fakeIP.To4(),
			})
			_ = w.WriteMsg(resp)
			return
		case mdns.TypeAAAA:
			fakeIP := s.pool.AllocateIPv6(domain)
			resp.Answer = append(resp.Answer, &mdns.AAAA{
				Hdr: mdns.RR_Header{
					Name:   q.Name,
					Rrtype: mdns.TypeAAAA,
					Class:  mdns.ClassINET,
					Ttl:    defaultFakeTTL,
				},
				AAAA: fakeIP.To16(),
			})
			_ = w.WriteMsg(resp)
			return
		case mdns.TypeHTTPS, mdns.TypeSVCB:
			// Return empty NOERROR so browsers use our Fake-IP A/AAAA record instead of bypassing via ECH/IP hints.
			_ = w.WriteMsg(resp)
			return
		default:
			// Other query types for matched domains resolve via the remote Outline tunnel.
			if s.remoteResolver != nil {
				if remoteResp, err := s.resolveViaOutline(q); err == nil {
					remoteResp.Id = r.Id
					_ = w.WriteMsg(remoteResp)
					return
				}
			}
		}
		_ = rule
	}

	// Non-matching domain (e.g., apex when only *.example.com is enabled, or sibling subdomain):
	// forward directly to the upstream system resolver so traffic bypasses the VPN.
	c := &mdns.Client{Timeout: 4 * time.Second}
	upstreamResp, _, err := c.Exchange(r, s.upstreamAddr)
	if err != nil {
		// Fallback to Cloudflare direct if local upstream was unreachable.
		fallbackResp, _, fbErr := c.Exchange(r, "1.1.1.1:53")
		if fbErr != nil {
			resp.Rcode = mdns.RcodeServerFailure
			_ = w.WriteMsg(resp)
			return
		}
		upstreamResp = fallbackResp
	}
	upstreamResp.Id = r.Id
	_ = w.WriteMsg(upstreamResp)
}

func (s *Server) resolveViaOutline(q mdns.Question) (*mdns.Msg, error) {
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
	msg, err := s.remoteResolver.Query(ctx, *dq)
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

// ResolveRemote resolves A and AAAA records for domain through the Outline tunnel using Outline SDK.
func ResolveRemote(ctx context.Context, dialer transport.StreamDialer, domain string) (ipv4 []string, ipv6 []string, err error) {
	if dialer == nil {
		return nil, nil, errors.New("not connected to an Outline server")
	}
	norm := config.NormalizeDomain(domain)
	if norm == "" {
		return nil, nil, errors.New("invalid domain")
	}
	fqdn := norm + "."
	resolver := outlinedns.NewTCPResolver(dialer, "1.1.1.1:53")

	q4, err := outlinedns.NewQuestion(fqdn, dnsmessage.TypeA)
	if err == nil {
		if msg, qErr := resolver.Query(ctx, *q4); qErr == nil {
			for _, ans := range msg.Answers {
				if body, ok := ans.Body.(*dnsmessage.AResource); ok {
					ipv4 = append(ipv4, net.IP(body.A[:]).String())
				}
			}
		}
	}
	q6, err := outlinedns.NewQuestion(fqdn, dnsmessage.TypeAAAA)
	if err == nil {
		if msg, qErr := resolver.Query(ctx, *q6); qErr == nil {
			for _, ans := range msg.Answers {
				if body, ok := ans.Body.(*dnsmessage.AAAAResource); ok {
					ipv6 = append(ipv6, net.IP(body.AAAA[:]).String())
				}
			}
		}
	}
	if len(ipv4) == 0 && len(ipv6) == 0 {
		return nil, nil, fmt.Errorf("no DNS records resolved for %s via Outline tunnel", norm)
	}
	return ipv4, ipv6, nil
}

func detectSystemUpstreamDNS() string {
	clientCfg, err := mdns.ClientConfigFromFile("/etc/resolv.conf")
	if err == nil && len(clientCfg.Servers) > 0 {
		for _, srv := range clientCfg.Servers {
			// Skip loopback to prevent forwarding loops.
			if srv == "127.0.0.1" || srv == "::1" {
				continue
			}
			return net.JoinHostPort(srv, "53")
		}
	}
	return "1.1.1.1:53"
}
