package tunnel

import (
	"context"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/OutlineFoundation/go-tun2socks/core"
	"github.com/OutlineFoundation/go-tun2socks/tun"
	"github.com/songgao/water"
	"golang.getoutline.org/sdk/transport"

	"outline-craft/bridge/internal/config"
	"outline-craft/bridge/internal/dns"
	"outline-craft/bridge/internal/proxy"
)

const (
	resolverDir    = "/etc/resolver"
	managedMarker       = "# Managed by Tadar"
	legacyManagedMarker = "# Managed by Outline Craft"
	defaultMTU     = 1500
	udpIdleTimeout = 45 * time.Second
)

// UtunEngine implements true kernel-level macOS domain-based split tunneling using:
//   - A real utun interface via Outline's go-tun2socks (lwIP userspace TCP/IP stack).
//   - Per-domain macOS resolver files in /etc/resolver/<domain> pointing to our local Fake-IP DNS server.
//   - Routing ONLY the synthetic Fake-IP ranges (198.18.0.0/15 and fd00:198:18::/64) into utun.
//   - Translating synthetic IPs back to real domain names before dialing via Outline SDK,
//     completely eliminating shared-CDN IP collisions and plaintext DNS leaks.
type UtunEngine struct {
	pool           *dns.FakeIPPool
	dialer         transport.StreamDialer
	packetListener transport.PacketListener
	counter        *proxy.TrafficCounter
	dnsPort        int
	logFn          func(string)

	tunDev    io.ReadWriteCloser
	tunName   string
	lwipStack core.LWIPStack
	stopCh    chan struct{}
	mu        sync.Mutex
	running   bool
}

func NewUtunEngine(
	pool *dns.FakeIPPool,
	dialer transport.StreamDialer,
	packetListener transport.PacketListener,
	counter *proxy.TrafficCounter,
	dnsPort int,
	logFn func(string),
) *UtunEngine {
	return &UtunEngine{
		pool:           pool,
		dialer:         dialer,
		packetListener: packetListener,
		counter:        counter,
		dnsPort:        dnsPort,
		logFn:          logFn,
		stopCh:         make(chan struct{}),
	}
}

func (e *UtunEngine) InterfaceName() string {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.tunName
}

// Start opens the utun interface, installs Fake-IP IPv4/IPv6 routes, writes /etc/resolver files,
// and starts forwarding packets through the Outline SDK.
// Requires root privileges (uid == 0).
func (e *UtunEngine) Start(rules []config.DomainRule) error {
	if os.Geteuid() != 0 {
		return fmt.Errorf("utun split-tunnel mode requires administrator (root) privileges")
	}

	tunDev, err := tun.OpenTunDevice("", dns.FakeIPv4GW, dns.FakeIPv4GW, dns.FakeIPv4Mask, nil, false)
	if err != nil {
		return fmt.Errorf("failed to open macOS utun device: %w", err)
	}

	tunName := ""
	if iface, ok := tunDev.(*water.Interface); ok {
		tunName = iface.Name()
	}
	if tunName == "" {
		_ = tunDev.Close()
		return fmt.Errorf("could not determine created utun interface name")
	}

	// Configure IPv6 ULA address and MTU on utun.
	_ = exec.Command("/sbin/ifconfig", tunName, "inet6", fmt.Sprintf("%s/%s", dns.FakeIPv6GW, dns.FakeIPv6Prefix)).Run()
	_ = exec.Command("/sbin/ifconfig", tunName, "mtu", strconv.Itoa(defaultMTU)).Run()

	// Route ONLY the Fake-IP subnets into utun. All normal traffic uses the physical interface!
	if out, err := exec.Command("/sbin/route", "-n", "add", "-net", dns.FakeIPv4CIDR, "-interface", tunName).CombinedOutput(); err != nil {
		// Replace existing stale route if present.
		_ = exec.Command("/sbin/route", "-n", "delete", "-net", dns.FakeIPv4CIDR).Run()
		if out2, err2 := exec.Command("/sbin/route", "-n", "add", "-net", dns.FakeIPv4CIDR, "-interface", tunName).CombinedOutput(); err2 != nil {
			_ = tunDev.Close()
			return fmt.Errorf("failed to add IPv4 Fake-IP route (%s): %s / %s", tunName, string(out), string(out2))
		}
	}
	_ = exec.Command("/sbin/route", "-n", "add", "-inet6", "-net", dns.FakeIPv6CIDR, "-interface", tunName).Run()

	// Initialize Outline's lwIP userspace TCP/IP stack.
	lwip := core.NewLWIPStack()
	core.RegisterTCPConnHandler(&outlineTCPHandler{
		pool:    e.pool,
		dialer:  e.dialer,
		counter: e.counter,
	})
	core.RegisterUDPConnHandler(&outlineUDPHandler{
		pool:           e.pool,
		packetListener: e.packetListener,
		counter:        e.counter,
	})
	core.RegisterOutputFn(func(data []byte) (int, error) {
		return tunDev.Write(data)
	})

	e.mu.Lock()
	e.tunDev = tunDev
	e.tunName = tunName
	e.lwipStack = lwip
	e.running = true
	e.stopCh = make(chan struct{})
	e.mu.Unlock()

	if err := e.SyncResolvers(rules); err != nil {
		_ = e.Stop()
		return err
	}

	// Pump packets from macOS utun -> lwIP stack.
	go e.readLoop(tunDev, lwip)
	e.log(fmt.Sprintf("utun interface %s active (routes: %s, %s)", tunName, dns.FakeIPv4CIDR, dns.FakeIPv6CIDR))
	return nil
}

func (e *UtunEngine) readLoop(dev io.ReadCloser, stack core.LWIPStack) {
	buf := make([]byte, defaultMTU+128)
	for {
		n, err := dev.Read(buf)
		if err != nil {
			select {
			case <-e.stopCh:
				return
			default:
				e.log(fmt.Sprintf("utun read loop ended: %v", err))
				return
			}
		}
		if n > 0 {
			_, _ = stack.Write(buf[:n])
		}
	}
}

// SyncResolvers reconciles /etc/resolver/<domain> files to match the active enabled DomainRules.
// Only files containing Tadar's managed marker are created, updated, or removed.
func (e *UtunEngine) SyncResolvers(rules []config.DomainRule) error {
	if os.Geteuid() != 0 {
		return nil
	}
	if err := os.MkdirAll(resolverDir, 0755); err != nil {
		return fmt.Errorf("failed to create %s: %w", resolverDir, err)
	}

	desired := make(map[string]struct{})
	for _, base := range config.ResolverDomains(rules) {
		desired[base] = struct{}{}
	}

	// Remove stale managed resolver files.
	entries, _ := os.ReadDir(resolverDir)
	for _, ent := range entries {
		if ent.IsDir() {
			continue
		}
		path := filepath.Join(resolverDir, ent.Name())
		if !isManagedResolverFile(path) {
			continue
		}
		if _, keep := desired[ent.Name()]; !keep {
			_ = os.Remove(path)
		}
	}

	// Write current managed resolver files.
	content := fmt.Sprintf("%s\nnameserver 127.0.0.1\nport %d\ntimeout 3\n", managedMarker, e.dnsPort)
	for domain := range desired {
		path := filepath.Join(resolverDir, domain)
		// Never overwrite an unmanaged user resolver file.
		if _, err := os.Stat(path); err == nil && !isManagedResolverFile(path) {
			e.log(fmt.Sprintf("skipping existing unmanaged resolver file %s", path))
			continue
		}
		if err := os.WriteFile(path, []byte(content), 0644); err != nil {
			return fmt.Errorf("failed to write resolver file %s: %w", path, err)
		}
	}

	flushMacOSDNSCache()
	return nil
}

// Stop removes managed /etc/resolver files, deletes Fake-IP routes, and closes the utun device.
func (e *UtunEngine) Stop() error {
	e.mu.Lock()
	if !e.running {
		e.mu.Unlock()
		return nil
	}
	e.running = false
	close(e.stopCh)
	tunDev := e.tunDev
	tunName := e.tunName
	lwip := e.lwipStack
	e.tunDev = nil
	e.tunName = ""
	e.lwipStack = nil
	e.mu.Unlock()

	CleanupManagedResolvers()
	_ = exec.Command("/sbin/route", "-n", "delete", "-net", dns.FakeIPv4CIDR).Run()
	_ = exec.Command("/sbin/route", "-n", "delete", "-inet6", "-net", dns.FakeIPv6CIDR).Run()

	if lwip != nil {
		_ = lwip.Close()
	}
	if tunDev != nil {
		_ = tunDev.Close()
	}
	if tunName != "" {
		e.log(fmt.Sprintf("utun interface %s torn down", tunName))
	}
	flushMacOSDNSCache()
	return nil
}

// CleanupManagedResolvers removes every file in /etc/resolver tagged with Tadar's marker.
func CleanupManagedResolvers() {
	entries, err := os.ReadDir(resolverDir)
	if err != nil {
		return
	}
	for _, ent := range entries {
		if ent.IsDir() {
			continue
		}
		path := filepath.Join(resolverDir, ent.Name())
		if isManagedResolverFile(path) {
			_ = os.Remove(path)
		}
	}
}

func isManagedResolverFile(path string) bool {
	b, err := os.ReadFile(path)
	if err != nil {
		return false
	}
	s := string(b)
	return strings.HasPrefix(s, managedMarker) || strings.HasPrefix(s, legacyManagedMarker)
}

func flushMacOSDNSCache() {
	_ = exec.Command("/usr/bin/dscacheutil", "-flushcache").Run()
	_ = exec.Command("/usr/bin/killall", "-HUP", "mDNSResponder").Run()
}

func (e *UtunEngine) log(msg string) {
	if e.logFn != nil {
		e.logFn(msg)
	}
}

// --- lwIP TCP Handler ---

type outlineTCPHandler struct {
	pool    *dns.FakeIPPool
	dialer  transport.StreamDialer
	counter *proxy.TrafficCounter
}

func (h *outlineTCPHandler) Handle(conn net.Conn, target *net.TCPAddr) error {
	destAddr := target.String()
	// Reverse-lookup synthetic Fake-IP back to the real domain name!
	// The Outline server performs remote DNS resolution, avoiding both shared-CDN collisions and DNS leaks.
	if domain, ok := h.pool.Lookup(target.IP); ok {
		destAddr = net.JoinHostPort(domain, strconv.Itoa(target.Port))
	} else if h.pool.IsFakeIP(target.IP) {
		_ = conn.Close()
		return fmt.Errorf("stale synthetic IP %s has no active domain mapping", target.IP)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	remote, err := h.dialer.DialStream(ctx, destAddr)
	cancel()
	if err != nil {
		_ = conn.Close()
		return err
	}

	if h.counter != nil {
		h.counter.ConnOpened()
	}

	go func() {
		defer conn.Close()
		defer remote.Close()
		if h.counter != nil {
			defer h.counter.ConnClosed()
		}
		proxy.RelayBiDirectional(conn, remote, h.counter)
	}()
	return nil
}

// --- lwIP UDP Handler ---

type outlineUDPHandler struct {
	pool           *dns.FakeIPPool
	packetListener transport.PacketListener
	counter        *proxy.TrafficCounter
	mu             sync.Mutex
	sessions       map[core.UDPConn]*udpSession
}

type udpSession struct {
	remote     net.PacketConn
	fakeIPMap  map[string]net.IP // remoteAddrStr -> original synthetic IP
	mu         sync.Mutex
	lastActive time.Time
}

func (h *outlineUDPHandler) Connect(conn core.UDPConn, target *net.UDPAddr) error {
	if h.packetListener == nil {
		return fmt.Errorf("UDP packet listener unavailable")
	}
	remote, err := h.packetListener.ListenPacket(context.Background())
	if err != nil {
		return err
	}

	sess := &udpSession{
		remote:     remote,
		fakeIPMap:  make(map[string]net.IP),
		lastActive: time.Now(),
	}

	h.mu.Lock()
	if h.sessions == nil {
		h.sessions = make(map[core.UDPConn]*udpSession)
	}
	h.sessions[conn] = sess
	h.mu.Unlock()

	go func() {
		defer h.closeSession(conn)
		buf := make([]byte, 65535)
		for {
			_ = remote.SetReadDeadline(time.Now().Add(udpIdleTimeout))
			n, from, err := remote.ReadFrom(buf)
			if err != nil {
				return
			}
			srcAddr, ok := from.(*net.UDPAddr)
			if !ok {
				continue
			}
			sess.mu.Lock()
			sess.lastActive = time.Now()
			if fakeIP, mapped := sess.fakeIPMap[srcAddr.String()]; mapped {
				srcAddr = &net.UDPAddr{IP: fakeIP, Port: srcAddr.Port}
			}
			sess.mu.Unlock()

			if _, err := conn.WriteFrom(buf[:n], srcAddr); err != nil {
				return
			}
			if h.counter != nil {
				h.counter.AddDown(uint64(n))
			}
		}
	}()
	return nil
}

func (h *outlineUDPHandler) ReceiveTo(conn core.UDPConn, data []byte, addr *net.UDPAddr) error {
	h.mu.Lock()
	sess, ok := h.sessions[conn]
	h.mu.Unlock()
	if !ok {
		return fmt.Errorf("UDP session not found")
	}

	dst := addr
	if domain, isFake := h.pool.Lookup(addr.IP); isFake {
		resolved, err := net.ResolveUDPAddr("udp", net.JoinHostPort(domain, strconv.Itoa(addr.Port)))
		if err != nil {
			return err
		}
		sess.mu.Lock()
		sess.fakeIPMap[resolved.String()] = append(net.IP(nil), addr.IP...)
		sess.mu.Unlock()
		dst = resolved
	}

	sess.mu.Lock()
	sess.lastActive = time.Now()
	sess.mu.Unlock()

	if _, err := sess.remote.WriteTo(data, dst); err != nil {
		return err
	}
	if h.counter != nil {
		h.counter.AddUp(uint64(len(data)))
	}
	return nil
}

func (h *outlineUDPHandler) closeSession(conn core.UDPConn) {
	h.mu.Lock()
	sess, ok := h.sessions[conn]
	delete(h.sessions, conn)
	h.mu.Unlock()
	if ok && sess != nil {
		_ = sess.remote.Close()
	}
	_ = conn.Close()
}
