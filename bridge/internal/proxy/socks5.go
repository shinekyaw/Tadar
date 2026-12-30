package proxy

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	"golang.getoutline.org/sdk/transport"
)

// TrafficStats tracks bytes transferred through the Outline tunnel.
type TrafficStats struct {
	BytesUp      uint64 `json:"bytesUp"`
	BytesDown    uint64 `json:"bytesDown"`
	ActiveConns  int64  `json:"activeConns"`
	TotalConns   uint64 `json:"totalConns"`
}

// TrafficCounter is safe for concurrent use across SOCKS5, HTTP, and utun handlers.
type TrafficCounter struct {
	up     atomic.Uint64
	down   atomic.Uint64
	active atomic.Int64
	total  atomic.Uint64
}

func (c *TrafficCounter) AddUp(n uint64)   { c.up.Add(n) }
func (c *TrafficCounter) AddDown(n uint64) { c.down.Add(n) }
func (c *TrafficCounter) ConnOpened() {
	c.active.Add(1)
	c.total.Add(1)
}
func (c *TrafficCounter) ConnClosed() { c.active.Add(-1) }
func (c *TrafficCounter) Snapshot() TrafficStats {
	return TrafficStats{
		BytesUp:     c.up.Load(),
		BytesDown:   c.down.Load(),
		ActiveConns: c.active.Load(),
		TotalConns:  c.total.Load(),
	}
}
func (c *TrafficCounter) Reset() {
	c.up.Store(0)
	c.down.Store(0)
	c.active.Store(0)
	c.total.Store(0)
}

// SOCKS5Server is a local RFC 1928 SOCKS5 proxy backed by Outline SDK StreamDialer & PacketListener.
// Supports TCP CONNECT (IPv4, IPv6, Domain) and UDP ASSOCIATE.
type SOCKS5Server struct {
	dialer         transport.StreamDialer
	packetListener transport.PacketListener
	counter        *TrafficCounter
	ln             net.Listener
	port           int
	mu             sync.Mutex
	closed         bool
}

func NewSOCKS5Server(dialer transport.StreamDialer, packetListener transport.PacketListener, counter *TrafficCounter) *SOCKS5Server {
	return &SOCKS5Server{
		dialer:         dialer,
		packetListener: packetListener,
		counter:        counter,
	}
}

func (s *SOCKS5Server) Start(preferredPort int) error {
	ln, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", preferredPort))
	if err != nil {
		ln, err = net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			return fmt.Errorf("failed to start SOCKS5 proxy: %w", err)
		}
	}
	s.ln = ln
	s.port = ln.Addr().(*net.TCPAddr).Port

	go s.serve()
	return nil
}

func (s *SOCKS5Server) Port() int {
	return s.port
}

func (s *SOCKS5Server) Stop() error {
	s.mu.Lock()
	s.closed = true
	ln := s.ln
	s.mu.Unlock()
	if ln != nil {
		return ln.Close()
	}
	return nil
}

func (s *SOCKS5Server) serve() {
	for {
		conn, err := s.ln.Accept()
		if err != nil {
			s.mu.Lock()
			closed := s.closed
			s.mu.Unlock()
			if closed {
				return
			}
			continue
		}
		go s.handleConn(conn)
	}
}

func (s *SOCKS5Server) handleConn(client net.Conn) {
	defer client.Close()
	_ = client.SetDeadline(time.Now().Add(15 * time.Second))

	// Greeting: VER(1) NMETHODS(1) METHODS(N)
	header := make([]byte, 2)
	if _, err := io.ReadFull(client, header); err != nil || header[0] != 0x05 {
		return
	}
	methods := make([]byte, int(header[1]))
	if _, err := io.ReadFull(client, methods); err != nil {
		return
	}
	// Accept NO AUTH (0x00).
	if _, err := client.Write([]byte{0x05, 0x00}); err != nil {
		return
	}

	// Request: VER(1) CMD(1) RSV(1) ATYP(1) DST.ADDR DST.PORT(2)
	req := make([]byte, 4)
	if _, err := io.ReadFull(client, req); err != nil || req[0] != 0x05 {
		return
	}
	cmd := req[1]
	target, err := readSOCKS5Address(client, req[3])
	if err != nil {
		writeSOCKS5Reply(client, 0x08, nil) // Address type not supported
		return
	}

	// Clear handshake deadline for active streaming.
	_ = client.SetDeadline(time.Time{})

	switch cmd {
	case 0x01: // CONNECT
		s.handleConnect(client, target)
	case 0x03: // UDP ASSOCIATE
		s.handleUDPAssociate(client)
	default:
		writeSOCKS5Reply(client, 0x07, nil) // Command not supported
	}
}

func (s *SOCKS5Server) handleConnect(client net.Conn, target string) {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	remote, err := s.dialer.DialStream(ctx, target)
	cancel()
	if err != nil {
		writeSOCKS5Reply(client, 0x05, nil) // Connection refused / unreachable
		return
	}
	defer remote.Close()

	if err := writeSOCKS5Reply(client, 0x00, nil); err != nil {
		return
	}

	if s.counter != nil {
		s.counter.ConnOpened()
		defer s.counter.ConnClosed()
	}

	RelayBiDirectional(client, remote, s.counter)
}

func (s *SOCKS5Server) handleUDPAssociate(ctrlConn net.Conn) {
	if s.packetListener == nil {
		writeSOCKS5Reply(ctrlConn, 0x07, nil)
		return
	}
	localUDP, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		writeSOCKS5Reply(ctrlConn, 0x01, nil)
		return
	}
	defer localUDP.Close()

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	remotePkt, err := s.packetListener.ListenPacket(ctx)
	if err != nil {
		writeSOCKS5Reply(ctrlConn, 0x01, nil)
		return
	}
	defer remotePkt.Close()

	if err := writeSOCKS5Reply(ctrlConn, 0x00, localUDP.LocalAddr().(*net.UDPAddr)); err != nil {
		return
	}

	var clientAddrMu sync.RWMutex
	var clientAddr net.Addr

	// Relay local -> Outline server.
	go func() {
		buf := make([]byte, 65535)
		for {
			n, addr, err := localUDP.ReadFrom(buf)
			if err != nil {
				cancel()
				return
			}
			if n < 10 || buf[2] != 0x00 { // Drop fragmented packets
				continue
			}
			clientAddrMu.Lock()
			clientAddr = addr
			clientAddrMu.Unlock()

			dst, payload, err := parseSOCKS5UDPHeader(buf[:n])
			if err != nil {
				continue
			}
			udpAddr, err := net.ResolveUDPAddr("udp", dst)
			if err != nil {
				continue
			}
			if _, err := remotePkt.WriteTo(payload, udpAddr); err == nil && s.counter != nil {
				s.counter.AddUp(uint64(len(payload)))
			}
		}
	}()

	// Relay Outline server -> local.
	go func() {
		buf := make([]byte, 65535)
		for {
			n, src, err := remotePkt.ReadFrom(buf)
			if err != nil {
				cancel()
				return
			}
			clientAddrMu.RLock()
			cAddr := clientAddr
			clientAddrMu.RUnlock()
			if cAddr == nil {
				continue
			}
			pkt := buildSOCKS5UDPPacket(src.String(), buf[:n])
			if pkt == nil {
				continue
			}
			if _, err := localUDP.WriteTo(pkt, cAddr); err == nil && s.counter != nil {
				s.counter.AddDown(uint64(n))
			}
		}
	}()

	// Keep alive until TCP control socket closes.
	_, _ = io.Copy(io.Discard, ctrlConn)
}

func readSOCKS5Address(r io.Reader, atyp byte) (string, error) {
	var host string
	switch atyp {
	case 0x01: // IPv4
		buf := make([]byte, 4)
		if _, err := io.ReadFull(r, buf); err != nil {
			return "", err
		}
		host = net.IP(buf).String()
	case 0x03: // Domain
		lenBuf := make([]byte, 1)
		if _, err := io.ReadFull(r, lenBuf); err != nil {
			return "", err
		}
		buf := make([]byte, int(lenBuf[0]))
		if _, err := io.ReadFull(r, buf); err != nil {
			return "", err
		}
		host = string(buf)
	case 0x04: // IPv6
		buf := make([]byte, 16)
		if _, err := io.ReadFull(r, buf); err != nil {
			return "", err
		}
		host = net.IP(buf).String()
	default:
		return "", errors.New("unsupported address type")
	}
	portBuf := make([]byte, 2)
	if _, err := io.ReadFull(r, portBuf); err != nil {
		return "", err
	}
	port := binary.BigEndian.Uint16(portBuf)
	return net.JoinHostPort(host, strconv.Itoa(int(port))), nil
}

func writeSOCKS5Reply(w io.Writer, rep byte, bindAddr *net.UDPAddr) error {
	reply := []byte{0x05, rep, 0x00, 0x01, 0, 0, 0, 0, 0, 0}
	if bindAddr != nil {
		if ip4 := bindAddr.IP.To4(); ip4 != nil {
			copy(reply[4:8], ip4)
		}
		binary.BigEndian.PutUint16(reply[8:10], uint16(bindAddr.Port))
	}
	_, err := w.Write(reply)
	return err
}

func parseSOCKS5UDPHeader(pkt []byte) (string, []byte, error) {
	if len(pkt) < 7 {
		return "", nil, errors.New("short UDP packet")
	}
	atyp := pkt[3]
	offset := 4
	var host string
	switch atyp {
	case 0x01:
		if len(pkt) < offset+6 {
			return "", nil, errors.New("short IPv4 UDP header")
		}
		host = net.IP(pkt[offset : offset+4]).String()
		offset += 4
	case 0x03:
		dlen := int(pkt[offset])
		offset++
		if len(pkt) < offset+dlen+2 {
			return "", nil, errors.New("short domain UDP header")
		}
		host = string(pkt[offset : offset+dlen])
		offset += dlen
	case 0x04:
		if len(pkt) < offset+18 {
			return "", nil, errors.New("short IPv6 UDP header")
		}
		host = net.IP(pkt[offset : offset+16]).String()
		offset += 16
	default:
		return "", nil, errors.New("unsupported UDP ATYP")
	}
	port := binary.BigEndian.Uint16(pkt[offset : offset+2])
	offset += 2
	return net.JoinHostPort(host, strconv.Itoa(int(port))), pkt[offset:], nil
}

func buildSOCKS5UDPPacket(addr string, payload []byte) []byte {
	host, portStr, err := net.SplitHostPort(addr)
	if err != nil {
		return nil
	}
	port, err := strconv.Atoi(portStr)
	if err != nil {
		return nil
	}
	ip := net.ParseIP(host)
	var out []byte
	if ip != nil {
		if ip4 := ip.To4(); ip4 != nil {
			out = make([]byte, 0, 10+len(payload))
			out = append(out, 0, 0, 0, 0x01)
			out = append(out, ip4...)
		} else {
			out = make([]byte, 0, 22+len(payload))
			out = append(out, 0, 0, 0, 0x04)
			out = append(out, ip.To16()...)
		}
	} else {
		if len(host) > 255 {
			return nil
		}
		out = make([]byte, 0, 7+len(host)+len(payload))
		out = append(out, 0, 0, 0, 0x03, byte(len(host)))
		out = append(out, host...)
	}
	portBuf := make([]byte, 2)
	binary.BigEndian.PutUint16(portBuf, uint16(port))
	out = append(out, portBuf...)
	out = append(out, payload...)
	return out
}

// RelayBiDirectional copies bytes in both directions and updates TrafficCounter.
func RelayBiDirectional(client net.Conn, remote net.Conn, counter *TrafficCounter) {
	var wg sync.WaitGroup
	wg.Add(2)

	copyDir := func(dst, src net.Conn, isUp bool) {
		defer wg.Done()
		buf := make([]byte, 32*1024)
		for {
			n, err := src.Read(buf)
			if n > 0 {
				if _, wErr := dst.Write(buf[:n]); wErr != nil {
					break
				}
				if counter != nil {
					if isUp {
						counter.AddUp(uint64(n))
					} else {
						counter.AddDown(uint64(n))
					}
				}
			}
			if err != nil {
				break
			}
		}
		// Half-close write side if supported so protocols finish cleanly.
		if cw, ok := dst.(interface{ CloseWrite() error }); ok {
			_ = cw.CloseWrite()
		}
	}

	go copyDir(remote, client, true)
	go copyDir(client, remote, false)
	wg.Wait()
}
