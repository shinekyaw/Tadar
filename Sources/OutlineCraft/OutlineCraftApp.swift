import SwiftUI
import AppKit

@main
struct OutlineCraftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup("Tadar") {
            RootContentView()
                .environmentObject(store)
                .preferredColorScheme(store.preferredColorScheme)
                .frame(minWidth: 390, idealWidth: 420, minHeight: 580, idealHeight: 740)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .onAppear {
                    appDelegate.store = store
                    appDelegate.setupMenuBarIfNeeded()
                }
        }
        .defaultSize(width: 420, height: 740)
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Access Key...") {
                    store.prefilledAccessKey = ""
                    store.showAddServerSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("Navigation") {
                Button("Servers") { store.navigate(to: .servers) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Domains") { store.navigate(to: .domains) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Settings") { store.navigate(to: .settings) }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Diagnostics") { store.navigate(to: .diagnostics) }
                    .keyboardShortcut("4", modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor var store: AppStore?
    @MainActor private let menuBar = MenuBarController()
    @MainActor private var menuBarReady = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    func setupMenuBarIfNeeded() {
        guard !menuBarReady, let store else { return }
        menuBarReady = true
        menuBar.attach(to: store)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false // Keep running in menu bar like official Outline macOS client.
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard let store else { return }
        let semaphore = DispatchSemaphore(value: 0)
        Task { @MainActor in
            await store.shutdown()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2.0)
    }
}

struct RootContentView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch store.route {
                case .servers:     ServersView()
                case .domains:     DomainsView()
                case .settings:    SettingsView()
                case .diagnostics: DiagnosticsView()
                case .about:       AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if store.route == .servers || store.route == .domains || store.route == .settings {
                BottomBarView(current: store.route) { target in
                    store.navigate(to: target)
                }
            }
        }
        .background(OutlineTheme.background(colorScheme))
        .sheet(isPresented: $store.showAddServerSheet) {
            AddAccessKeySheet()
                .environmentObject(store)
        }
        .sheet(item: $store.serverToRename) { server in
            RenameServerSheet(server: server)
                .environmentObject(store)
        }
        .sheet(item: $store.serverToInspect) { server in
            ServerInfoSheet(server: server)
                .environmentObject(store)
        }
        .sheet(item: $store.domainToEdit) { rule in
            EditDomainSheet(rule: rule)
                .environmentObject(store)
        }
        .alert(
            store.errorAlert?.title ?? "Error",
            isPresented: Binding(
                get: { store.errorAlert != nil },
                set: { if !$0 { store.errorAlert = nil } }
            ),
            presenting: store.errorAlert
        ) { alert in
            if let serverID = alert.serverID,
               let server = store.servers.first(where: { $0.id == serverID }) {
                Button("Retry") {
                    Task { await store.connect(to: server) }
                }
            }
            Button("Copy Details") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(alert.title)\n\(alert.message)", forType: .string)
            }
            Button("OK", role: .cancel) {}
        } message: { alert in
            Text(alert.message)
        }
    }
}
