package pac

import (
	"strings"
	"testing"

	"outline-craft/bridge/internal/config"
)

func TestGeneratePAC(t *testing.T) {
	rules := []config.DomainRule{
		{ID: "1", Pattern: "example.com", Enabled: true},
		{ID: "2", Pattern: "*.internal.org", Enabled: true},
		{ID: "3", Pattern: "ignored.net", Enabled: false},
	}
	srv := NewServer(10809, 10808, rules)
	script := srv.GeneratePAC()

	if !strings.Contains(script, `"example.com"`) {
		t.Errorf("PAC missing exact domain rule:\n%s", script)
	}
	if !strings.Contains(script, `".internal.org"`) {
		t.Errorf("PAC missing wildcard suffix rule:\n%s", script)
	}
	if strings.Contains(script, `"ignored.net"`) {
		t.Errorf("PAC should not contain disabled rule:\n%s", script)
	}
	if !strings.Contains(script, `PROXY 127.0.0.1:10809; SOCKS5 127.0.0.1:10808`) {
		t.Errorf("PAC missing proxy directive:\n%s", script)
	}
	if !strings.Contains(script, `return "DIRECT";`) {
		t.Errorf("PAC missing DIRECT fallback:\n%s", script)
	}
}

func TestHasActiveIPAddress(t *testing.T) {
	cases := []struct {
		name string
		info string
		want bool
	}{
		{
			name: "active IPv4 with IPv6 none",
			info: "DHCP Configuration\nIP address: 192.168.100.37\nSubnet mask: 255.255.255.0\nRouter: 192.168.100.1\nIPv6: Automatic\nIPv6 IP address: none\nIPv6 Router: none\n",
			want: true,
		},
		{
			name: "inactive bridge without IPv4",
			info: "DHCP Configuration\nClient ID: \nIPv6: Automatic\nIPv6 IP address: none\nIPv6 Router: none\n",
			want: false,
		},
		{
			name: "VPN service without IP",
			info: "IPv6: Automatic\nIPv6 IP address: none\nIPv6 Router: none\n",
			want: false,
		},
		{
			name: "explicit IPv4 none and IPv6 none",
			info: "IP address: none\nIPv6 IP address: none\n",
			want: false,
		},
		{
			name: "IPv6 only active",
			info: "IP address: none\nIPv6 IP address: 2001:db8::42\n",
			want: true,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := hasActiveIPAddress(tc.info); got != tc.want {
				t.Errorf("hasActiveIPAddress() = %v, want %v\ninput:\n%s", got, tc.want, tc.info)
			}
		})
	}
}

func TestIsDeadLocalPAC(t *testing.T) {
	srv := NewServer(1, 2, nil)
	if err := srv.Start(0); err != nil {
		t.Fatal(err)
	}
	live := srv.URL()
	if isDeadLocalPAC(live) {
		t.Errorf("%s is being served", live)
	}
	_ = srv.Stop()
	if !isDeadLocalPAC(live) {
		t.Errorf("%s is no longer served", live)
	}
	if isDeadLocalPAC("http://proxy.example.com/proxy.pac") || isDeadLocalPAC("") {
		t.Error("only loopback PACs can be judged dead")
	}
}
