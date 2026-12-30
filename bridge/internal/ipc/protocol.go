package ipc

import (
	"encoding/json"

	"outline-craft/bridge/internal/config"
	"outline-craft/bridge/internal/proxy"
)

// Request is a newline-delimited JSON-RPC command sent by the Swift macOS app to outline-bridge.
type Request struct {
	ID      string          `json:"id"`
	Method  string          `json:"method"`
	Params  json.RawMessage `json:"params,omitempty"`
}

// Response is emitted for each Request with matching ID.
type Response struct {
	ID     string `json:"id"`
	OK     bool   `json:"ok"`
	Result any    `json:"result,omitempty"`
	Error  string `json:"error,omitempty"`
}

// Event is an asynchronous notification emitted by outline-bridge.
type Event struct {
	Event string `json:"event"`
	Data  any    `json:"data,omitempty"`
}

// ConnectionState mirrors Outline's VPN lifecycle states.
type ConnectionState string

const (
	StateDisconnected  ConnectionState = "disconnected"
	StateConnecting    ConnectionState = "connecting"
	StateConnected     ConnectionState = "connected"
	StateReconnecting  ConnectionState = "reconnecting"
	StateDisconnecting ConnectionState = "disconnecting"
	StateError         ConnectionState = "error"
)

// EngineMode controls how split tunneling is enforced on macOS.
type EngineMode string

const (
	// ModePAC uses macOS System Auto-Proxy (PAC) + local Outline HTTP/SOCKS5 proxy (works without root).
	ModePAC EngineMode = "pac"
	// ModeUtun uses a kernel utun interface + /etc/resolver + Fake-IP (requires root privileges).
	ModeUtun EngineMode = "utun"
)

// ConnectParams specifies the access key, domain rules, and split-tunnel mode.
type ConnectParams struct {
	AccessKey       string              `json:"accessKey"`
	Domains         []config.DomainRule `json:"domains"`
	Mode            EngineMode          `json:"mode"`
	ApplySystemRule bool                `json:"applySystemRule"`
	SOCKSPort       int                 `json:"socksPort,omitempty"`
	HTTPPort        int                 `json:"httpPort,omitempty"`
	PACPort         int                 `json:"pacPort,omitempty"`
	DNSPort         int                 `json:"dnsPort,omitempty"`
}

// ParseKeyParams specifies an access key to validate/parse without connecting.
type ParseKeyParams struct {
	AccessKey string `json:"accessKey"`
}

// UpdateDomainsParams updates active split-tunnel rules on the fly.
type UpdateDomainsParams struct {
	Domains []config.DomainRule `json:"domains"`
}

// DomainQueryParams requests matching check or remote DNS resolution.
type DomainQueryParams struct {
	Domain string `json:"domain"`
}

// StatusSnapshot reports live engine state, ports, and counters.
type StatusSnapshot struct {
	State          ConnectionState     `json:"state"`
	Mode           EngineMode          `json:"mode"`
	Server         *config.ServerInfo  `json:"server,omitempty"`
	SOCKSPort      int                 `json:"socksPort,omitempty"`
	HTTPPort       int                 `json:"httpPort,omitempty"`
	PACPort        int                 `json:"pacPort,omitempty"`
	PACURL         string              `json:"pacUrl,omitempty"`
	DNSPort        int                 `json:"dnsPort,omitempty"`
	UtunInterface  string              `json:"utunInterface,omitempty"`
	AppliedService []string            `json:"appliedServices,omitempty"`
	ActiveDomains  int                 `json:"activeDomains"`
	FakeIPMappings int                 `json:"fakeIpMappings"`
	Stats          proxy.TrafficStats  `json:"stats"`
	ConnectedAt    int64               `json:"connectedAt,omitempty"`
	ErrorMessage   string              `json:"errorMessage,omitempty"`
	IsRoot         bool                `json:"isRoot"`
	ConnectivityOK bool                `json:"connectivityOk"`
	LatencyMs      int64               `json:"latencyMs,omitempty"`
	ProxyWarning   string              `json:"proxyWarning,omitempty"`
}
