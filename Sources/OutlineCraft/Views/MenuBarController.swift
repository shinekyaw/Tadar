import AppKit
import Combine
import SwiftUI

/// Native macOS menu bar status item mirroring Outline's `AppKitIntegration.framework`.
@MainActor
final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private weak var store: AppStore?
    private var cancellables = Set<AnyCancellable>()
    private var durationTimer: Timer?
    private weak var statusMenuItem: NSMenuItem?

    func attach(to store: AppStore) {
        self.store = store
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.statusItem = item
        updateIcon(connected: false)
        rebuildMenu()

        store.$connectionState
            .combineLatest(store.$servers, store.$domains)
            .receive(on: RunLoop.main)
            .sink { [weak self] state, _, _ in
                self?.updateIcon(connected: state == .connected)
                self?.updateDurationTimer(active: state == .connected)
                self?.rebuildMenu()
            }
            .store(in: &cancellables)
    }

    private func updateDurationTimer(active: Bool) {
        if active {
            guard durationTimer == nil else { return }
            durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshDurationLabel()
                }
            }
        } else {
            durationTimer?.invalidate()
            durationTimer = nil
        }
    }

    private func refreshDurationLabel() {
        guard let store, let active = store.activeServer, store.connectionState == .connected else { return }
        let suffix: String
        if let connectedAt = store.connectedAtDate {
            let elapsed = Int(Date().timeIntervalSince(connectedAt))
            suffix = " • \(DurationFormatter.format(seconds: elapsed))"
        } else {
            suffix = ""
        }
        statusMenuItem?.title = "Connected to \(active.name)\(suffix)"
        statusItem?.button?.toolTip = "Tadar: Connected (\(active.name)\(suffix))"
    }

    private func updateIcon(connected: Bool) {
        guard let button = statusItem?.button else { return }
        let blue = NSColor(red: 43/255, green: 127/255, blue: 255/255, alpha: 1.0)
        let img = Self.bridgeImage(color: connected ? blue : .black)
        img.isTemplate = !connected
        button.image = img
        button.toolTip = connected ? "Tadar: Connected" : "Tadar: Disconnected"
    }

    /// Tadar suspension-bridge mark, drawn on a 24-unit grid (design/logo-kit).
    private static func bridgeImage(color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let scale = NSAffineTransform()
            scale.scale(by: 18.0 / 24.0)
            scale.concat()
            color.set()
            NSRect(x: 6, y: 3, width: 2.5, height: 18).fill()
            NSRect(x: 15.5, y: 3, width: 2.5, height: 18).fill()
            NSRect(x: 2, y: 15, width: 20, height: 2.5).fill()
            let cable = NSBezierPath()
            cable.lineWidth = 2
            cable.lineJoinStyle = .round
            cable.move(to: NSPoint(x: 3, y: 16.2))
            cable.curve(to: NSPoint(x: 7.25, y: 7.5), controlPoint: NSPoint(x: 5.8, y: 13.5))
            cable.curve(to: NSPoint(x: 16.75, y: 7.5), controlPoint: NSPoint(x: 12, y: 16.5))
            cable.curve(to: NSPoint(x: 21, y: 16.2), controlPoint: NSPoint(x: 18.2, y: 13.5))
            cable.stroke()
            return true
        }
        image.accessibilityDescription = "Tadar"
        return image
    }

    private func rebuildMenu() {
        guard let store else { return }
        let menu = NSMenu()

        let statusTitle: String
        if let active = store.activeServer, store.connectionState == .connected {
            if let connectedAt = store.connectedAtDate {
                let elapsed = Int(Date().timeIntervalSince(connectedAt))
                statusTitle = "Connected to \(active.name) • \(DurationFormatter.format(seconds: elapsed))"
            } else {
                statusTitle = "Connected to \(active.name)"
            }
        } else {
            statusTitle = "Tadar: \(store.connectionState.displayLabel)"
        }
        let statusEntry = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusEntry.isEnabled = false
        self.statusMenuItem = statusEntry
        menu.addItem(statusEntry)

        let domainCount = store.enabledDomainCount
        let domainEntry = NSMenuItem(title: "Split Tunnel: \(domainCount) domain\(domainCount == 1 ? "" : "s")", action: #selector(openDomains), keyEquivalent: "")
        domainEntry.target = self
        menu.addItem(domainEntry)

        menu.addItem(.separator())

        if let targetServer = store.activeServer ?? store.servers.first(where: { $0.id == store.lastServerID }) ?? store.servers.first {
            let toggleTitle = (store.activeServerID == targetServer.id && store.connectionState == .connected)
                ? "Disconnect \(targetServer.name)"
                : "Connect to \(targetServer.name)"
            let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(togglePrimaryServer), keyEquivalent: "")
            toggleItem.target = self
            menu.addItem(toggleItem)
            menu.addItem(.separator())
        }

        let showItem = NSMenuItem(title: "Show Outline", action: #selector(showMainWindow), keyEquivalent: "o")
        showItem.target = self
        menu.addItem(showItem)

        let quitItem = NSMenuItem(title: "Quit Tadar", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    @objc private func togglePrimaryServer() {
        guard let store else { return }
        guard let target = store.activeServer ?? store.servers.first(where: { $0.id == store.lastServerID }) ?? store.servers.first else {
            showMainWindow()
            return
        }
        Task { await store.toggleConnection(for: target) }
    }

    @objc private func openDomains() {
        store?.navigate(to: .domains)
        showMainWindow()
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first {
            window.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func quitApp() {
        guard let store else {
            NSApp.terminate(nil)
            return
        }
        Task {
            await store.shutdown()
            NSApp.terminate(nil)
        }
    }
}
