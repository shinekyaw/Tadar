import SwiftUI

private enum DomainSheet: Identifiable {
    case add
    case presets
    case test(String)
    case actions(DomainRule)

    var id: String {
        switch self {
        case .add:              return "add"
        case .presets:          return "presets"
        case .test(let d):      return "test-\(d)"
        case .actions(let r):   return "actions-\(r.id)"
        }
    }
}

private enum BulkDomainAction: Identifiable {
    case clear
    case reset

    var id: Self { self }
}

@MainActor
private final class DomainsViewState: ObservableObject {
    @Published var searchQuery = ""
    @Published var selectedCategory = "all"
    @Published var activeSheet: DomainSheet?
    @Published var confirmAction: BulkDomainAction?
}

@MainActor
private final class AddDomainSheetState: ObservableObject {
    @Published var domainInput = ""
    @Published var noteInput = ""
    @Published var inputError: String?
}

@MainActor
private final class TestDomainSheetState: ObservableObject {
    @Published var testInput = ""
    @Published var testResult: DomainTestResult?
    @Published var dnsResult: RemoteDNSResult?
    @Published var dnsError: String?
    @Published var isResolving = false
}

/// Domains screen matching the Tadar Android redesign:
/// header with overflow menu, search + add button, category chips, service-grouped cards, and modal sheets.
struct DomainsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var ui = DomainsViewState()

    private var categoryTabs: [(id: String, title: String, count: Int)] {
        var tabs: [(String, String, Int)] = [("all", "All", store.domains.count)]
        for pack in DomainPresets.all {
            let count = store.domains.filter { $0.displayCategory == pack.id }.count
            if count > 0 {
                let shortTitle = pack.title.components(separatedBy: " ").first ?? pack.title
                tabs.append((pack.id, shortTitle, count))
            }
        }
        let customCount = store.domains.filter { $0.displayCategory == "custom" }.count
        if customCount > 0 {
            tabs.append(("custom", "Custom", customCount))
        }
        return tabs
    }

    private var activeCategory: String {
        categoryTabs.contains(where: { $0.id == ui.selectedCategory }) ? ui.selectedCategory : "all"
    }

    private var filteredDomains: [DomainRule] {
        let q = ui.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cat = activeCategory
        return store.domains.filter { rule in
            let matchesCat = cat == "all" || rule.displayCategory == cat
            let matchesQuery = q.isEmpty
                || rule.pattern.lowercased().contains(q)
                || (rule.note?.lowercased().contains(q) ?? false)
            return matchesCat && matchesQuery
        }
    }

    private var groupedDomains: [(name: String, rules: [DomainRule])] {
        var order: [String] = []
        var map: [String: [DomainRule]] = [:]
        for rule in filteredDomains {
            let heading = rule.displayCategory == "custom" ? "Added by you" : ServiceNames.of(rule.pattern)
            if map[heading] == nil {
                order.append(heading)
                map[heading] = [rule]
            } else {
                map[heading]?.append(rule)
            }
        }
        return order.compactMap { name in
            map[name].map { (name: name, rules: $0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection

            if filteredDomains.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(groupedDomains, id: \.name) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group.name)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                                    .padding(.horizontal, 4)

                                TadarCard {
                                    ForEach(Array(group.rules.enumerated()), id: \.element.id) { index, rule in
                                        if index > 0 {
                                            Rectangle()
                                                .fill(OutlineTheme.hairline(colorScheme))
                                                .frame(height: 1)
                                        }
                                        DomainRowView(
                                            rule: rule,
                                            onClick: { ui.activeSheet = .actions(rule) },
                                            onToggle: { Task { await store.toggleDomain(rule) } }
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, OutlineTheme.gutter)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OutlineTheme.background(colorScheme))
        .sheet(item: $ui.activeSheet) { sheet in
            switch sheet {
            case .add:
                AddDomainSheet()
                    .environmentObject(store)
            case .presets:
                PresetPacksSheet()
                    .environmentObject(store)
            case .test(let initial):
                TestDomainSheet(initialDomain: initial)
                    .environmentObject(store)
            case .actions(let rule):
                DomainActionsSheet(
                    rule: rule,
                    onTest: {
                        let sample = rule.isWildcard ? "sub.\(rule.baseDomain)" : rule.pattern
                        ui.activeSheet = .test(sample)
                    },
                    onEdit: {
                        ui.activeSheet = nil
                        store.domainToEdit = rule
                    },
                    onRemove: {
                        ui.activeSheet = nil
                        Task { await store.removeDomain(rule) }
                    }
                )
            }
        }
        .alert(
            ui.confirmAction == .clear ? "Remove all domains?" : "Reset to defaults?",
            isPresented: Binding(
                get: { ui.confirmAction != nil },
                set: { if !$0 { ui.confirmAction = nil } }
            ),
            presenting: ui.confirmAction
        ) { action in
            Button(action == .clear ? "Remove all" : "Reset", role: .destructive) {
                Task {
                    if action == .clear {
                        await store.clearAllDomains()
                    } else {
                        await store.resetToDefaultDomains()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your current domain list will be replaced. This cannot be undone.")
        }
    }

    // MARK: - Header, Search & Chips

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Domains")
                        .font(.system(size: 27, weight: .bold))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    Text("\(store.enabledDomainCount) of \(store.domains.count) use the VPN")
                        .font(.system(size: 13.5))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                }
                Spacer()
                Menu {
                    Button {
                        ui.activeSheet = .presets
                    } label: {
                        Label("Preset packs", systemImage: "square.stack.3d.up")
                    }
                    Button {
                        ui.activeSheet = .test("")
                    } label: {
                        Label("Test a domain", systemImage: "magnifyingglass")
                    }
                    Button {
                        ui.confirmAction = .reset
                    } label: {
                        Label("Reset to defaults", systemImage: "arrow.clockwise")
                    }
                    Divider()
                    Button(role: .destructive) {
                        ui.confirmAction = .clear
                    } label: {
                        Label("Remove all", systemImage: "trash")
                    }
                    .disabled(store.domains.isEmpty)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 32)
                .help("Domain list options")
            }

            HStack(spacing: 10) {
                searchField

                Button {
                    ui.activeSheet = .add
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(OutlineTheme.primary, in: RoundedRectangle(cornerRadius: OutlineTheme.controlRadius, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: OutlineTheme.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Add domain")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(categoryTabs, id: \.id) { tab in
                        categoryChip(
                            label: "\(tab.title) \(tab.count)",
                            selected: activeCategory == tab.id
                        ) {
                            ui.selectedCategory = tab.id
                        }
                    }
                }
            }
        }
        .padding(.horizontal, OutlineTheme.gutter)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        let shape = RoundedRectangle(cornerRadius: OutlineTheme.controlRadius, style: .continuous)
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))

            TextField("Search domains", text: $ui.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 14.5))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

            if !ui.searchQuery.isEmpty {
                Button {
                    ui.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 48)
        .background(OutlineTheme.cardBackground(colorScheme), in: shape)
        .overlay(shape.stroke(OutlineTheme.inputBorder(colorScheme), lineWidth: 1))
    }

    private func categoryChip(label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(selected ? OutlineTheme.background(colorScheme) : OutlineTheme.textPrimary(colorScheme))
                .padding(.horizontal, 15)
                .frame(height: 38)
                .background(
                    selected ? OutlineTheme.textPrimary(colorScheme) : OutlineTheme.cardBackground(colorScheme),
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(
                        selected ? OutlineTheme.textPrimary(colorScheme) : OutlineTheme.inputBorder(colorScheme),
                        lineWidth: 1
                    )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Text(store.domains.isEmpty ? "No domains added yet" : "No domains match your search.")
                .font(.system(size: 15))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
            if store.domains.isEmpty {
                TadarSecondaryButton(title: "Browse preset packs") {
                    ui.activeSheet = .presets
                }
                .frame(maxWidth: 220)
            }
            Spacer()
        }
        .padding(.horizontal, OutlineTheme.gutter)
    }
}

// MARK: - Domain Row

private struct DomainRowView: View {
    let rule: DomainRule
    let onClick: () -> Void
    let onToggle: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onClick) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.pattern)
                        .font(.system(size: 15))
                        .foregroundStyle(rule.enabled ? OutlineTheme.textPrimary(colorScheme) : OutlineTheme.textSecondary(colorScheme))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(rule.note ?? (rule.isWildcard ? "All subdomains" : "Exact host"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .padding(.leading, 16)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            TadarSwitch(checked: rule.enabled, label: rule.pattern, onToggle: onToggle)
                .padding(.trailing, 8)
        }
    }
}

// MARK: - Add Domain Sheet

private struct AddDomainSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ui = AddDomainSheetState()

    var body: some View {
        TadarSheetContainer(
            title: "Add domain",
            subtitle: "Only listed domains use the VPN. Everything else connects directly."
        ) {
            TadarField(
                label: "Domain",
                text: $ui.domainInput,
                placeholder: "example.com",
                support: ui.inputError ?? "Use *.example.com to include all subdomains.",
                isError: ui.inputError != nil,
                isMonospaced: true,
                onSubmit: submit
            )
            .onChange(of: ui.domainInput) { _, _ in ui.inputError = nil }

            TadarField(
                label: "Label (optional)",
                text: $ui.noteInput,
                placeholder: "Example",
                onSubmit: submit
            )

            HStack(spacing: 12) {
                TadarSecondaryButton(title: "Cancel") { dismiss() }
                TadarPrimaryButton(
                    title: "Add domain",
                    enabled: !ui.domainInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    action: submit
                )
            }
        }
    }

    private func submit() {
        let raw = ui.domainInput
        let note = ui.noteInput
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
            if let err = await store.addDomain(raw, note: note) {
                ui.inputError = err
            } else {
                dismiss()
            }
        }
    }
}

// MARK: - Domain Actions Sheet

private struct DomainActionsSheet: View {
    let rule: DomainRule
    let onTest: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TadarSheetContainer(title: rule.pattern, subtitle: rule.note, width: 370) {
            VStack(spacing: 0) {
                sheetAction(icon: "magnifyingglass", title: "Test routing", tint: OutlineTheme.textPrimary(colorScheme), action: onTest)
                sheetAction(icon: "pencil", title: "Edit", tint: OutlineTheme.textPrimary(colorScheme), action: onEdit)
                Rectangle()
                    .fill(OutlineTheme.hairline(colorScheme))
                    .frame(height: 1)
                    .padding(.vertical, 6)
                sheetAction(icon: "trash", title: "Remove", tint: OutlineTheme.error(colorScheme), action: onRemove)
            }

            TadarSecondaryButton(title: "Close") { dismiss() }
        }
    }

    private func sheetAction(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(tint)
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 15.5))
                    .foregroundStyle(tint)
                Spacer()
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Preset Packs Sheet

private struct PresetPacksSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TadarSheetContainer(
            title: "Preset packs",
            subtitle: "Turn a pack on to send its domains through the VPN.",
            width: 440
        ) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(DomainPresets.all) { pack in
                        Rectangle()
                            .fill(OutlineTheme.hairline(colorScheme))
                            .frame(height: 1)
                        presetRow(pack)
                    }
                }
            }
            .frame(maxHeight: 420)

            TadarSecondaryButton(title: "Done") { dismiss() }
        }
    }

    private func presetRow(_ pack: DomainPresetPack) -> some View {
        let packPatterns = Set(pack.entries.compactMap { entry -> String? in
            if case .success(let norm) = DomainValidator.validate(entry.pattern) { return norm }
            return nil
        })
        let matching = store.domains.filter { packPatterns.contains($0.pattern) }
        let enabledCount = matching.filter(\.enabled).count
        let totalCount = packPatterns.count
        let allEnabled = matching.count >= totalCount && enabledCount == totalCount

        let statusText: String = {
            if matching.isEmpty { return "\(totalCount) domains" }
            if allEnabled { return "All \(totalCount) domains on" }
            return "\(enabledCount) of \(totalCount) domains on"
        }()

        return HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(OutlineTheme.accentSoft(colorScheme))
                    .frame(width: 44, height: 44)
                Image(systemName: pack.icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(OutlineTheme.accent(colorScheme))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(pack.title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                Text(statusText)
                    .font(.system(size: 13))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                Text(pack.summary)
                    .font(.system(size: 13))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                if !matching.isEmpty {
                    Button {
                        Task { await store.removePresetPack(pack) }
                    } label: {
                        Text("Remove from list")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(OutlineTheme.error(colorScheme))
                            .padding(.top, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            TadarSwitch(checked: allEnabled, label: pack.title) {
                Task {
                    if allEnabled {
                        await store.setPresetPackEnabled(pack, enabled: false)
                    } else {
                        await store.applyPresetPack(pack)
                    }
                }
            }
        }
        .padding(.vertical, 14)
    }
}

// MARK: - Test Domain Sheet

private struct TestDomainSheet: View {
    let initialDomain: String
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var ui = TestDomainSheetState()

    var body: some View {
        TadarSheetContainer(title: "Test a domain", width: 420) {
            TadarField(
                label: "Domain",
                text: $ui.testInput,
                placeholder: "example.com",
                isMonospaced: true,
                onSubmit: runTest
            )

            HStack(spacing: 12) {
                TadarPrimaryButton(
                    title: "Test route",
                    enabled: !ui.testInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    action: runTest
                )
                TadarPrimaryButton(
                    title: ui.isResolving ? "Resolving" : "Resolve DNS",
                    enabled: store.connectionState == .connected && !ui.testInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    isLoading: ui.isResolving,
                    action: runRemoteDNS
                )
            }

            if let res = ui.testResult {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(OutlineTheme.headerLight)
                            .frame(width: 52, height: 44)
                        if res.matched {
                            OutlineLogoMark(size: 30)
                        } else {
                            Image(systemName: "globe")
                                .font(.system(size: 20))
                                .foregroundStyle(.white)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(res.matched ? "Goes through the VPN" : "Connects directly")
                            .font(.system(size: 15.5, weight: .medium))
                            .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        Text(res.matched ? "Matched \(res.matchedRule)" : "\(res.domain) is not on the list")
                            .font(.system(size: 13))
                            .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                            .lineLimit(2)
                    }
                    Spacer()
                }
                .padding(14)
                .background(OutlineTheme.accentSoft(colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if let dns = ui.dnsResult {
                VStack(alignment: .leading, spacing: 4) {
                    if !dns.ipv4.isEmpty {
                        Text("IPv4 (via Outline): \(dns.ipv4.joined(separator: ", "))")
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(OutlineTheme.accent(colorScheme))
                            .textSelection(.enabled)
                    }
                    if !dns.ipv6.isEmpty {
                        Text("IPv6 (via Outline): \(dns.ipv6.joined(separator: ", "))")
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(OutlineTheme.accent(colorScheme))
                            .textSelection(.enabled)
                    }
                }
            }

            if let dnsError = ui.dnsError {
                Text(dnsError)
                    .font(.system(size: 13))
                    .foregroundStyle(OutlineTheme.error(colorScheme))
            }

            TadarSecondaryButton(title: "Close") { dismiss() }
        }
        .onAppear {
            if !initialDomain.isEmpty {
                ui.testInput = initialDomain
                ui.testResult = store.testDomainRoute(initialDomain)
            }
        }
    }

    private func runTest() {
        let cleaned = ui.testInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        ui.testResult = store.testDomainRoute(cleaned)
        ui.dnsResult = nil
        ui.dnsError = nil
    }

    private func runRemoteDNS() {
        let normalized = DomainValidator.normalize(ui.testInput)
        guard !normalized.isEmpty else { return }
        ui.isResolving = true
        ui.dnsResult = nil
        ui.dnsError = nil
        Task {
            do {
                ui.dnsResult = try await store.resolveViaTunnel(normalized)
            } catch {
                ui.dnsError = error.localizedDescription
            }
            ui.isResolving = false
        }
    }
}
