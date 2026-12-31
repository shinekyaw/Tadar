import SwiftUI

/// Bottom 3-tab navigation bar matching Android's `TadarBottomBar` (Servers / Domains / Settings).
struct BottomBarView: View {
    let current: AppRoute
    let onSelect: (AppRoute) -> Void
    @Environment(\.colorScheme) private var colorScheme

    private let items: [(route: AppRoute, title: String, icon: String)] = [
        (.servers, "Servers", "server.rack"),
        (.domains, "Domains", "globe"),
        (.settings, "Settings", "slider.horizontal.3")
    ]

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(OutlineTheme.hairline(colorScheme))
                .frame(height: 1)

            HStack(spacing: 0) {
                ForEach(items, id: \.route) { item in
                    let selected = isSelected(item.route)
                    let tint = selected ? OutlineTheme.accent(colorScheme) : OutlineTheme.textSecondary(colorScheme)

                    Button {
                        onSelect(item.route)
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                Capsule()
                                    .fill(selected ? OutlineTheme.accentSoft(colorScheme) : Color.clear)
                                    .frame(width: 58, height: 30)

                                Image(systemName: item.icon)
                                    .font(.system(size: 16, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(tint)
                            }

                            Text(item.title)
                                .font(.system(size: 12, weight: selected ? .bold : .medium))
                                .foregroundStyle(tint)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .background(OutlineTheme.cardBackground(colorScheme))
        }
    }

    private func isSelected(_ tab: AppRoute) -> Bool {
        if tab == .settings {
            return current == .settings || current == .diagnostics || current == .about
        }
        return current == tab
    }
}
