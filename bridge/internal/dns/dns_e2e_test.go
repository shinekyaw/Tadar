package dns

import (
	"net"
	"testing"
	"time"

	mdns "github.com/miekg/dns"

	"outline-craft/bridge/internal/config"
)

func TestSplitDNSServerFakeIPAndExactRule(t *testing.T) {
	pool := NewFakeIPPool()
	rules := []config.DomainRule{
		{ID: "1", Pattern: "example.com", Enabled: true},
		{ID: "2", Pattern: "*.internal.test", Enabled: true},
	}

	srv := NewServer(pool, nil, rules, nil)
	if err := srv.Start(0); err != nil {
		t.Fatalf("failed to start DNS server: %v", err)
	}
	defer srv.Stop()

	addr := net.JoinHostPort("127.0.0.1", itoa(srv.Port()))
	c := &mdns.Client{Timeout: 2 * time.Second}

	// 1. Exact domain IPv4 A query -> Fake-IP 198.18.x.x
	m := new(mdns.Msg)
	m.SetQuestion("example.com.", mdns.TypeA)
	resp, _, err := c.Exchange(m, addr)
	if err != nil {
		t.Fatalf("A query failed: %v", err)
	}
	if len(resp.Answer) != 1 {
		t.Fatalf("expected 1 A answer for example.com, got %d", len(resp.Answer))
	}
	aRec, ok := resp.Answer[0].(*mdns.A)
	if !ok || !pool.IsFakeIP(aRec.A) {
		t.Fatalf("expected Fake-IP A record for example.com, got %+v", resp.Answer[0])
	}
	if dom, found := pool.Lookup(aRec.A); !found || dom != "example.com" {
		t.Fatalf("expected reverse lookup example.com, got %q (found=%v)", dom, found)
	}

	// 2. Wildcard subdomain IPv6 AAAA query -> Fake-IP fd00:198:18::x
	m6 := new(mdns.Msg)
	m6.SetQuestion("api.internal.test.", mdns.TypeAAAA)
	resp6, _, err := c.Exchange(m6, addr)
	if err != nil {
		t.Fatalf("AAAA query failed: %v", err)
	}
	if len(resp6.Answer) != 1 {
		t.Fatalf("expected 1 AAAA answer for api.internal.test, got %d", len(resp6.Answer))
	}
	aaaaRec, ok := resp6.Answer[0].(*mdns.AAAA)
	if !ok || !pool.IsFakeIP(aaaaRec.AAAA) {
		t.Fatalf("expected Fake-IP AAAA record, got %+v", resp6.Answer[0])
	}
	if dom, found := pool.Lookup(aaaaRec.AAAA); !found || dom != "api.internal.test" {
		t.Fatalf("expected reverse lookup api.internal.test, got %q", dom)
	}

	// 3. HTTPS/SVCB query for matched domain -> empty NOERROR (prevents ECH/IP hint bypass).
	mHttps := new(mdns.Msg)
	mHttps.SetQuestion("example.com.", mdns.TypeHTTPS)
	respHttps, _, err := c.Exchange(mHttps, addr)
	if err != nil {
		t.Fatalf("HTTPS query failed: %v", err)
	}
	if respHttps.Rcode != mdns.RcodeSuccess || len(respHttps.Answer) != 0 {
		t.Fatalf("expected empty NOERROR for HTTPS query, got rcode=%d answers=%d", respHttps.Rcode, len(respHttps.Answer))
	}
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var digits []byte
	for n > 0 {
		digits = append([]byte{byte('0' + n%10)}, digits...)
		n /= 10
	}
	return string(digits)
}
