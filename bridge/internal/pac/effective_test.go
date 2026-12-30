package pac

import (
	"reflect"
	"strings"
	"testing"
)

func TestUsesPAC(t *testing.T) {
	url := "http://127.0.0.1:5000/proxy.pac"
	on := "<dictionary> {\n  ProxyAutoConfigEnable : 1\n  ProxyAutoConfigURLString : " + url + "\n}"
	cases := []struct {
		name, out string
		want      bool
	}{
		{"applied", on, true},
		{"cache-busted", strings.Replace(on, url, url+"?v=1", 1), true},
		{"disabled", strings.Replace(on, "Enable : 1", "Enable : 0", 1), false},
		{"other PAC", strings.Replace(on, "5000", "6000", 1), false},
		{"VPN primary, no proxy", "<dictionary> {\n  FTPPassive : 1\n}", false},
	}
	for _, tc := range cases {
		if got := usesPAC(tc.out, url); got != tc.want {
			t.Errorf("%s: usesPAC() = %v, want %v", tc.name, got, tc.want)
		}
	}
}

func TestConnectedVPNs(t *testing.T) {
	out := `* (Disconnected)   A VPN (x) "V2BOX"   [VPN:x]
* (Connected)      B VPN (y) "HP"      [VPN:y]`
	if got := connectedVPNs(out); !reflect.DeepEqual(got, []string{"HP"}) {
		t.Errorf("connectedVPNs() = %v", got)
	}
}
