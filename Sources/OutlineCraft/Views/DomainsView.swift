import SwiftUI

@MainActor
private final class DomainsViewState: ObservableObject {
    @Published var domainInput: String = ""
    @Published var noteInput: String = ""
    @Published var inputError: String?

    @Published var selectedCategory: String = "all"
    @Published var searchQuery: String = ""

    @Published var testInput: String = ""
    @Published var testResult: DomainTestResult?
    @Published var dnsResult: RemoteDNSResult?
    @Published var dnsError: String?
    @Published var isResolving = false
}

/// Custom Domain Management & Split-Tunneling view styled in Outline's minimal card aesthetic.
struct DomainsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var ui = DomainsViewState()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                addDomainCard
                presetPacksCard
                modeSelectorCard
                domainListCard
                routeTesterCard
            }
            .padding(OutlineTheme.gutter)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(OutlineTheme.background(colorScheme))
    }

    // MARK: - Add Domain Card

    private var addDomainCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add domain for VPN routing")
                .font(OutlineTheme.bodyFont(size: 14, weight: .semibold))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            HStack(spacing: 8) {
                TextField("example.com or *.example.com", text: $ui.domainInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .onSubmit { addDomain() }
                    .onChange(of: ui.domainInput) { _, _ in ui.inputError = nil }

                Button {
                    addDomain()
                } label: {
                    Text("ADD")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 6).fill(OutlineTheme.primary))
                }
                .buttonStyle(.plain)
                .disabled(ui.domainInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            TextField("Optional label (e.g. Work docs, Streaming)", text: $ui.noteInput)
                .textFieldStyle(.roundedBorder)
                .font(OutlineTheme.bodyFont(size: 12))

            if let inputError = ui.inputError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(inputError)
                }
                .font(OutlineTheme.bodyFont(size: 11.5))
                .foregroundStyle(OutlineTheme.error(colorScheme))
            } else {
                Text("Exact rules (example.com) match only that host. Wildcards (*.example.com) route all subdomains through the VPN. Everything else connects directly.")
                    .font(OutlineTheme.bodyFont(size: 11.5))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(cardSurface)
    }

    // MARK: - Preset Domain Packs Card

    private var presetPacksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Preset domain packs")
                    .font(OutlineTheme.bodyFont(size: 14, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                Spacer()
                Button("Reset defaults") {
                    Task { await store.resetToDefaultDomains() }
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5, weight: .medium))
                .tint(OutlineTheme.primary)
            }

            VStack(spacing: 8) {
                ForEach(DomainPresets.all) { pack in
                    presetPackRow(pack)
                }
            }
        }
        .padding(16)
        .background(cardSurface)
    }

    private func presetPackRow(_ pack: DomainPresetPack) -> some View {
        let packPatterns = Set(pack.entries.compactMap { entry -> String? in
            if case .success(let norm) = DomainValidator.validate(entry.pattern) { return norm }
            return nil
        })
        let matchingRules = store.domains.filter { packPatterns.contains($0.pattern) }
        let enabledCount = matchingRules.filter(\.enabled).count
        let totalCount = packPatterns.count
        let allAdded = matchingRules.count >= totalCount

        return HStack(spacing: 10) {
            Image(systemName: pack.icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(enabledCount > 0 ? OutlineTheme.primary : OutlineTheme.textSecondary(colorScheme))
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(pack.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    Text("\(enabledCount)/\(totalCount)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(enabledCount > 0 ? (colorScheme == .dark ? OutlineTheme.primaryMedium : OutlineTheme.primaryDark) : OutlineTheme.textSecondary(colorScheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(
                                enabledCount > 0
                                    ? OutlineTheme.primary.opacity(colorScheme == .dark ? 0.28 : 0.16)
                                    : OutlineTheme.textSecondary(colorScheme).opacity(0.12)
                            )
                        )
                }
                Text(pack.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if allAdded && enabledCount == totalCount {
                Button("Disable") {
                    Task { await store.setPresetPackEnabled(pack, enabled: false) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                )
            } else {
                Button(matchingRules.isEmpty ? "Add" : "Enable all") {
                    Task { await store.applyPresetPack(pack) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(OutlineTheme.primary))
            }

            if !matchingRules.isEmpty {
                Button {
                    Task { await store.removePresetPack(pack) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme).opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("Remove \(pack.title) domains")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(OutlineTheme.inputBackground(colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                )
        )
    }

    // MARK: - Split-Tunnel Engine Mode Selector

    private var modeSelectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Split-tunnel mode")
                    .font(OutlineTheme.bodyFont(size: 14, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                Spacer()
                if store.connectionState == .connected {
                    Text("Reconnect to switch")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                }
            }

            Picker("Mode", selection: Binding(
                get: { store.engineMode },
                set: { store.setEngineMode($0) }
            )) {
                ForEach(EngineMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(store.connectionState == .connected || store.connectionState == .connecting)

            Text(store.engineMode.description)
                .font(OutlineTheme.bodyFont(size: 11.5))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                .fixedSize(horizontal: false, vertical: true)

            if store.engineMode == .pac {
                Toggle(isOn: Binding(
                    get: { store.applySystemProxy },
                    set: { store.setApplySystemProxy($0) }
                )) {
                    Text("Automatically apply macOS System Auto-Proxy (PAC) on connect")
                        .font(OutlineTheme.bodyFont(size: 12))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                }
                .toggleStyle(.checkbox)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(OutlineTheme.primary)
                        .font(.system(size: 12))
                        .padding(.top, 1)
                    Text("Uses Fake-IP (198.18.0.0/15, fd00:198:18::/64) + /etc/resolver to prevent shared-CDN IP collisions, handle DNS rotation, and eliminate DNS leaks.")
                        .font(OutlineTheme.bodyFont(size: 11.5))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                }
            }
        }
        .padding(16)
        .background(cardSurface)
    }

    // MARK: - Domain Rules List

    private var filteredDomains: [DomainRule] {
        let q = ui.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.domains.filter { rule in
            let matchesCat = ui.selectedCategory == "all" || rule.displayCategory == ui.selectedCategory
            let matchesQuery = q.isEmpty
                || rule.pattern.lowercased().contains(q)
                || (rule.note?.lowercased().contains(q) ?? false)
            return matchesCat && matchesQuery
        }
    }

    private var categoryTabs: [(id: String, title: String)] {
        var tabs: [(String, String)] = [("all", "All")]
        for pack in DomainPresets.all {
            let count = store.domains.filter { $0.displayCategory == pack.id }.count
            if count > 0 {
                tabs.append((pack.id, pack.title.components(separatedBy: " ").first ?? pack.title))
            }
        }
        if store.domains.contains(where: { $0.displayCategory == "custom" }) {
            tabs.append(("custom", "Custom"))
        }
        return tabs
    }

    private var domainListCard: some View {
        let visible = filteredDomains
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Configured domains (\(store.domains.count))")
                    .font(OutlineTheme.bodyFont(size: 14, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                Spacer()
                Text("\(store.enabledDomainCount) active")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(OutlineTheme.primary)
                if !store.domains.isEmpty {
                    Button("Clear all") {
                        Task { await store.clearAllDomains() }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .tint(OutlineTheme.error(colorScheme))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if !store.domains.isEmpty {
                VStack(spacing: 8) {
                    TextField("Filter domains...", text: $ui.searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(categoryTabs, id: \.id) { tab in
                                let isSelected = ui.selectedCategory == tab.id
                                Button {
                                    ui.selectedCategory = tab.id
                                } label: {
                                    Text(tab.title)
                                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(isSelected ? .white : OutlineTheme.textSecondary(colorScheme))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill(
                                                isSelected
                                                    ? OutlineTheme.primary
                                                    : OutlineTheme.textSecondary(colorScheme).opacity(0.12)
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }

            Divider().background(OutlineTheme.hairline(colorScheme))

            if store.domains.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "globe")
                        .font(.system(size: 26))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme).opacity(0.5))
                    Text("No domains added yet")
                        .font(OutlineTheme.bodyFont(size: 13, weight: .medium))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    Text("Add a domain above or enable a preset pack.")
                        .font(OutlineTheme.bodyFont(size: 11.5))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme).opacity(0.8))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else if visible.isEmpty {
                Text("No matching domains.")
                    .font(OutlineTheme.bodyFont(size: 12.5))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, rule in
                        domainRow(rule)
                        if index < visible.count - 1 {
                            Divider()
                                .background(OutlineTheme.hairline(colorScheme))
                                .padding(.leading, 16)
                        }
                    }
                }
            }
        }
        .background(cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius))
    }

    private func domainRow(_ rule: DomainRule) -> some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { rule.enabled },
                set: { _ in Task { await store.toggleDomain(rule) } }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(OutlineTheme.primary)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(rule.pattern)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(rule.enabled ? OutlineTheme.textPrimary(colorScheme) : OutlineTheme.textSecondary(colorScheme))

                    Text(rule.scopeBadge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(rule.enabled ? (colorScheme == .dark ? OutlineTheme.primaryMedium : OutlineTheme.primaryDark) : OutlineTheme.textSecondary(colorScheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(
                                rule.enabled
                                    ? OutlineTheme.primary.opacity(colorScheme == .dark ? 0.28 : 0.16)
                                    : OutlineTheme.textSecondary(colorScheme).opacity(0.14)
                            )
                        )
                }

                if let note = rule.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                } else {
                    Text(rule.isWildcard ? "Routes all subdomains of \(rule.baseDomain) via VPN" : "Routes exact host via VPN")
                        .font(.system(size: 11))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                }
            }

            Spacer()

            Button {
                ui.testInput = rule.isWildcard ? "sub.\(rule.baseDomain)" : rule.pattern
                runRouteTest()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("Test rule matching")

            Button {
                store.domainToEdit = rule
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 12.5))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("Edit domain")

            Button {
                Task { await store.removeDomain(rule) }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12.5))
                    .foregroundStyle(OutlineTheme.error(colorScheme).opacity(0.85))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("Remove domain")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Route & Remote DNS Tester Card

    private var routeTesterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Test domain routing")
                .font(OutlineTheme.bodyFont(size: 14, weight: .semibold))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            HStack(spacing: 8) {
                TextField("e.g. api.example.com", text: $ui.testInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .onSubmit { runRouteTest() }

                Button("TEST") {
                    runRouteTest()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(OutlineTheme.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(OutlineTheme.primary, lineWidth: 1)
                )

                Button {
                    runRemoteDNS()
                } label: {
                    if ui.isResolving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("RESOLVE DNS")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(store.connectionState == .connected ? OutlineTheme.primary : OutlineTheme.textSecondary(colorScheme))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .disabled(store.connectionState != .connected || ui.isResolving || ui.testInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let res = ui.testResult {
                HStack(spacing: 8) {
                    Image(systemName: res.matched ? "checkmark.shield.fill" : "arrow.up.right.circle.fill")
                        .foregroundStyle(res.matched ? OutlineTheme.primary : OutlineTheme.textSecondary(colorScheme))
                    if res.matched {
                        Text("**\(res.domain)** → **VPN** (matched `\(res.matchedRule)`)")
                            .font(.system(size: 12))
                    } else {
                        Text("**\(res.domain)** → **DIRECT** (bypasses VPN)")
                            .font(.system(size: 12))
                    }
                }
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
            }

            if let dns = ui.dnsResult {
                VStack(alignment: .leading, spacing: 2) {
                    if !dns.ipv4.isEmpty {
                        Text("IPv4 (via Outline): \(dns.ipv4.joined(separator: ", "))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(OutlineTheme.primary)
                    }
                    if !dns.ipv6.isEmpty {
                        Text("IPv6 (via Outline): \(dns.ipv6.joined(separator: ", "))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(OutlineTheme.primary)
                    }
                }
            }
            if let dnsError = ui.dnsError {
                Text(dnsError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(OutlineTheme.error(colorScheme))
            }
        }
        .padding(16)
        .background(cardSurface)
    }

    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
            .fill(OutlineTheme.cardBackground(colorScheme))
            .overlay(
                RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                    .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.05), radius: 4, x: 0, y: 1)
    }

    private func addDomain() {
        let raw = ui.domainInput
        let note = ui.noteInput
        Task {
            if let err = await store.addDomain(raw, note: note) {
                ui.inputError = err
            } else {
                ui.domainInput = ""
                ui.noteInput = ""
                ui.inputError = nil
            }
        }
    }

    private func runRouteTest() {
        let cleaned = ui.testInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        ui.testResult = store.testDomainRoute(cleaned)
        ui.dnsResult = nil
        ui.dnsError = nil
    }

    private func runRemoteDNS() {
        let cleaned = DomainValidator.normalize(ui.testInput)
        guard !cleaned.isEmpty else { return }
        ui.isResolving = true
        ui.dnsResult = nil
        ui.dnsError = nil
        Task {
            do {
                ui.dnsResult = try await store.resolveViaTunnel(cleaned)
            } catch {
                ui.dnsError = error.localizedDescription
            }
            ui.isResolving = false
        }
    }
}
