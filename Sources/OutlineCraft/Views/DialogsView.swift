import SwiftUI
import AppKit

@MainActor
private final class AddKeySheetState: ObservableObject {
    @Published var keyInput = ""
    @Published var nameInput = ""
    @Published var isSubmitting = false
    @Published var errorText: String?
}

@MainActor
private final class RenameSheetState: ObservableObject {
    @Published var name = ""
}

@MainActor
private final class EditDomainSheetState: ObservableObject {
    @Published var pattern = ""
    @Published var note = ""
    @Published var errorText: String?
}

/// Add VPN access key sheet matching Android's `AddServerSheet`.
struct AddAccessKeySheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var ui = AddKeySheetState()

    var body: some View {
        TadarSheetContainer(
            title: "Add access key",
            subtitle: "Paste an ss://, ssconf://, or Outline SDK access key. Credentials are stored encrypted in the macOS Keychain.",
            width: 440
        ) {
            TadarField(
                label: "Access key",
                text: $ui.keyInput,
                placeholder: "ss:// or ssconf://",
                support: ui.errorText,
                isError: ui.errorText != nil,
                isMonospaced: true,
                onSubmit: submit
            ) {
                Button {
                    if let str = NSPasteboard.general.string(forType: .string) {
                        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            ui.keyInput = trimmed
                            ui.errorText = nil
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 13))
                        Text("Paste")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundStyle(OutlineTheme.accent(colorScheme))
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    .background(OutlineTheme.accentSoft(colorScheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .onChange(of: ui.keyInput) { _, _ in ui.errorText = nil }

            TadarField(
                label: "Display name (optional)",
                text: $ui.nameInput,
                placeholder: "My server",
                onSubmit: submit
            )

            HStack(spacing: 12) {
                TadarSecondaryButton(title: "Cancel", enabled: !ui.isSubmitting) {
                    dismiss()
                }
                TadarPrimaryButton(
                    title: ui.isSubmitting ? "Adding" : "Add server",
                    enabled: !ui.keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    isLoading: ui.isSubmitting,
                    action: submit
                )
            }
        }
        .onAppear {
            if !store.prefilledAccessKey.isEmpty {
                ui.keyInput = store.prefilledAccessKey
                store.prefilledAccessKey = ""
            }
        }
    }

    private func submit() {
        let trimmed = ui.keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !ui.isSubmitting else { return }
        ui.isSubmitting = true
        ui.errorText = nil
        Task {
            do {
                _ = try await store.addServer(rawKey: trimmed, customName: ui.nameInput)
                ui.isSubmitting = false
                dismiss()
            } catch {
                ui.isSubmitting = false
                ui.errorText = "Invalid access key: \(error.localizedDescription)"
            }
        }
    }
}

/// Rename server dialog matching Android's `RenameServerDialog`.
struct RenameServerSheet: View {
    let server: ServerConfig
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ui = RenameSheetState()

    var body: some View {
        TadarSheetContainer(title: "Rename server", width: 370) {
            TadarField(
                label: "Server name",
                text: $ui.name,
                placeholder: "My server",
                onSubmit: save
            )

            HStack(spacing: 12) {
                TadarSecondaryButton(title: "Cancel") { dismiss() }
                TadarPrimaryButton(
                    title: "Save",
                    enabled: !ui.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    action: save
                )
            }
        }
        .onAppear { ui.name = server.name }
    }

    private func save() {
        guard !ui.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store.renameServer(server, to: ui.name)
        dismiss()
    }
}

/// Server info dialog showing sanitized metadata (never exposes secrets).
struct ServerInfoSheet: View {
    let server: ServerConfig
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TadarSheetContainer(title: server.name, width: 420) {
            VStack(spacing: 0) {
                infoRow("Address", server.addressDisplay, mono: true)
                infoRow("Method", server.method, mono: true)
                infoRow("Prefix obfuscation", server.hasPrefix ? "Enabled" : "None")
                infoRow("Key type", server.isDynamic ? "Dynamic (ssconf://)" : "Static (ss://)")
                infoRow("Credentials storage", "macOS Keychain (encrypted)")

                if store.activeServerID == server.id && store.connectionState == .connected {
                    infoRow("Engine mode", store.status.mode.title)
                    if let sp = store.status.socksPort { infoRow("Local SOCKS5", "127.0.0.1:\(sp)", mono: true) }
                    if let hp = store.status.httpPort { infoRow("Local HTTP", "127.0.0.1:\(hp)", mono: true) }
                    if let url = store.status.pacUrl { infoRow("PAC URL", url, mono: true) }
                    if let dp = store.status.dnsPort { infoRow("Split DNS", "127.0.0.1:\(dp)", mono: true) }
                    if let utun = store.status.utunInterface, !utun.isEmpty { infoRow("Interface", utun, mono: true) }
                    infoRow("Fake-IP mappings", "\(store.status.fakeIpMappings)", mono: true)
                }
            }

            if !server.redactedKey.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Redacted key")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    Text(server.redactedKey)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(OutlineTheme.background(colorScheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            HStack(spacing: 12) {
                TadarSecondaryButton(title: "Copy redacted") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(server.redactedKey, forType: .string)
                }
                TadarPrimaryButton(title: "Close") { dismiss() }
            }
        }
    }

    private func infoRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                Spacer(minLength: 8)
                Text(value)
                    .font(mono ? .system(size: 12.5, design: .monospaced) : .system(size: 13, weight: .medium))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 9)
            Rectangle()
                .fill(OutlineTheme.hairline(colorScheme))
                .frame(height: 1)
        }
    }
}

/// Edit domain dialog matching Android's `DomainForm` inside a `TadarSheet`.
struct EditDomainSheet: View {
    let rule: DomainRule
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ui = EditDomainSheetState()

    var body: some View {
        TadarSheetContainer(title: "Edit domain", width: 400) {
            TadarField(
                label: "Domain",
                text: $ui.pattern,
                placeholder: "example.com",
                support: ui.errorText ?? "Use *.example.com to include all subdomains.",
                isError: ui.errorText != nil,
                isMonospaced: true,
                onSubmit: save
            )
            .onChange(of: ui.pattern) { _, _ in ui.errorText = nil }

            TadarField(
                label: "Label (optional)",
                text: $ui.note,
                placeholder: "Example",
                onSubmit: save
            )

            HStack(spacing: 12) {
                TadarSecondaryButton(title: "Cancel") { dismiss() }
                TadarPrimaryButton(
                    title: "Save",
                    enabled: !ui.pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    action: save
                )
            }
        }
        .onAppear {
            ui.pattern = rule.pattern
            ui.note = rule.note ?? ""
        }
    }

    private func save() {
        Task {
            if let err = await store.updateDomain(rule, newPattern: ui.pattern, note: ui.note) {
                ui.errorText = err
            } else {
                dismiss()
            }
        }
    }
}
