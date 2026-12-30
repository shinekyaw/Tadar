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
                .frame(minWidth: 380, idealWidth: 440, minHeight: 560, idealHeight: 660)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .onAppear {
                    appDelegate.store = store
                    appDelegate.setupMenuBarIfNeeded()
                }
        }
        .defaultSize(width: 440, height: 660)
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add VPN Access Key...") {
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
                Button("Diagnostics") { store.navigate(to: .diagnostics) }
                    .keyboardShortcut("3", modifiers: .command)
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

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                RootHeaderView()

                Group {
                    switch store.route {
                    case .servers:     ServersView()
                    case .domains:     DomainsView()
                    case .appearance:  AppearanceView()
                    case .diagnostics: DiagnosticsView()
                    case .about:       AboutView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if store.isDrawerOpen {
                NavigationDrawerView()
            }
        }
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
