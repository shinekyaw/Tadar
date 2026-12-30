package config

import (
	"context"
	"encoding/base64"
	"strings"
	"testing"
)

func TestValidateDomain(t *testing.T) {
	valid := []struct {
		in   string
		want string
	}{
		{"example.com", "example.com"},
		{"  EXAMPLE.COM.  ", "example.com"},
		{"https://api.example.com/v1/users?x=1", "api.example.com"},
		{"example.com:8443", "example.com"},
		{"*.example.com", "*.example.com"},
		{"*.sub.example.co.uk", "*.sub.example.co.uk"},
	}
	for _, tc := range valid {
		got, err := ValidateDomain(tc.in)
		if err != nil {
			t.Errorf("ValidateDomain(%q) unexpected error: %v", tc.in, err)
		}
		if got != tc.want {
			t.Errorf("ValidateDomain(%q) = %q, want %q", tc.in, got, tc.want)
		}
	}

	invalid := []string{
		"",
		"   ",
		"localhost",
		"192.168.1.1",
		"foo.*.example.com",
		"*",
		"*.*.example.com",
		"-bad.example.com",
		"bad-.example.com",
		"bad domain.com",
		"example..com",
		"123.456",
	}
	for _, in := range invalid {
		if got, err := ValidateDomain(in); err == nil {
			t.Errorf("ValidateDomain(%q) expected error, got %q", in, got)
		}
	}
}

func TestMatchesHostAndRules(t *testing.T) {
	rules := []DomainRule{
		{ID: "1", Pattern: "example.com", Enabled: true},
		{ID: "2", Pattern: "*.internal.org", Enabled: true},
		{ID: "3", Pattern: "disabled.net", Enabled: false},
	}

	cases := []struct {
		host string
		want bool
	}{
		{"example.com", true},
		{"EXAMPLE.COM.", true},
		{"sub.example.com", false},   // Exact rule does NOT match subdomains.
		{"notexample.com", false},    // Boundary check.
		{"api.internal.org", true},   // Wildcard matches subdomain.
		{"a.b.internal.org", true},   // Wildcard matches nested subdomain.
		{"internal.org", false},      // Wildcard *.internal.org requires subdomain label.
		{"evilinternal.org", false},  // Boundary check.
		{"disabled.net", false},      // Disabled rule ignored.
		{"google.com", false},        // Non-matching bypasses VPN.
	}

	for _, tc := range cases {
		got, _ := MatchRules(tc.host, rules)
		if got != tc.want {
			t.Errorf("MatchRules(%q) = %v, want %v", tc.host, got, tc.want)
		}
	}
}

func TestParseAccessKeySIP002AndRedaction(t *testing.T) {
	secret := "super-secret-password-123"
	userInfo := base64.RawURLEncoding.EncodeToString([]byte("chacha20-ietf-poly1305:" + secret))
	key := "ss://" + userInfo + "@vpn.example.org:8388/?prefix=%16%03%01%00#My%20Outline%20Server"

	resolved, err := ParseAccessKey(context.Background(), key)
	if err != nil {
		t.Fatalf("ParseAccessKey failed: %v", err)
	}
	if resolved.Info.Host != "vpn.example.org" || resolved.Info.Port != 8388 {
		t.Errorf("unexpected host/port: %+v", resolved.Info)
	}
	if resolved.Info.Name != "My Outline Server" {
		t.Errorf("unexpected name: %q", resolved.Info.Name)
	}
	if resolved.Info.Method != "chacha20-ietf-poly1305" {
		t.Errorf("unexpected method: %q", resolved.Info.Method)
	}
	if !resolved.Info.HasPrefix {
		t.Errorf("expected HasPrefix=true")
	}
	if strings.Contains(resolved.RawKeyRedacted, secret) {
		t.Errorf("RawKeyRedacted leaked password: %q", resolved.RawKeyRedacted)
	}
}

func TestParseAccessKeyLegacyAndJSON(t *testing.T) {
	legacyPayload := base64.RawStdEncoding.EncodeToString([]byte("aes-256-gcm:secretpw@198.51.100.42:443"))
	legacyKey := "ss://" + legacyPayload + "#LegacyServer"
	res, err := ParseAccessKey(context.Background(), legacyKey)
	if err != nil {
		t.Fatalf("legacy ParseAccessKey failed: %v", err)
	}
	if res.Info.Host != "198.51.100.42" || res.Info.Port != 443 || res.Info.Name != "LegacyServer" {
		t.Errorf("unexpected legacy info: %+v", res.Info)
	}

	jsonKey := `{"server":"203.0.113.10","server_port":8443,"method":"aes-128-gcm","password":"pw"}`
	res2, err := ParseAccessKey(context.Background(), jsonKey)
	if err != nil {
		t.Fatalf("JSON ParseAccessKey failed: %v", err)
	}
	if res2.Info.Host != "203.0.113.10" || res2.Info.Port != 8443 || res2.Info.Method != "aes-128-gcm" {
		t.Errorf("unexpected JSON info: %+v", res2.Info)
	}
}

func TestParseAccessKeyRejectsInvalidKeys(t *testing.T) {
	invalid := []string{
		"",
		"   ",
		"not-a-valid-key",
		"https://example.com",
		"foo://bar",
		"split:2",
		"split:2|unknown://127.0.0.1:1",
	}
	for _, raw := range invalid {
		if got, err := ParseAccessKey(context.Background(), raw); err == nil {
			t.Errorf("ParseAccessKey(%q) expected error, got %+v", raw, got)
		}
	}
}
