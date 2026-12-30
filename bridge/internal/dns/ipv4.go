package dns

import (
	"context"
	"net"
	"sync"
	"time"

	outlinedns "golang.getoutline.org/sdk/dns"
	"golang.getoutline.org/sdk/transport"
	"golang.org/x/net/dns/dnsmessage"

	"outline-craft/bridge/internal/config"
)

// ipv4Dialer asks the server to connect over IPv4 when a host has an IPv4 address.
// Given a hostname, the server picks the family itself and may leave over IPv6,
// from an address that some sites block although its IPv4 address is accepted.
type ipv4Dialer struct {
	inner  transport.StreamDialer
	lookup func(ctx context.Context, host string) []string

	mu    sync.Mutex
	cache map[string]cachedIPv4
}

type cachedIPv4 struct {
	ips     []string
	expires time.Time
}

// PreferIPv4 wraps inner, resolving hostnames to IPv4 through the tunnel itself.
// Hosts without an IPv4 address, or a failed lookup, are dialed by name as before.
func PreferIPv4(inner transport.StreamDialer) transport.StreamDialer {
	resolver := outlinedns.NewTCPResolver(inner, "1.1.1.1:53")
	return &ipv4Dialer{
		inner: inner,
		cache: map[string]cachedIPv4{},
		lookup: func(ctx context.Context, host string) []string {
			return lookupIPv4(ctx, resolver, host)
		},
	}
}

func (d *ipv4Dialer) DialStream(ctx context.Context, addr string) (transport.StreamConn, error) {
	host, port, err := net.SplitHostPort(addr)
	if err != nil || net.ParseIP(host) != nil {
		return d.inner.DialStream(ctx, addr)
	}
	if ips := d.resolve(ctx, host); len(ips) > 0 {
		return d.inner.DialStream(ctx, net.JoinHostPort(ips[0], port))
	}
	return d.inner.DialStream(ctx, addr)
}

func (d *ipv4Dialer) resolve(ctx context.Context, host string) []string {
	d.mu.Lock()
	entry, ok := d.cache[host]
	d.mu.Unlock()
	if ok && time.Now().Before(entry.expires) {
		return entry.ips
	}

	ctx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()
	ips := d.lookup(ctx, host)
	// Do not remember failures: the next connection should try again.
	if len(ips) > 0 {
		d.mu.Lock()
		d.cache[host] = cachedIPv4{ips: ips, expires: time.Now().Add(time.Minute)}
		d.mu.Unlock()
	}
	return ips
}

func lookupIPv4(ctx context.Context, resolver outlinedns.Resolver, host string) []string {
	q, err := outlinedns.NewQuestion(config.NormalizeDomain(host)+".", dnsmessage.TypeA)
	if err != nil {
		return nil
	}
	msg, err := resolver.Query(ctx, *q)
	if err != nil {
		return nil
	}
	var ips []string
	for _, ans := range msg.Answers {
		if body, ok := ans.Body.(*dnsmessage.AResource); ok {
			ips = append(ips, net.IP(body.A[:]).String())
		}
	}
	return ips
}
