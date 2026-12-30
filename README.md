# Tadar — Native macOS Split-Tunnel Outline Client

A native macOS VPN desktop application modeled closely on the official **Outline VPN** client (`OutlineFoundation/outline-apps`), rebuilt cleanly in **Swift + SwiftUI** and powered directly by the official **Outline SDK** (`golang.getoutline.org/sdk`) and **Outline `go-tun2socks`**, with **domain-based split tunneling** added.

> **Important:** Designed for private/internal distribution on macOS — no Mac App Store publication required. No mock VPN connections or simulated statuses: every connection, DNS probe, proxy hop, and packet tunnel is real.

---

## Pre-Implementation Analysis (Official Outline Client)

1. **Official Repository Inspected:** `OutlineFoundation/outline-apps` (and installed `/Applications/Outline.app` v1.19.1).
2. **Original macOS Architecture:** Hybrid **Cordova + Mac Catalyst** app (`org.outline.macos.client`) with:
   - Shared Lit/TypeScript web UI (`client/web/style.css`, `root_header`, `root_navigation`, `server_card`, `server_connection_indicator`).
   - `AppKitIntegration.framework` for the macOS menu bar tray icon.
   - `VpnExtension.appex` (`com.apple.networkextension.packet-tunnel`, `PacketTunnelProvider`).
   - Go networking engine (`client/go/outline/`) powered by `golang.getoutline.org/sdk v0.1.1`, `golang.getoutline.org/sdk/x v0.0.9-alpha.1`, and `github.com/OutlineFoundation/go-tun2socks v1.17.0`.
3. **Reusable Components:** The official **Outline Go SDK** (`configurl`, `transport/shadowsocks`, `dns`, `x/httpproxy`, `x/connectivity`) and **`go-tun2socks`** (`core` lwIP stack + `tun` macOS `utun` driver) are reused directly inside `bridge/`.
4. **Extend vs. Rebuild Decision:** Rebuilding the thin UI shell in native **Swift + SwiftUI** (reproducing Outline's exact HSL design tokens, layout, concentric indicator, server cards, drawer, and dialogs) while reusing the official Outline Go SDK gives faster native macOS responsiveness, cleaner modularity, and zero Cordova/Catalyst build overhead.
5. **macOS Network Extension Constraints:**
   - Compiling, signing, and activating `NEPacketTunnelProvider` System Extensions requires **full Xcode**, a paid **Apple Developer Program** account with the `packet-tunnel-provider-systemextension` entitlement, a **Developer ID Application** certificate + provisioning profile, Hardened Runtime, and notarization.
   - Because this development environment has Command Line Tools (Swift 6.4.4, Go 1.27.5) without full Xcode or signing identities, the app ships with two **real, working** split-tunneling engines today **plus** a drop-in `NetworkExtension/` reference target for future signed Developer ID builds.

---

## Architecture

```
Tadar.app (Native Swift + SwiftUI + AppKit Menu Bar)
├── Theme/OutlineTheme.swift         # Exact Outline HSL colors, typography, spacing
├── Views/                           # Servers, ServerCard, Indicator, Drawer, Domains, Dialogs, Diagnostics, About
├── State/AppStore.swift             # Central state, persistence, connection lifecycle
├── Services/
│   ├── KeychainService.swift        # Encrypted macOS Keychain storage for ss:// / ssconf:// keys
│   ├── PersistenceService.swift     # Non-sensitive metadata & domain rules (Application Support)
│   ├── DomainValidator.swift        # Instant exact & wildcard (*.example.com) domain validation
│   ├── VPNBackend.swift             # Pluggable seam (OutlineBridge today, NEPacketTunnelProvider later)
│   └── OutlineBridgeClient.swift    # JSON-RPC client (stdio for PAC, admin-elevated unix socket for utun)
└── Contents/Helpers/outline-bridge  # Compiled Go binary using official Outline SDK + go-tun2socks
    ├── internal/config/             # ss:// (SIP002 & legacy), ssconf:// dynamic, JSON/YAML, prefix obfuscation
    ├── internal/proxy/              # Local RFC 1928 SOCKS5 (TCP+UDP) & Outline SDK x/httpproxy
    ├── internal/dns/                # Fake-IP DNS server (198.18.0.0/15 & fd00:198:18::/64) + remote TCP DNS
    ├── internal/pac/                # Dynamic PAC server & macOS networksetup backup/restore
    ├── internal/tunnel/             # Kernel utun engine (go-tun2socks lwIP + /etc/resolver + IPv4/IPv6 routes)
    └── internal/ipc/                # Newline-delimited JSON-RPC protocol & events

NetworkExtension/                    # Reference NEPacketTunnelProvider System Extension for Developer ID builds
```

---

## How Domain-Based Split Tunneling Works

Two real split-tunnel engines are supported behind `VPNBackend`:

### 1. System Proxy (PAC) Mode — Default (Zero Admin Rights)
- Runs local Outline SDK **HTTP CONNECT** and **SOCKS5 (TCP + UDP)** proxies on `127.0.0.1`.
- Serves a dynamic **PAC** script (`http://127.0.0.1:<port>/proxy.pac`) with strict boundary matching:
  - Exact rule `example.com` matches only `example.com` (never `sub.example.com` or `notexample.com`).
  - Wildcard rule `*.example.com` matches subdomains (`api.example.com`, `a.b.example.com`).
  - All other domains return `DIRECT`.
- Configures macOS Auto-Proxy via `networksetup` on active interfaces and restores the previous state on disconnect.
- Ideal for Safari, Chrome, Brave, Electron apps, and `URLSession` apps immediately without root prompts.

### 2. Kernel Tunnel (`utun`) Mode — System-Wide (All Apps: TCP & UDP)
- Prompts for macOS administrator authorization only when connecting.
- Opens a real `utun` interface via **Outline `go-tun2socks`** (`lwIP` userspace TCP/IP stack).
- Installs per-domain macOS resolver files in `/etc/resolver/<domain>` tagged with `# Managed by Tadar` (never overwrites or deletes unmanaged user files).
- Assigns and routes **only** the synthetic **Fake-IP** ranges into `utun`:
  - IPv4: `198.18.0.0/15` (RFC 2544 benchmarking range)
  - IPv6: `fd00:198:18::/64` (ULA range)
- **Solves shared CDN IPs, DNS rotation, and DNS leaks:**
  - When any app queries a matching domain, our local DNS server returns a synthetic Fake-IP and maps `fakeIP → realDomain`.
  - When packets hit `utun`, `outline-bridge` looks up the original domain name and dials it **through the encrypted Outline Shadowsocks server** (remote DNS resolution on the server side).
  - Unrelated domains sharing the exact same CDN IP (e.g., Cloudflare) never match `/etc/resolver/` and go directly over your normal internet connection with zero collision.
  - Non-matching subdomains under an exact-only rule's base domain are forwarded directly to your real system upstream DNS resolver so they bypass the VPN.
- Clean teardown removes all managed `/etc/resolver/` files, deletes Fake-IP routes, and flushes `mDNSResponder`.

---

## Features

- **Electric Blue + Deep Navy-Slate UI:** Navy-slate header (`#1B2433`), Electric Blue accent (`#2B7FFF`), concentric 3-circle animated connection indicator, slide-out drawer, stacked server cards, uppercase `CONNECT`/`DISCONNECT` actions, zero-state onboarding, and System/Light/Dark appearance modes.
- **Native macOS Integration:** Resizable window, menu bar status item (`NSStatusItem`), keyboard shortcuts (`⌘N` add server, `⌘1`/`⌘2`/`⌘3` navigation), and `ss://` / `ssconf://` URL scheme handling.
- **Full Outline Access Key Support:** SIP002 `ss://`, legacy base64 `ss://`, `ss://...?prefix=...` obfuscation, dynamic `ssconf://` HTTPS keys, JSON/YAML configs, and Outline SDK `configurl` chains.
- **Security First:** Raw access keys are stored **exclusively in the macOS Keychain** (`org.outline.craft.access-keys`). Logs and UI info dialogs redact credentials via `configurl.SanitizeConfig`.
- **Real Connectivity Verification:** Every connection runs `connectivity.TestConnectivityWithResolver` over the real encrypted Shadowsocks tunnel via remote DNS before reporting `Connected`.
- **Domain Management:** Add, edit, toggle, remove, and validate exact (`example.com`) and wildcard (`*.example.com`) rules, with live hot-reload while connected, an inline route matcher, and remote DNS IPv4/IPv6 lookup diagnostics.

---

## Requirements

- macOS 14.0+ (tested on macOS 27.3.1, Apple Silicon `arm64`)
- Swift 6+ / Command Line Tools (`swift --version`)
- Go 1.24+ (`go version`) with CGo enabled (required for `go-tun2socks` lwIP stack)

*(Xcode is only required if building the `NetworkExtension/` System Extension target with Apple Developer entitlements.)*

---

## Build & Install Locally

```bash
# Run Go unit tests
cd bridge && CGO_ENABLED=1 go test -v ./... && cd ..

# Build outline-bridge, native SwiftUI app, icon, and ad-hoc-signed .app bundle
./scripts/build-app.sh

# Launch the built app directly
open "dist/Tadar.app"

# Optional: install into /Applications
cp -R "dist/Tadar.app" /Applications/
```

---

## Manual Cleanup (If Ever Needed)

If the privileged `utun` helper is forcibly killed (`kill -9`), remove any leftover managed `/etc/resolver` entries:

```bash
sudo "dist/Tadar.app/Contents/Helpers/outline-bridge" --cleanup
sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder
```

---

## Distribution & Network Extension

See [DISTRIBUTION.md](DISTRIBUTION.md) for Developer ID signing, Hardened Runtime, notarization, entitlements, provisioning profiles, and System Extension activation instructions.

---

## License & Attribution

Inspired by and interoperable with the open-source **Outline VPN** project (`OutlineFoundation/outline-apps`, `golang.getoutline.org/sdk`, `github.com/OutlineFoundation/go-tun2socks`), licensed under the Apache License 2.0.
