package proxy

import (
	"context"
	"fmt"
	"net"
	"net/http"
	"time"

	"golang.getoutline.org/sdk/transport"
	"golang.getoutline.org/sdk/x/httpproxy"
)

// HTTPServer wraps the official Outline SDK x/httpproxy handler so HTTP/HTTPS CONNECT
// traffic (used by PAC files and browsers) flows through the Outline tunnel with byte counting.
type HTTPServer struct {
	dialer  transport.StreamDialer
	counter *TrafficCounter
	srv     *http.Server
	ln      net.Listener
	port    int
}

type countingDialer struct {
	inner   transport.StreamDialer
	counter *TrafficCounter
}

func (d *countingDialer) DialStream(ctx context.Context, raddr string) (transport.StreamConn, error) {
	conn, err := d.inner.DialStream(ctx, raddr)
	if err != nil {
		return nil, err
	}
	if d.counter != nil {
		d.counter.ConnOpened()
	}
	return &countingStreamConn{StreamConn: conn, counter: d.counter}, nil
}

type countingStreamConn struct {
	transport.StreamConn
	counter *TrafficCounter
	closed  bool
}

func (c *countingStreamConn) Read(p []byte) (int, error) {
	n, err := c.StreamConn.Read(p)
	if n > 0 && c.counter != nil {
		c.counter.AddDown(uint64(n))
	}
	return n, err
}

func (c *countingStreamConn) Write(p []byte) (int, error) {
	n, err := c.StreamConn.Write(p)
	if n > 0 && c.counter != nil {
		c.counter.AddUp(uint64(n))
	}
	return n, err
}

func (c *countingStreamConn) Close() error {
	if !c.closed {
		c.closed = true
		if c.counter != nil {
			c.counter.ConnClosed()
		}
	}
	return c.StreamConn.Close()
}

func NewHTTPServer(dialer transport.StreamDialer, counter *TrafficCounter) *HTTPServer {
	return &HTTPServer{
		dialer:  dialer,
		counter: counter,
	}
}

func (s *HTTPServer) Start(preferredPort int) error {
	ln, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", preferredPort))
	if err != nil {
		ln, err = net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			return fmt.Errorf("failed to start HTTP proxy: %w", err)
		}
	}
	s.ln = ln
	s.port = ln.Addr().(*net.TCPAddr).Port

	handler := httpproxy.NewProxyHandler(&countingDialer{inner: s.dialer, counter: s.counter})
	s.srv = &http.Server{
		Handler:           handler,
		ReadHeaderTimeout: 15 * time.Second,
	}
	go func() {
		_ = s.srv.Serve(ln)
	}()
	return nil
}

func (s *HTTPServer) Port() int {
	return s.port
}

func (s *HTTPServer) Stop() error {
	if s.srv != nil {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		return s.srv.Shutdown(ctx)
	}
	return nil
}
