import SwiftUI

/// Rounded surface card with a hairline border matching Android's `TadarCard`.
struct TadarCard<Content: View>: View {
    var borderColor: Color? = nil
    var onClick: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OutlineTheme.cardRadius, style: .continuous)
        let cardBody = VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OutlineTheme.cardBackground(colorScheme), in: shape)
        .overlay(
            shape.stroke(borderColor ?? OutlineTheme.hairline(colorScheme), lineWidth: 1)
        )
        .clipShape(shape)

        if let onClick {
            Button(action: onClick) {
                cardBody
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
        } else {
            cardBody
        }
    }
}

/// 48x28 capsule switch matching Android's `TadarSwitch`.
struct TadarSwitch: View {
    let checked: Bool
    var label: String = ""
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            ZStack(alignment: checked ? .trailing : .leading) {
                Capsule()
                    .fill(checked ? OutlineTheme.primary : OutlineTheme.switchOffTrack)

                Circle()
                    .fill(Color.white)
                    .frame(width: 20, height: 20)
                    .padding(4)
            }
            .frame(width: 48, height: 28)
            .frame(width: 56, height: 38)
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.16), value: checked)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(checked ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// Filled primary button matching Android's `PrimaryButton`.
struct TadarPrimaryButton: View {
    let title: String
    var enabled: Bool = true
    var isLoading: Bool = false
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OutlineTheme.controlRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Text(title)
                    .font(.system(size: 15, weight: .medium))
            }
            .foregroundStyle(enabled ? Color.white : OutlineTheme.textSecondary(colorScheme))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .background(enabled ? OutlineTheme.primary : OutlineTheme.disabled(colorScheme), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || isLoading)
    }
}

/// Outlined secondary button matching Android's `SecondaryButton`.
struct TadarSecondaryButton: View {
    let title: String
    var enabled: Bool = true
    var contentColor: Color? = nil
    var borderColor: Color? = nil
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OutlineTheme.controlRadius, style: .continuous)
        let fg = contentColor ?? OutlineTheme.textPrimary(colorScheme)
        let stroke = borderColor ?? OutlineTheme.inputBorder(colorScheme)
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(enabled ? fg : fg.opacity(0.6))
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .overlay(shape.stroke(stroke, lineWidth: 1.5))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Label above a bordered input field matching Android's `TadarField`.
struct TadarField<Trailing: View>: View {
    let label: String
    @Binding var text: String
    var placeholder: String = ""
    var support: String? = nil
    var isError: Bool = false
    var isMonospaced: Bool = false
    var onSubmit: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OutlineTheme.controlRadius, style: .continuous)
        let hasTrailing = Trailing.self != EmptyView.self

        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            HStack(spacing: 8) {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(isMonospaced ? .system(size: 14, design: .monospaced) : .system(size: 14.5))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    .onSubmit { onSubmit?() }

                trailing()
            }
            .padding(.leading, 14)
            .padding(.trailing, hasTrailing ? 6 : 14)
            .frame(height: 48)
            .background(OutlineTheme.cardBackground(colorScheme), in: shape)
            .overlay(
                shape.stroke(
                    isError ? OutlineTheme.error(colorScheme) : OutlineTheme.inputBorder(colorScheme),
                    lineWidth: 1
                )
            )

            if let support, !support.isEmpty {
                Text(support)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isError ? OutlineTheme.error(colorScheme) : OutlineTheme.textSecondary(colorScheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension TadarField where Trailing == EmptyView {
    init(
        label: String,
        text: Binding<String>,
        placeholder: String = "",
        support: String? = nil,
        isError: Bool = false,
        isMonospaced: Bool = false,
        onSubmit: (() -> Void)? = nil
    ) {
        self.label = label
        self._text = text
        self.placeholder = placeholder
        self.support = support
        self.isError = isError
        self.isMonospaced = isMonospaced
        self.onSubmit = onSubmit
        self.trailing = { EmptyView() }
    }
}

/// Header for sub-views opened from Settings (Diagnostics, About).
struct BackHeader: View {
    let title: String
    let onBack: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Back to Settings")

            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

/// Modal sheet wrapper matching Android's `TadarSheet` header style.
struct TadarSheetContainer<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var width: CGFloat = 410
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
        .padding(22)
        .frame(width: width)
        .background(OutlineTheme.cardBackground(colorScheme))
    }
}
