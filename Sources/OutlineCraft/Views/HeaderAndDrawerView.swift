import SwiftUI
import AppKit

/// Dark navy-slate top navigation bar matching `root_header` layout.
struct RootHeaderView: View {
    @EnvironmentObject private var store: AppStore

    private var title: String {
        switch store.route {
        case .servers:     return "Tadar"
        case .domains:     return "Domains"
        case .appearance:  return "Appearance"
        case .diagnostics: return "Diagnostics"
        case .about:       return "About"
        }
    }

    private var showBackButton: Bool {
        store.route != .servers
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                if showBackButton {
                    store.navigate(to: .servers)
                } else {
                    withAnimation(.easeOut(duration: 0.22)) {
                        store.isDrawerOpen.toggle()
                    }
                }
            } label: {
                Image(systemName: showBackButton ? "arrow.left" : "line.3.horizontal")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(showBackButton ? "Back to Servers" : "Menu")

            Spacer()

            Text(title)
                .font(OutlineTheme.brandFont(size: 21, weight: .medium))
                .foregroundStyle(.white)
                .tracking(0.2)

            Spacer()

            if store.route == .servers {
                Button {
                    store.prefilledAccessKey = ""
                    store.showAddServerSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Add VPN access key")
            } else {
                Color.clear.frame(width: 34, height: 34)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: OutlineTheme.headerHeight)
        .background(OutlineTheme.headerBackground)
    }
}

/// Slide-out navigation drawer matching `root_navigation` in official Outline apps.
struct NavigationDrawerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .leading) {
            // Dimmed backdrop
            Color.black.opacity(0.36)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.2)) {
                        store.isDrawerOpen = false
                    }
                }

            // Drawer panel
            VStack(spacing: 0) {
                // Dark navy-slate branding header
                VStack(spacing: 10) {
                    OutlineLogoMark(size: 56)
                    Text("Tadar")
                        .font(OutlineTheme.brandFont(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 132)
                .background(OutlineTheme.headerBackground)

                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        drawerItem(
                            icon: "server.rack",
                            title: "Servers",
                            isSelected: store.route == .servers
                        ) {
                            store.navigate(to: .servers)
                        }

                        drawerItem(
                            icon: "globe",
                            title: "Domains",
                            badge: store.enabledDomainCount > 0 ? "\(store.enabledDomainCount)" : nil,
                            isSelected: store.route == .domains
                        ) {
                            store.navigate(to: .domains)
                        }

                        Divider()
                            .background(OutlineTheme.hairline(colorScheme))
                            .padding(.vertical, 6)
                            .padding(.horizontal, 16)

                        drawerItem(
                            icon: "circle.lefthalf.filled",
                            title: "Appearance",
                            isSelected: store.route == .appearance
                        ) {
                            store.navigate(to: .appearance)
                        }

                        drawerItem(
                            icon: "waveform.path.ecg",
                            title: "Diagnostics",
                            isSelected: store.route == .diagnostics
                        ) {
                            store.navigate(to: .diagnostics)
                        }

                        drawerItem(
                            icon: "info.circle",
                            title: "About",
                            isSelected: store.route == .about
                        ) {
                            store.navigate(to: .about)
                        }

                        Divider()
                            .background(OutlineTheme.hairline(colorScheme))
                            .padding(.vertical, 6)
                            .padding(.horizontal, 16)

                        drawerItem(
                            icon: "power",
                            title: "Quit",
                            isSelected: false
                        ) {
                            Task {
                                await store.shutdown()
                                NSApp.terminate(nil)
                            }
                        }
                    }
                    .padding(.vertical, 10)
                }
            }
            .frame(width: OutlineTheme.drawerWidth)
            .frame(maxHeight: .infinity)
            .background(OutlineTheme.background(colorScheme))
            .shadow(color: .black.opacity(0.24), radius: 10, x: 2, y: 0)
            .transition(.move(edge: .leading))
        }
    }

    private func drawerItem(
        icon: String,
        title: String,
        badge: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isSelected ? OutlineTheme.primary : OutlineTheme.textSecondary(colorScheme))
                    .frame(width: 22)

                Text(title)
                    .font(OutlineTheme.bodyFont(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? OutlineTheme.primary : OutlineTheme.textPrimary(colorScheme))

                Spacer()

                if let badge {
                    Text(badge)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(OutlineTheme.primary))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(isSelected ? OutlineTheme.primary.opacity(0.10) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
