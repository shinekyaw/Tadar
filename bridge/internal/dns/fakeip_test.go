package dns

import (
	"testing"
)

func TestFakeIPPoolSharedCDNIsolation(t *testing.T) {
	pool := NewFakeIPPool()

	ipA := pool.AllocateIPv4("vpn-site.example.com")
	ipB := pool.AllocateIPv4("other-site.example.org")
	if ipA.Equal(ipB) {
		t.Fatalf("distinct domains must receive distinct synthetic IPs: %s == %s", ipA, ipB)
	}

	// Idempotent allocation for same domain.
	ipA2 := pool.AllocateIPv4("VPN-SITE.EXAMPLE.COM.")
	if !ipA.Equal(ipA2) {
		t.Fatalf("expected same Fake-IP for normalized domain: %s != %s", ipA, ipA2)
	}

	// Reverse lookup maps back to exact domain name.
	dom, ok := pool.Lookup(ipA)
	if !ok || dom != "vpn-site.example.com" {
		t.Fatalf("Lookup(%s) = (%q, %v), want (vpn-site.example.com, true)", ipA, dom, ok)
	}
	if !pool.IsFakeIP(ipA) {
		t.Fatalf("expected IsFakeIP(%s) = true", ipA)
	}

	// IPv6 ULA allocation & reverse lookup.
	ip6 := pool.AllocateIPv6("vpn-site.example.com")
	if !pool.IsFakeIP(ip6) {
		t.Fatalf("expected IsFakeIP(%s) = true", ip6)
	}
	dom6, ok := pool.Lookup(ip6)
	if !ok || dom6 != "vpn-site.example.com" {
		t.Fatalf("Lookup(%s) = (%q, %v)", ip6, dom6, ok)
	}
}
