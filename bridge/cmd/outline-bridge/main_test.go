package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"io"
	"net"
	"strconv"
	"strings"
	"testing"

	"golang.getoutline.org/sdk/transport"
	"golang.getoutline.org/sdk/transport/shadowsocks"

	"outline-craft/bridge/internal/config"
	"outline-craft/bridge/internal/ipc"
)

func TestJSONRPCProtocolParseValidateAndRoute(t *testing.T) {
	secret := "do-not-leak-this-secret"
	userInfo := base64.RawURLEncoding.EncodeToString([]byte("aes-256-gcm:" + secret))
	key := "ss://" + userInfo + "@127.0.0.1:18388#LocalTest"

	var out bytes.Buffer
	eng := NewEngine(&out)

	// 1. Ping
	pingResp := eng.handleRequest(ipc.Request{ID: "1", Method: "ping"})
	if !pingResp.OK {
		t.Fatalf("ping failed: %+v", pingResp)
	}

	// 2. Parse key — verifies redaction
	parseParams, _ := json.Marshal(ipc.ParseKeyParams{AccessKey: key})
	parseResp := eng.handleRequest(ipc.Request{ID: "2", Method: "parse_key", Params: parseParams})
	if !parseResp.OK {
		t.Fatalf("parse_key failed: %+v", parseResp)
	}
	rawJSON, _ := json.Marshal(parseResp)
	if strings.Contains(string(rawJSON), secret) {
		t.Fatalf("parse_key leaked credential secret in response: %s", string(rawJSON))
	}

	// 3. Validate domain
	valParams, _ := json.Marshal(ipc.DomainQueryParams{Domain: "  HTTPS://API.EXAMPLE.COM/test  "})
	valResp := eng.handleRequest(ipc.Request{ID: "3", Method: "validate_domain", Params: valParams})
	if !valResp.OK {
		t.Fatalf("validate_domain failed: %+v", valResp)
	}
	valMap := valResp.Result.(map[string]any)
	if valMap["normalized"] != "api.example.com" {
		t.Fatalf("unexpected normalized domain: %+v", valMap)
	}

	// 4. Update domain rules & test routing decisions
	rulesParams, _ := json.Marshal(ipc.UpdateDomainsParams{
		Domains: []config.DomainRule{
			{ID: "r1", Pattern: "example.com", Enabled: true},
			{ID: "r2", Pattern: "*.internal.corp", Enabled: true},
		},
	})
	if resp := eng.handleRequest(ipc.Request{ID: "4", Method: "update_domains", Params: rulesParams}); !resp.OK {
		t.Fatalf("update_domains failed: %+v", resp)
	}

	testCases := []struct {
		domain string
		route  string
	}{
		{"example.com", "VPN"},
		{"sub.example.com", "DIRECT"},
		{"notexample.com", "DIRECT"},
		{"wiki.internal.corp", "VPN"},
		{"a.b.internal.corp", "VPN"},
		{"internal.corp", "DIRECT"},
		{"google.com", "DIRECT"},
	}
	for _, tc := range testCases {
		p, _ := json.Marshal(ipc.DomainQueryParams{Domain: tc.domain})
		resp := eng.handleRequest(ipc.Request{ID: "t", Method: "test_domain", Params: p})
		if !resp.OK {
			t.Fatalf("test_domain(%q) failed: %+v", tc.domain, resp)
		}
		got := resp.Result.(map[string]any)["route"].(string)
		if got != tc.route {
			t.Errorf("test_domain(%q) route = %q, want %q", tc.domain, got, tc.route)
		}
	}

	// 5. Connect to an unreachable local port must fail honestly (no fake connected status!).
	connParams, _ := json.Marshal(ipc.ConnectParams{
		AccessKey:       key,
		Mode:            ipc.ModePAC,
		ApplySystemRule: false,
	})
	connResp := eng.handleRequest(ipc.Request{ID: "5", Method: "connect", Params: connParams})
	if connResp.OK {
		t.Fatalf("connect to unreachable server must fail honestly, got OK")
	}
}

func TestRealShadowsocksStreamEncryptionLoopback(t *testing.T) {
	// Spin up a real local Shadowsocks AEAD echo server using official Outline SDK crypto.
	key, err := shadowsocks.NewEncryptionKey(shadowsocks.CHACHA20IETFPOLY1305, "loopback-test-password")
	if err != nil {
		t.Fatalf("NewEncryptionKey failed: %v", err)
	}
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen failed: %v", err)
	}
	defer ln.Close()

	// Target echo server behind the Shadowsocks server.
	echoLn, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("echo listen failed: %v", err)
	}
	defer echoLn.Close()
	go func() {
		for {
			c, err := echoLn.Accept()
			if err != nil {
				return
			}
			go func(conn net.Conn) {
				defer conn.Close()
				_, _ = io.Copy(conn, conn)
			}(c)
		}
	}()

	// Minimal Shadowsocks server handling IPv4 target header (ATYP=0x01).
	go func() {
		conn, err := ln.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		r := shadowsocks.NewReader(conn, key)
		hdr := make([]byte, 7)
		if _, err := io.ReadFull(r, hdr); err != nil || hdr[0] != 0x01 {
			return
		}
		ip := net.IP(hdr[1:5]).String()
		port := int(hdr[5])<<8 | int(hdr[6])
		upstream, err := net.Dial("tcp4", net.JoinHostPort(ip, strconv.Itoa(port)))
		if err != nil {
			return
		}
		defer upstream.Close()
		w := shadowsocks.NewWriter(conn, key)
		go func() {
			_, _ = io.Copy(upstream, r)
		}()
		_, _ = io.Copy(w, upstream)
	}()

	// Dial through official Outline SDK shadowsocks.StreamDialer!
	endpoint := &transport.TCPEndpoint{Address: ln.Addr().String()}
	dialer, err := shadowsocks.NewStreamDialer(endpoint, key)
	if err != nil {
		t.Fatalf("NewStreamDialer failed: %v", err)
	}
	stream, err := dialer.DialStream(t.Context(), echoLn.Addr().String())
	if err != nil {
		t.Fatalf("DialStream failed: %v", err)
	}
	defer stream.Close()

	want := []byte("outline-craft-encrypted-roundtrip")
	if _, err := stream.Write(want); err != nil {
		t.Fatalf("write failed: %v", err)
	}
	got := make([]byte, len(want))
	if _, err := io.ReadFull(stream, got); err != nil {
		t.Fatalf("read failed: %v", err)
	}
	if !bytes.Equal(got, want) {
		t.Fatalf("echo mismatch: got %q, want %q", got, want)
	}
}
