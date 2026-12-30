# Distribution, Signing & Network Extension Guide

Tadar is intended for **private/internal macOS distribution** without Mac App Store publication.

---

## 1. Local Development Build (No Apple Developer Account Required)

`./scripts/build-app.sh` produces an ad-hoc-signed bundle at `dist/Tadar.app`:

- Embeds `Contents/Helpers/outline-bridge` (compiled natively with CGo against `golang.getoutline.org/sdk` and `github.com/OutlineFoundation/go-tun2socks`).
- Registers `ss://` and `ssconf://` URL schemes.
- Uses ad-hoc code signing (`codesign --force --deep --sign -`), which runs directly on the build machine.
- Supports both **System Proxy (PAC)** mode (zero privileges) and **Kernel Tunnel (`utun`)** mode (prompts via standard macOS admin authorization on connect).

### Building a `.dmg` Installer
```bash
# Build a compressed drag-and-drop .dmg from dist/Tadar.app
./scripts/build-dmg.sh

# Rebuild the app bundle first, then package into .dmg
./scripts/build-dmg.sh --rebuild

# Optional: Developer ID sign + notarize + staple the .dmg
SIGN_IDENTITY="Developer ID Application: Your Organization (TEAMID)" \
NOTARY_PROFILE="AC_PASSWORD" \
  ./scripts/build-dmg.sh
```
The output image is written to `dist/Tadar-<version>-<arch>.dmg` with `Tadar.app` and an `Applications` symlink.

If sharing an ad-hoc build privately across machines, macOS Gatekeeper may quarantine it until the user runs:

```bash
xattr -dr com.apple.quarantine "/Applications/Tadar.app"
```

---

## 2. Optional: Developer ID Signing & Notarization (Outside App Store)

For seamless internal distribution without Gatekeeper warnings:

### Prerequisites
- Active **Apple Developer Program** membership.
- **Developer ID Application** certificate installed in your login Keychain.
- App-specific password or App Store Connect API key for `notarytool`.

### Signing & Notarizing Commands
```bash
IDENTITY="Developer ID Application: Your Organization (TEAMID)"

# 1. Sign the embedded Go helper with Hardened Runtime
codesign --force --options runtime --timestamp \
  --sign "$IDENTITY" \
  "dist/Tadar.app/Contents/Helpers/outline-bridge"

# 2. Sign the main .app bundle
codesign --force --options runtime --timestamp --deep \
  --sign "$IDENTITY" \
  "dist/Tadar.app"

# 3. Zip, submit for notarization, and staple the ticket
ditto -c -k --keepParent "dist/Tadar.app" "dist/Tadar.zip"
xcrun notarytool submit "dist/Tadar.zip" \
  --keychain-profile "AC_PASSWORD" --wait
xcrun stapler staple "dist/Tadar.app"
```

---

## 3. Enabling the Official macOS `NEPacketTunnelProvider` System Extension

Reference files are included under `NetworkExtension/`:
- `PacketTunnelProvider.swift` — Split-tunnel `NEPacketTunnelProvider` routing only Fake-IP subnets (`198.18.0.0/15` & `fd00:198:18::/64`) and configuring `NEDNSSettings.matchDomains`.
- `Info.plist` — System Extension bundle metadata (`CFBundlePackageType = SYSX`).
- `OutlineCraft.entitlements` — Host app entitlements.
- `VpnExtension.entitlements` — Extension target entitlements.

### Required Entitlements
| Target | Entitlement | Value |
| --- | --- | --- |
| Host App (`org.tadar.macos`) | `com.apple.developer.networking.networkextension` | `["packet-tunnel-provider-systemextension"]` |
| Host App | `com.apple.developer.system-extension.install` | `true` |
| Host App | `com.apple.security.network.client` | `true` |
| System Extension (`org.tadar.macos.VpnExtension`) | `com.apple.developer.networking.networkextension` | `["packet-tunnel-provider-systemextension"]` |
| System Extension | `com.apple.security.app-sandbox` | `true` |
| System Extension | `com.apple.security.network.client` / `server` | `true` |

### Provisioning Profiles & Build Steps
1. Install full **Xcode** from the Mac App Store / Apple Developer portal.
2. In Apple Developer → **Identifiers**, enable **Network Extensions** and **System Extension** capabilities on both App IDs.
3. Generate **Developer ID Application** provisioning profiles for both targets (must match `TEAMID` and explicitly list the entitlements above).
4. Export the shared Go packet-tunnel core (`bridge/mobile`) as an Apple `.xcframework`:
   ```bash
   ./scripts/build-xcframework.sh macos
   ```
   *(The same package exports an Android `.aar` via `./scripts/build-xcframework.sh android`.)*
5. Link `dist/frameworks/OutlineCraftBridge.xcframework` inside the `VpnExtension` target (`NetworkExtension/PacketTunnelProvider.swift` automatically activates its `MobileTunnelSession` bridge via `#if canImport(OutlineCraftBridge)`).
6. Embed the compiled `org.tadar.macos.VpnExtension.systemextension` inside `Tadar.app/Contents/Library/SystemExtensions/`.
7. Sign with Developer ID + Hardened Runtime, notarize, and package with `./scripts/build-dmg.sh`.
8. Users approve the System Extension once under **System Settings → General → Login Items & Extensions → Network Extensions** (or pre-approve silently via MDM `com.apple.system-extension-policy`).

### Automatic Backend Selection
`AppStore` automatically selects `NetworkExtensionBackend` (`Sources/OutlineCraft/Services/NetworkExtensionBackend.swift`) whenever `Contents/Library/SystemExtensions/org.tadar.macos.VpnExtension.systemextension` is embedded in the app bundle, registering **Tadar** in **System Settings → VPN** with zero UI changes. Otherwise it uses `OutlineBridgeClient` (PAC / privileged `utun`).
