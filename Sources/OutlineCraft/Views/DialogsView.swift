import SwiftUI
import AppKit

@MainActor
private final class AddKeySheetState: ObservableObject {
    @Published var keyInput: String = ""
    @Published var isSubmitting = false
    @Published var errorText: String?
    @Published var showErrorAlert = false
}

@MainActor
private final class RenameSheetState: ObservableObject {
    @Published var name: String = ""
}

@MainActor
private final class EditDomainSheetState: ObservableObject {
    @Published var pattern: String = ""
    @Published var note: String = ""
    @Published var errorText: String?
    @Published var showErrorAlert = false
}

/// Add VPN access key dialog matching Outline's `add_access_key_dialog`.
struct AddAccessKeySheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var ui = AddKeySheetState()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add VPN access key")
                .font(OutlineTheme.brandFont(size: 19, weight: .semibold))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            VStack(alignment: .leading, spacing: 6) {
                Text("Paste access key here")
                    .font(OutlineTheme.bodyFont(size: 12.5, weight: .medium))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))

                TextEditor(text: $ui.keyInput)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 92)
                    .padding(6)
                    .scrollContentBackground(.hidden)
                    .background(OutlineTheme.inputBackground(colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(ui.errorText != nil ? OutlineTheme.error(colorScheme) : OutlineTheme.inputBorder(colorScheme), lineWidth: 1)
                    )
                    .onChange(of: ui.keyInput) { _, _ in
                        ui.errorText = nil
                    }

                if let errorText = ui.errorText {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                        Text(errorText)
                    }
                    .font(OutlineTheme.bodyFont(size: 12))
                    .foregroundStyle(OutlineTheme.error(colorScheme))
                }
            }

            Text("Supports Outline ss:// keys (including prefix obfuscation), dynamic ssconf:// links, and Shadowsocks JSON/YAML configs. Keys are stored securely in the macOS Keychain.")
                .font(OutlineTheme.bodyFont(size: 11.5))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Paste from Clipboard") {
                    if let str = NSPasteboard.general.string(forType: .string) {
                        ui.keyInput = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                .buttonStyle(.link)
                .tint(OutlineTheme.primary)

                Spacer()

                Button("CANCEL") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Button {
                    submit()
                } label: {
                    if ui.isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                    } else {
                        Text("ADD SERVER")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 6).fill(OutlineTheme.primary))
                .buttonStyle(.plain)
                .disabled(ui.isSubmitting || ui.keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 440)
        .background(OutlineTheme.cardBackground(colorScheme))
        .onAppear {
            if !store.prefilledAccessKey.isEmpty {
                ui.keyInput = store.prefilledAccessKey
                store.prefilledAccessKey = ""
            }
        }
        .alert("Invalid Access Key", isPresented: $ui.showErrorAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ui.errorText ?? "Could not add this access key.")
        }
    }

    private func submit() {
        ui.isSubmitting = true
        ui.errorText = nil
        Task {
            do {
                _ = try await store.addServer(rawKey: ui.keyInput)
                ui.isSubmitting = false
                dismiss()
            } catch {
                ui.isSubmitting = false
                ui.errorText = "Invalid access key: \(error.localizedDescription)"
                ui.showErrorAlert = true
            }
        }
    }
}

/// Rename server dialog matching Outline's `server_rename_dialog`.
struct RenameServerSheet: View {
    let server: ServerConfig
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var ui = RenameSheetState()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Rename server")
                .font(OutlineTheme.brandFont(size: 18, weight: .semibold))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            TextField("Server name", text: $ui.name)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("CANCEL") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)

                Button("SAVE") {
                    store.renameServer(server, to: ui.name)
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 6).fill(OutlineTheme.primary))
                .disabled(ui.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 360)
        .background(OutlineTheme.cardBackground(colorScheme))
        .onAppear { ui.name = server.name }
    }
}

/// Server info dialog showing sanitized metadata (never exposes secrets).
struct ServerInfoSheet: View {
    let server: ServerConfig
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Server information")
                .font(OutlineTheme.brandFont(size: 18, weight: .semibold))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            VStack(alignment: .leading, spacing: 10) {
                infoRow("Name", server.name)
                infoRow("Address", server.addressDisplay)
                infoRow("Cipher", server.method)
                infoRow("Prefix Obfuscation", server.hasPrefix ? "Enabled" : "Disabled")
                infoRow("Access Key Type", server.isDynamic ? "Dynamic (ssconf://)" : "Static (ss://)")
                infoRow("Credentials Storage", "macOS Keychain (encrypted)")
                infoRow("Redacted Config", server.redactedKey, mono: true)

                if store.activeServerID == server.id && store.connectionState == .connected {
                    Divider()
                    infoRow("Engine Mode", store.status.mode.title)
                    if let sp = store.status.socksPort { infoRow("Local SOCKS5", "127.0.0.1:\(sp)", mono: true) }
                    if let hp = store.status.httpPort { infoRow("Local HTTP", "127.0.0.1:\(hp)", mono: true) }
                    if let url = store.status.pacUrl { infoRow("PAC URL", url, mono: true) }
                    if let dp = store.status.dnsPort { infoRow("Split DNS", "127.0.0.1:\(dp)", mono: true) }
                    if let utun = store.status.utunInterface, !utun.isEmpty { infoRow("Interface", utun, mono: true) }
                    infoRow("Fake-IP Mappings", "\(store.status.fakeIpMappings)")
                }
            }

            HStack {
                Button("Copy Redacted Config") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(server.redactedKey, forType: .string)
                }
                .buttonStyle(.link)
                .tint(OutlineTheme.primary)

                Spacer()

                Button("CLOSE") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(OutlineTheme.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            .padding(.top, 6)
        }
        .padding(22)
        .frame(width: 430)
        .background(OutlineTheme.cardBackground(colorScheme))
    }

    private func infoRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
            Text(value)
                .font(mono ? .system(size: 11.5, design: .monospaced) : OutlineTheme.bodyFont(size: 13))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                .textSelection(.enabled)
        }
    }
}

/// Edit domain dialog.
struct EditDomainSheet: View {
    let rule: DomainRule
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var ui = EditDomainSheetState()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit domain rule")
                .font(OutlineTheme.brandFont(size: 18, weight: .semibold))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            VStack(alignment: .leading, spacing: 6) {
                Text("Domain or wildcard (e.g. example.com or *.example.com)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                TextField("example.com", text: $ui.pattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .onChange(of: ui.pattern) { _, _ in ui.errorText = nil }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Note (optional)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                TextField("e.g. Internal portal", text: $ui.note)
                    .textFieldStyle(.roundedBorder)
            }

            if let errorText = ui.errorText {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundStyle(OutlineTheme.error(colorScheme))
            }

            HStack {
                Spacer()
                Button("CANCEL") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)

                Button("SAVE") {
                    Task {
                        if let err = await store.updateDomain(rule, newPattern: ui.pattern, note: ui.note) {
                            ui.errorText = err
                            ui.showErrorAlert = true
                        } else {
                            dismiss()
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 6).fill(OutlineTheme.primary))
            }
        }
        .padding(22)
        .frame(width: 390)
        .background(OutlineTheme.cardBackground(colorScheme))
        .onAppear {
            ui.pattern = rule.pattern
            ui.note = rule.note ?? ""
        }
        .alert("Invalid Domain Rule", isPresented: $ui.showErrorAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ui.errorText ?? "Could not save this domain rule.")
        }
    }
}
