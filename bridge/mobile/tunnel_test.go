package mobile

import (
	"encoding/json"
	"net"
	"testing"

	mdns "github.com/miekg/dns"
)

func TestConstantsMatchExpectedSubnets(t *testing.T) {
	if got := FakeIPv4CIDR(); got != "198.18.0.0/15" {
		t.Fatalf("unexpected FakeIPv4CIDR: %s", got)
	}
	if got := FakeIPv6CIDR(); got != "fd00:198:18::/64" {
		t.Fatalf("unexpected FakeIPv6CIDR: %s", got)
	}
	if !isFakeDNSAddress(net.ParseIP(FakeIPv4Gateway()), 53) {
		t.Fatal("expected IPv4 gateway:53 to be detected as fake DNS address")
	}
	if !isFakeDNSAddress(net.ParseIP(FakeIPv6Gateway()), 53) {
		t.Fatal("expected IPv6 gateway:53 to be detected as fake DNS address")
	}
	if isFakeDNSAddress(net.ParseIP(FakeIPv4Gateway()), 443) {
		t.Fatal("port 443 must not be treated as fake DNS address")
	}
}

func TestHandleDNSQueryFakeIPAndHotReload(t *testing.T) {
	sess := NewTunnelSession(nil, nil)

	rulesJSON := `[
		{"id":"1","pattern":"example.com","enabled":true},
		{"id":"2","pattern":"*.openai.com","enabled":true},
		{"id":"3","pattern":"disabled.example","enabled":false}
	]`
	if err := sess.UpdateDomainsJSON(rulesJSON); err != nil {
		t.Fatalf("UpdateDomainsJSON failed: %v", err)
	}

	// 1. Exact match returns IPv4 Fake-IP.
	aResp := queryWire(t, sess, "example.com.", mdns.TypeA)
	if len(aResp.Answer) != 1 {
		t.Fatalf("expected 1 A answer for example.com, got %d", len(aResp.Answer))
	}
	aRec, ok := aResp.Answer[0].(*mdns.A)
	if !ok {
		t.Fatalf("expected *mdns.A record, got %T", aResp.Answer[0])
	}
	if !sess.pool.IsFakeIP(aRec.A) {
		t.Fatalf("expected Fake-IP for example.com, got %s", aRec.A)
	}
	if gotDomain, found := sess.pool.Lookup(aRec.A); !found || gotDomain != "example.com" {
		t.Fatalf("expected reverse lookup 'example.com', got %q (found=%v)", gotDomain, found)
	}

	// 2. Wildcard match returns IPv6 Fake-IP.
	aaaaResp := queryWire(t, sess, "api.openai.com.", mdns.TypeAAAA)
	if len(aaaaResp.Answer) != 1 {
		t.Fatalf("expected 1 AAAA answer for api.openai.com, got %d", len(aaaaResp.Answer))
	}
	aaaaRec, ok := aaaaResp.Answer[0].(*mdns.AAAA)
	if !ok {
		t.Fatalf("expected *mdns.AAAA record, got %T", aaaaResp.Answer[0])
	}
	if !sess.pool.IsFakeIP(aaaaRec.AAAA) {
		t.Fatalf("expected Fake-IPv6 for api.openai.com, got %s", aaaaRec.AAAA)
	}

	// 3. HTTPS/SVCB queries for matching domains return empty NOERROR to avoid ECH/IP hints.
	httpsResp := queryWire(t, sess, "api.openai.com.", mdns.TypeHTTPS)
	if httpsResp.Rcode != mdns.RcodeSuccess || len(httpsResp.Answer) != 0 {
		t.Fatalf("expected empty NOERROR for HTTPS query, got rcode=%d answers=%d", httpsResp.Rcode, len(httpsResp.Answer))
	}

	// 4. StatsJSON reports activeDomains == 2 and fakeIpMappings == 2.
	var stats map[string]any
	if err := json.Unmarshal([]byte(sess.StatsJSON()), &stats); err != nil {
		t.Fatalf("invalid StatsJSON: %v", err)
	}
	if got := int(stats["activeDomains"].(float64)); got != 2 {
		t.Fatalf("expected activeDomains=2, got %d", got)
	}
	if got := int(stats["fakeIpMappings"].(float64)); got != 2 {
		t.Fatalf("expected fakeIpMappings=2, got %d", got)
	}
}

func TestParseAccessKeyJSONRedactsCredentials(t *testing.T) {
	raw := "ss://Y2hhY2hhMjAtaWV0Zi1wb2x5MTMwNTpzZWNyZXRwYXNz@203.0.113.10:8388/#TestNode"
	out, err := ParseAccessKeyJSON(raw)
	if err != nil {
		t.Fatalf("ParseAccessKeyJSON failed: %v", err)
	}
	var parsed map[string]any
	if err := json.Unmarshal([]byte(out), &parsed); err != nil {
		t.Fatalf("invalid JSON: %v", err)
	}
	info := parsed["info"].(map[string]any)
	if info["name"] != "TestNode" || info["host"] != "203.0.113.10" {
		t.Fatalf("unexpected parsed info: %+v", info)
	}
	if redacted, _ := parsed["rawKeyRedacted"].(string); redacted == raw {
		t.Fatalf("expected credentials to be redacted, got raw key")
	}
}

func queryWire(t *testing.T, sess *TunnelSession, fqdn string, qtype uint16) *mdns.Msg {
	t.Helper()
	msg := new(mdns.Msg)
	msg.SetQuestion(fqdn, qtype)
	wire, err := msg.Pack()
	if err != nil {
		t.Fatalf("pack query failed: %v", err)
	}
	respWire, err := sess.HandleDNSQuery(wire)
	if err != nil {
		t.Fatalf("HandleDNSQuery failed: %v", err)
	}
	resp := new(mdns.Msg)
	if err := resp.Unpack(respWire); err != nil {
		t.Fatalf("unpack response failed: %v", err)
	}
	return resp
}
