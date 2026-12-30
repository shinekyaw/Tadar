package config

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"golang.getoutline.org/sdk/x/configurl"
	"gopkg.in/yaml.v3"
)

// ServerInfo contains non-sensitive metadata suitable for displaying in the UI and logs.
type ServerInfo struct {
	Name            string `json:"name"`
	Host            string `json:"host"`
	Port            int    `json:"port"`
	Method          string `json:"method"`
	HasPrefix       bool   `json:"hasPrefix"`
	IsDynamic       bool   `json:"isDynamic"`
	IsOutlineSDKURL bool   `json:"isOutlineSdkUrl"`
	TransportDesc   string `json:"transportDesc"`
}

// ResolvedConfig holds the sanitized display metadata plus the actual transport config string
// consumed by Outline SDK configurl.ProviderContainer.
type ResolvedConfig struct {
	Info            ServerInfo
	TransportConfig string
	RawKeyRedacted  string
}

// DomainRule represents a validated split-tunnel domain rule.
type DomainRule struct {
	ID      string `json:"id"`
	Pattern string `json:"pattern"`
	Enabled bool   `json:"enabled"`
}

var domainLabelRegex = regexp.MustCompile(`^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$`)

// NormalizeDomain trims whitespace, URL prefixes, paths, ports, and trailing dots.
func NormalizeDomain(input string) string {
	s := strings.TrimSpace(strings.ToLower(input))
	if s == "" {
		return ""
	}
	// Strip scheme if user pasted a URL.
	if idx := strings.Index(s, "://"); idx != -1 {
		s = s[idx+3:]
	}
	// Strip path, query, fragment.
	for _, sep := range []string{"/", "?", "#"} {
		if idx := strings.Index(s, sep); idx != -1 {
			s = s[:idx]
		}
	}
	// Strip port if present (and not a bare IPv6 literal).
	if host, _, err := net.SplitHostPort(s); err == nil {
		s = host
	}
	s = strings.TrimSuffix(s, ".")
	return s
}

// ValidateDomain validates an exact domain (e.g. "example.com") or wildcard domain ("*.example.com").
// Returns the normalized pattern or an error explaining why it is invalid.
func ValidateDomain(input string) (string, error) {
	norm := NormalizeDomain(input)
	if norm == "" {
		return "", errors.New("domain cannot be empty")
	}
	if len(norm) > 253 {
		return "", errors.New("domain exceeds maximum length of 253 characters")
	}
	if strings.ContainsAny(norm, " \t\r\n") {
		return "", errors.New("domain cannot contain whitespace")
	}
	if net.ParseIP(norm) != nil {
		return "", errors.New("enter a domain name rather than an IP address")
	}

	isWildcard := false
	base := norm
	if strings.HasPrefix(norm, "*.") {
		isWildcard = true
		base = strings.TrimPrefix(norm, "*.")
	} else if strings.Contains(norm, "*") {
		return "", errors.New("wildcards are only supported at the start as '*.example.com'")
	}

	if strings.Contains(base, "*") {
		return "", errors.New("only a single leading wildcard ('*.') is supported")
	}
	if strings.HasPrefix(base, ".") || strings.HasSuffix(base, ".") || strings.Contains(base, "..") {
		return "", errors.New("domain contains empty label")
	}

	labels := strings.Split(base, ".")
	if len(labels) < 2 {
		return "", errors.New("enter a valid domain with a TLD (e.g. example.com or *.example.com)")
	}
	for _, label := range labels {
		if !domainLabelRegex.MatchString(label) {
			return "", fmt.Errorf("invalid domain label %q", label)
		}
	}
	tld := labels[len(labels)-1]
	if isAllDigits(tld) {
		return "", errors.New("top-level domain cannot be all numeric")
	}

	if isWildcard {
		return "*." + base, nil
	}
	return base, nil
}

func isAllDigits(s string) bool {
	if s == "" {
		return false
	}
	for _, r := range s {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

// BaseDomain returns the registrable/base domain used for macOS /etc/resolver/<base>.
func BaseDomain(pattern string) string {
	norm := NormalizeDomain(pattern)
	return strings.TrimPrefix(norm, "*.")
}

// IsWildcard returns true when pattern starts with "*.".
func IsWildcard(pattern string) bool {
	return strings.HasPrefix(NormalizeDomain(pattern), "*.")
}

// MatchesHost reports whether host matches a single normalized rule pattern.
//   - "example.com" matches "example.com" (exact).
//   - "*.example.com" matches subdomains like "api.example.com" and "a.b.example.com".
func MatchesHost(host, pattern string) bool {
	h := NormalizeDomain(host)
	p := NormalizeDomain(pattern)
	if h == "" || p == "" {
		return false
	}
	if strings.HasPrefix(p, "*.") {
		base := strings.TrimPrefix(p, "*.")
		return strings.HasSuffix(h, "."+base)
	}
	return h == p
}

// MatchRules reports whether host matches any enabled rule, and returns the matching pattern.
func MatchRules(host string, rules []DomainRule) (bool, string) {
	h := NormalizeDomain(host)
	if h == "" {
		return false, ""
	}
	for _, r := range rules {
		if !r.Enabled {
			continue
		}
		if MatchesHost(h, r.Pattern) {
			return true, r.Pattern
		}
	}
	return false, ""
}

// ResolverDomains returns the deduplicated set of base domains for /etc/resolver/<domain> files.
// macOS mDNSResponder checks /etc/resolver/<domain> for both <domain> and all subdomains.
func ResolverDomains(rules []DomainRule) []string {
	seen := make(map[string]struct{})
	var out []string
	for _, r := range rules {
		if !r.Enabled {
			continue
		}
		base := BaseDomain(r.Pattern)
		if base == "" {
			continue
		}
		if _, exists := seen[base]; exists {
			continue
		}
		seen[base] = struct{}{}
		out = append(out, base)
	}
	return out
}

// providerYAML represents Outline's dynamic YAML/JSON access key format.
type providerYAML struct {
	Transport any `yaml:"transport" json:"transport"`
	Error     *struct {
		Message string `yaml:"message" json:"message"`
		Details string `yaml:"details" json:"details"`
	} `yaml:"error" json:"error"`
	Server     string `yaml:"server" json:"server"`
	ServerPort int    `yaml:"server_port" json:"server_port"`
	Password   string `yaml:"password" json:"password"`
	Method     string `yaml:"method" json:"method"`
	Prefix     string `yaml:"prefix" json:"prefix"`
}

// ParseAccessKey parses an Outline access key (ss://, ssconf://, Outline JSON/YAML, or SDK configurl).
// Sensitive credentials are never included in returned error strings or ServerInfo.
func ParseAccessKey(ctx context.Context, rawKey string) (*ResolvedConfig, error) {
	trimmed := strings.TrimSpace(rawKey)
	if trimmed == "" {
		return nil, errors.New("access key cannot be empty")
	}

	// Dynamic access key (ssconf://) -> fetch remote config over HTTPS.
	if strings.HasPrefix(strings.ToLower(trimmed), "ssconf://") {
		return fetchDynamicKey(ctx, trimmed)
	}

	// Try Outline YAML / legacy JSON format first if it looks like an object.
	if strings.HasPrefix(trimmed, "{") || (strings.Contains(trimmed, "\n") && strings.Contains(trimmed, ":")) {
		return parseObjectConfig(ctx, trimmed, false)
	}

	// Standard ss:// or Outline SDK configurl chain.
	return parseURLOrSDKConfig(trimmed, false)
}

func fetchDynamicKey(ctx context.Context, raw string) (*ResolvedConfig, error) {
	// Extract optional fragment name (#ServerName) before fetching.
	fragmentName := ""
	withoutFrag := raw
	if idx := strings.Index(raw, "#"); idx != -1 {
		if decoded, err := url.QueryUnescape(raw[idx+1:]); err == nil {
			fragmentName = decoded
		} else {
			fragmentName = raw[idx+1:]
		}
		withoutFrag = raw[:idx]
	}

	fetchURL := "https://" + withoutFrag[len("ssconf://"):]
	parsed, err := url.Parse(fetchURL)
	if err != nil || parsed.Host == "" {
		return nil, errors.New("invalid ssconf:// dynamic access key URL")
	}

	reqCtx, cancel := context.WithTimeout(ctx, 12*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, fetchURL, nil)
	if err != nil {
		return nil, errors.New("failed to build dynamic key request")
	}
	req.Header.Set("User-Agent", "Tadar/1.0")

	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("failed to fetch dynamic access key from %s: %w", parsed.Host, err)
	}
	defer resp.Body.Close()

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("dynamic key server %s returned HTTP %d", parsed.Host, resp.StatusCode)
	}

	body, err := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
	if err != nil {
		return nil, errors.New("failed to read dynamic access key response")
	}
	content := strings.TrimSpace(string(body))
	if content == "" {
		return nil, errors.New("dynamic access key response was empty")
	}

	var resolved *ResolvedConfig
	if strings.HasPrefix(content, "{") || strings.Contains(content, "transport:") || strings.Contains(content, "server_port:") || strings.Contains(content, "error:") {
		resolved, err = parseObjectConfig(ctx, content, true)
	} else {
		resolved, err = parseURLOrSDKConfig(content, true)
	}
	if err != nil {
		return nil, err
	}
	if fragmentName != "" {
		resolved.Info.Name = fragmentName
	} else if resolved.Info.Name == "" || resolved.Info.Name == resolved.Info.Host {
		resolved.Info.Name = parsed.Host
	}
	resolved.Info.IsDynamic = true
	return resolved, nil
}

func parseObjectConfig(ctx context.Context, content string, isDynamic bool) (*ResolvedConfig, error) {
	var cfg providerYAML
	if err := yaml.Unmarshal([]byte(content), &cfg); err != nil {
		return nil, fmt.Errorf("invalid access key configuration format: %w", err)
	}
	if cfg.Error != nil && cfg.Error.Message != "" {
		if cfg.Error.Details != "" {
			return nil, fmt.Errorf("%s (%s)", cfg.Error.Message, cfg.Error.Details)
		}
		return nil, errors.New(cfg.Error.Message)
	}
	if cfg.Transport != nil {
		if s, ok := cfg.Transport.(string); ok {
			return parseURLOrSDKConfig(s, isDynamic)
		}
		// Nested transport map is not currently flattened by configurl; marshal as JSON for future extensibility.
		rawJSON, _ := json.Marshal(cfg.Transport)
		if strings.Contains(string(rawJSON), "ss://") {
			var m map[string]any
			if json.Unmarshal(rawJSON, &m) == nil {
				if v, ok := m["url"].(string); ok {
					return parseURLOrSDKConfig(v, isDynamic)
				}
			}
		}
		return nil, errors.New("unsupported nested YAML transport object")
	}
	// Legacy Shadowsocks JSON format: { server, server_port, method, password, prefix }
	if cfg.Server != "" && cfg.ServerPort > 0 && cfg.Method != "" && cfg.Password != "" {
		userInfo := base64.RawURLEncoding.EncodeToString([]byte(cfg.Method + ":" + cfg.Password))
		u := &url.URL{
			Scheme: "ss",
			User:   url.User(userInfo),
			Host:   net.JoinHostPort(cfg.Server, strconv.Itoa(cfg.ServerPort)),
		}
		if cfg.Prefix != "" {
			q := url.Values{}
			q.Set("prefix", cfg.Prefix)
			u.RawQuery = q.Encode()
		}
		return parseURLOrSDKConfig(u.String(), isDynamic)
	}
	_ = ctx
	return nil, errors.New("access key configuration is missing required fields (transport or server/server_port/method/password)")
}

func parseURLOrSDKConfig(raw string, isDynamic bool) (*ResolvedConfig, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return nil, errors.New("invalid access key")
	}

	// Support legacy ss://base64(method:password@host:port)#name as well as SIP002 ss://base64(method:password)@host:port/?prefix=...#name.
	if strings.HasPrefix(strings.ToLower(trimmed), "ss://") && !strings.Contains(trimmed, "|") {
		normalized, info, err := parseShadowsocksURL(trimmed)
		if err != nil {
			return nil, err
		}
		info.IsDynamic = isDynamic
		sanitized, sErr := configurl.SanitizeConfig(normalized)
		if sErr != nil {
			sanitized = fmt.Sprintf("ss://***@%s:%d", info.Host, info.Port)
		}
		return &ResolvedConfig{
			Info:            info,
			TransportConfig: normalized,
			RawKeyRedacted:  sanitized,
		}, nil
	}

	// Validate general Outline SDK configurl chain (e.g. "split:2|ss://..." or "socks5://...").
	// Reject bare words or unknown schemes that configurl.ParseConfig treats as opaque tokens.
	if !hasKnownTransportScheme(trimmed) {
		return nil, errors.New("invalid access key: expected an ss://, ssconf://, or supported Outline transport URL")
	}
	if _, err := configurl.ParseConfig(trimmed); err != nil {
		return nil, fmt.Errorf("invalid Outline transport configuration: %w", err)
	}
	sanitized, err := configurl.SanitizeConfig(trimmed)
	if err != nil {
		sanitized = "outline-transport://***"
	}

	// Attempt to extract host/port/method metadata if an ss:// segment exists.
	info := ServerInfo{
		Name:            "Outline Server",
		Method:          "Outline SDK",
		IsDynamic:       isDynamic,
		IsOutlineSDKURL: true,
		TransportDesc:   sanitized,
	}
	for _, seg := range strings.Split(trimmed, "|") {
		seg = strings.TrimSpace(seg)
		if strings.HasPrefix(strings.ToLower(seg), "ss://") {
			if _, ssInfo, err := parseShadowsocksURL(seg); err == nil {
				info.Name = ssInfo.Name
				info.Host = ssInfo.Host
				info.Port = ssInfo.Port
				info.Method = ssInfo.Method
				info.HasPrefix = ssInfo.HasPrefix
			}
		}
	}
	return &ResolvedConfig{
		Info:            info,
		TransportConfig: trimmed,
		RawKeyRedacted:  sanitized,
	}, nil
}

func parseShadowsocksURL(raw string) (string, ServerInfo, error) {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || !strings.EqualFold(u.Scheme, "ss") {
		return "", ServerInfo{}, errors.New("invalid ss:// access key URL")
	}

	name := ""
	if u.Fragment != "" {
		if decoded, err := url.QueryUnescape(u.Fragment); err == nil {
			name = decoded
		} else {
			name = u.Fragment
		}
	}

	host := ""
	port := 0
	method := ""
	password := ""

	if u.User == nil && u.Host != "" && !strings.Contains(u.Host, ":") {
		// Legacy format: ss://BASE64(method:password@host:port)#name
		decoded, err := decodeBase64Flexible(u.Host)
		if err != nil {
			return "", ServerInfo{}, errors.New("invalid legacy ss:// access key encoding")
		}
		atIdx := strings.LastIndex(string(decoded), "@")
		if atIdx == -1 {
			return "", ServerInfo{}, errors.New("legacy ss:// key missing server address")
		}
		cred := string(decoded)[:atIdx]
		addr := string(decoded)[atIdx+1:]
		colonIdx := strings.Index(cred, ":")
		if colonIdx == -1 {
			return "", ServerInfo{}, errors.New("legacy ss:// key missing cipher or password")
		}
		method = cred[:colonIdx]
		password = cred[colonIdx+1:]
		h, pStr, err := net.SplitHostPort(addr)
		if err != nil {
			return "", ServerInfo{}, errors.New("legacy ss:// key contains invalid host:port")
		}
		p, err := strconv.Atoi(pStr)
		if err != nil || p <= 0 || p > 65535 {
			return "", ServerInfo{}, errors.New("invalid server port in access key")
		}
		host = h
		port = p
	} else {
		// SIP002 format: ss://BASE64(method:password)@host:port/?prefix=...#name
		if u.Host == "" {
			return "", ServerInfo{}, errors.New("access key is missing server host")
		}
		h, pStr, err := net.SplitHostPort(u.Host)
		if err != nil {
			return "", ServerInfo{}, errors.New("access key is missing valid server port")
		}
		p, err := strconv.Atoi(pStr)
		if err != nil || p <= 0 || p > 65535 {
			return "", ServerInfo{}, errors.New("invalid server port in access key")
		}
		host = h
		port = p

		if u.User == nil {
			return "", ServerInfo{}, errors.New("access key is missing credentials")
		}
		userStr := u.User.String()
		if pw, hasPW := u.User.Password(); hasPW {
			method = u.User.Username()
			password = pw
		} else {
			decoded, err := decodeBase64Flexible(userStr)
			if err != nil {
				return "", ServerInfo{}, errors.New("invalid base64 credentials in ss:// access key")
			}
			colonIdx := strings.Index(string(decoded), ":")
			if colonIdx == -1 {
				return "", ServerInfo{}, errors.New("ss:// credentials missing method:password separator")
			}
			method = string(decoded)[:colonIdx]
			password = string(decoded)[colonIdx+1:]
		}
	}

	if method == "" || password == "" {
		return "", ServerInfo{}, errors.New("access key is missing cipher method or password")
	}

	// Rebuild canonical SIP002 URL for Outline SDK configurl (strip fragment, preserve query params like prefix=).
	canonUser := base64.RawURLEncoding.EncodeToString([]byte(method + ":" + password))
	canon := &url.URL{
		Scheme:   "ss",
		User:     url.User(canonUser),
		Host:     net.JoinHostPort(host, strconv.Itoa(port)),
		RawQuery: u.RawQuery,
	}

	q := u.Query()
	hasPrefix := q.Get("prefix") != ""
	if name == "" {
		name = host
	}
	transportDesc := "Shadowsocks AEAD"
	if hasPrefix {
		transportDesc = "Shadowsocks AEAD + Prefix Obfuscation"
	}

	return canon.String(), ServerInfo{
		Name:          name,
		Host:          host,
		Port:          port,
		Method:        method,
		HasPrefix:     hasPrefix,
		TransportDesc: transportDesc,
	}, nil
}

var allowedTransportSchemes = map[string]bool{
	"ss":       true,
	"socks5":   true,
	"tls":      true,
	"tlsfrag":  true,
	"split":    true,
	"override": true,
	"ws":       true,
	"wss":      true,
	"dohttp":   true,
	"dot":      true,
}

func hasKnownTransportScheme(raw string) bool {
	foundKnown := false
	for _, seg := range strings.Split(raw, "|") {
		s := strings.TrimSpace(strings.ToLower(seg))
		if s == "" {
			return false
		}
		if idx := strings.Index(s, "://"); idx > 0 {
			scheme := s[:idx]
			if !allowedTransportSchemes[scheme] {
				return false
			}
			foundKnown = true
			continue
		}
		// Allow prefix modifier segments like "split:2" or "tlsfrag:1" only when paired with a real URL.
		if idx := strings.Index(s, ":"); idx > 0 {
			scheme := s[:idx]
			if !allowedTransportSchemes[scheme] {
				return false
			}
			continue
		}
		return false
	}
	return foundKnown
}

func decodeBase64Flexible(s string) ([]byte, error) {
	s = strings.TrimSpace(s)
	encodings := []*base64.Encoding{
		base64.RawURLEncoding,
		base64.URLEncoding,
		base64.RawStdEncoding,
		base64.StdEncoding,
	}
	for _, enc := range encodings {
		if b, err := enc.DecodeString(s); err == nil {
			return b, nil
		}
	}
	return nil, errors.New("invalid base64")
}
