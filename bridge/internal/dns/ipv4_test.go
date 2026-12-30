package dns

import (
	"context"
	"testing"

	"golang.getoutline.org/sdk/transport"
)

type recordingDialer struct{ addr string }

func (r *recordingDialer) DialStream(_ context.Context, addr string) (transport.StreamConn, error) {
	r.addr = addr
	return nil, nil
}

func TestPreferIPv4(t *testing.T) {
	rec := &recordingDialer{}
	d := &ipv4Dialer{
		inner: rec,
		cache: map[string]cachedIPv4{},
		lookup: func(_ context.Context, host string) []string {
			if host == "dual.example" {
				return []string{"192.0.2.7"}
			}
			return nil
		},
	}
	for in, want := range map[string]string{
		"dual.example:443":   "192.0.2.7:443",
		"v6only.example:443": "v6only.example:443",
		"198.51.100.1:80":    "198.51.100.1:80",
		"[2001:db8::1]:443":  "[2001:db8::1]:443",
	} {
		if _, err := d.DialStream(context.Background(), in); err != nil {
			t.Fatal(err)
		}
		if rec.addr != want {
			t.Errorf("dial %s reached %s, want %s", in, rec.addr, want)
		}
	}
}
