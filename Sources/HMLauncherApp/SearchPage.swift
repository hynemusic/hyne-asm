import SwiftUI
import HMLauncherCore

/// Popover list to pick one plugin, device or preset from Live's list (one row per plugin, best format).
struct ItemPicker: View {
    let items: [PluginItem]
    var title: String
    let onPick: (PluginItem) -> Void
    @State private var query = ""

    private var matches: [PluginItem] {
        let all = PluginVariants.collapse(items).map(\.preferred)
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let q = SearchMatcher.Prepared(query)
        var hits: [(item: PluginItem, score: Int)] = []
        for i in all {
            if let score = SearchMatcher.score(SearchMatcher.Prepared(i.name), q) { hits.append((i, score)) }
        }
        hits.sort { a, b in
            let (pa, pb) = (a.item.source == .livePresets, b.item.source == .livePresets)
            if pa != pb { return pb } // Live's own presets last
            if a.score != b.score { return a.score > b.score }
            return a.item.name.localizedCaseInsensitiveCompare(b.item.name) == .orderedAscending
        }
        return hits.prefix(40).map { $0.item }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(title).font(DS.Font.columnTitle).foregroundColor(DS.textPrimary)
            SearchField(placeholder: Loc.t("Plugin, Device oder Preset …", "Plugin, device or preset …"), text: $query)
            ScrollView {
                LazyVStack(spacing: 1) {
                    if query.isEmpty {
                        HintText(text: Loc.t("Tipp los, um zu suchen.", "Start typing to search."), icon: nil).padding(.top, DS.Space.s)
                    }
                    ForEach(matches, id: \.uri) { item in
                        Button { onPick(item) } label: {
                            HStack(spacing: DS.Space.s) {
                                Image(systemName: IconCatalog.symbolName(for: IconGuesser.guess(item)))
                                    .font(.system(size: 12)).foregroundColor(DS.textSecondary).frame(width: 18)
                                Text(item.name).font(DS.Font.body).foregroundColor(DS.textPrimary).lineLimit(1)
                                Spacer()
                                Text(item.source == .livePresets ? item.path.first ?? "Live" : UsageKind(item.source).title).font(DS.Font.caption).foregroundColor(DS.textTertiary)
                            }
                            .padding(.horizontal, DS.Space.s)
                            .frame(height: 28)
                            .contentShape(Rectangle())
                            .modifier(HoverHighlight())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 280)
        }
        .padding(DS.Space.l)
        .frame(width: 380)
        .background(DS.surface)
    }
}

/// Settings page "Search & Projects". Search rules: type a search, see the results exactly as the quick search ranks them,
/// and pin, reorder or hide results for that search term; they apply to the panel filter and the quick search. Below:
/// abbreviations, the folders with Live sets, and Live's own presets.
struct SearchPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var catalog: PluginCatalog
    @State private var query = Dev.env("HM_SEARCH_QUERY") ?? "" // developer aid for screenshots
    @State private var addingPin = false
    @State private var newShort = ""
    @State private var newTarget = ""

    private var normalized: String { SearchTuning.normalize(query) }
    private var effectiveRule: SearchRule? { SearchTuning.rule(for: query, in: model.config.searchRules) }

    private var results: [QuickResult] {
        guard !normalized.isEmpty else { return [] }
        return QuickSearch(config: model.config, index: model.searchIndex, usage: model.usage.counts).results(query)
    }

    var body: some View {
        PageContainer(title: SettingsPage.search.title,
                      subtitle: Loc.t("Was die Suche findet und in welcher Reihenfolge.", "What the search finds, and in which order."),
                      maxWidth: 780) { EmptyView() } content: {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                rulesSection
                abbreviationsCard
                ProjectSettingsCard(model: model, store: model.projects)
                livePresetsCard
            }
            .padding(.bottom, DS.Space.l)
        }
    }

    // MARK: Search rules

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            SettingsCard(Loc.t("Suchregeln", "Search Rules"), symbol: "text.magnifyingglass") {
                SettingsCaption(Loc.t("Tipp einen Suchbegriff und bestimm, was oben steht und was gar nicht erscheint. Gilt im Panel und in der Schnellsuche, auch für längere Eingaben: eine Regel für „ser“ gilt auch bei „serum“.",
                                      "Type a search and decide what comes first and what never shows. Works in the panel and the quick search, and for longer input too: a rule for “ser” also applies to “serum”."))
                SearchField(placeholder: Loc.t("Suchbegriff, z. B. „ser“", "Search term, e.g. “ser”"), text: $query)
                if !model.config.searchRules.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(model.config.searchRules.enumerated()), id: \.element.id) { i, rule in
                            if i > 0 { SettingsDivider() }
                            ruleRow(rule)
                        }
                    }
                }
            }
            if !normalized.isEmpty { resultsCard }
        }
        .setting(.searchRules)
    }

    private var resultsCard: some View {
        let rule = effectiveRule
        let pinned = Set(rule?.pinned ?? [])
        return VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack {
                SectionLabel(text: Loc.t("Treffer für „\(normalized)“", "Results for “\(normalized)”"))
                Spacer()
                if let expanded = SearchTuning.expand(query, aliases: model.config.searchAliases) {
                    Text(Loc.t("Sucht auch „\(expanded)“", "Also searches “\(expanded)”"))
                        .font(DS.Font.caption).foregroundColor(.accent)
                }
                if let rule, rule.query != normalized {
                    Text(Loc.t("Regel von „\(rule.query)“ gilt", "Rule for “\(rule.query)” applies"))
                        .font(DS.Font.caption).foregroundColor(.accent)
                }
                Button { addingPin = true } label: { Label(Loc.t("Anderes Plugin anpinnen …", "Pin another plugin …"), systemImage: "pin") }
                    .buttonStyle(.borderless).font(DS.Font.caption)
                    .popover(isPresented: $addingPin, arrowEdge: .bottom) {
                        ItemPicker(items: catalog.items, title: Loc.t("Bei „\(normalized)“ ganz oben zeigen", "Show first for “\(normalized)”")) { item in
                            model.config.pinSearchResult(PluginVariants.Keys(catalog.items).key(item), for: query)
                            addingPin = false
                        }
                    }
            }
            LazyVStack(spacing: 0) {
                    if results.isEmpty {
                        Text(Loc.t("Keine Treffer", "No results")).font(DS.Font.body).foregroundColor(DS.textTertiary)
                            .frame(maxWidth: .infinity, minHeight: 80)
                    }
                    ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                        if index > 0 { Rectangle().fill(DS.hairline).frame(height: 1).padding(.leading, 76) }
                        resultRow(index, result, isPinned: pinned.contains(result.row.usageKey))
                    }
                    hiddenSection(rule)
            }
            .plate(lit: false, radius: DS.Radius.l, filled: true)
        }
    }

    private func resultRow(_ index: Int, _ result: QuickResult, isPinned: Bool) -> some View {
        let r = result.row
        let key = r.usageKey
        let uses = model.usage.counts[key] ?? 0
        return HStack(spacing: DS.Space.m) {
            Text(index < 9 ? "\(index + 1)" : "")
                .font(DS.Font.keycap)
                .foregroundColor(isPinned ? .onAccent : DS.textSecondary)
                .frame(width: 18, height: 18)
                .background(RoundedRectangle(cornerRadius: 5).fill(isPinned ? Color.accent : (index < 9 ? DS.raised : .clear)))
            Image.icon(IconCatalog.symbolName(for: r.iconID), size: 14)
                .font(.system(size: 12)).foregroundColor(Color(label: r.colorID) ?? DS.textSecondary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(DS.raised))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(r.title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary).lineLimit(1)
                    if isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 9)).foregroundColor(.accent)
                    }
                }
                Text([result.place ?? (r.source == .livePresets
                          ? PluginGrouping.placeLabel(PluginItem(uri: r.uri, name: r.name, source: r.source, path: r.path))
                          : Loc.t("Alle Plugins", "All plugins")), uses > 0 ? Loc.t("\(uses)× eingefügt", "inserted \(uses)×") : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(DS.Font.caption).foregroundColor(DS.textTertiary).lineLimit(1)
            }
            Spacer(minLength: DS.Space.m)
            if isPinned {
                IconButton(symbol: "chevron.up", help: Loc.t("Weiter nach oben", "Move up")) {
                    model.config.movePinnedSearchResult(key, by: -1, for: query)
                }
                IconButton(symbol: "chevron.down", help: Loc.t("Weiter nach unten", "Move down")) {
                    model.config.movePinnedSearchResult(key, by: 1, for: query)
                }
                IconButton(symbol: "pin.slash", help: Loc.t("Nicht mehr anpinnen", "Unpin")) {
                    model.config.unpinSearchResult(key, for: query)
                }
            } else {
                IconButton(symbol: "pin", help: Loc.t("Bei dieser Suche ganz oben zeigen", "Show first for this search")) {
                    model.config.pinSearchResult(key, for: query)
                }
            }
            IconButton(symbol: "eye.slash", help: Loc.t("Bei dieser Suche nie zeigen", "Never show for this search")) {
                model.config.hideSearchResult(key, for: query)
            }
        }
        .padding(.horizontal, DS.Space.m)
        .frame(height: 50)
        .background(isPinned ? Color.accent.opacity(0.06) : .clear)
    }

    @ViewBuilder
    private func hiddenSection(_ rule: SearchRule?) -> some View {
        if let hidden = rule?.hidden, !hidden.isEmpty {
            let index = model.searchIndex
            VStack(alignment: .leading, spacing: DS.Space.s) {
                SectionLabel(text: Loc.t("Ausgeblendet", "Hidden"))
                ForEach(hidden, id: \.self) { key in
                    HStack(spacing: DS.Space.s) {
                        Image(systemName: "eye.slash").font(.system(size: 11)).foregroundColor(DS.textTertiary).frame(width: 18)
                        Text(index.globalRow(forKey: key)?.name ?? UsageStats.readableName(key)).font(DS.Font.body).foregroundColor(DS.textSecondary).strikethrough()
                        Spacer()
                        Button(Loc.t("Wieder zeigen", "Show again")) { model.config.unhideSearchResult(key, for: query) }
                            .buttonStyle(.borderless).font(DS.Font.caption)
                    }
                }
            }
            .padding(DS.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.canvas.opacity(0.5))
            .hairline(.top)
        }
    }

    // MARK: Abbreviations

    /// "c1" → "console 1": typing the abbreviation also finds what it stands for (first), in the panel and the quick search.
    private var abbreviationsCard: some View {
        SettingsCard(Loc.t("Abkürzungen", "Abbreviations"), symbol: "character.cursor.ibeam", setting: .abbreviations) {
            SettingsCaption(Loc.t("Eine Abkürzung sucht zusätzlich nach dem, wofür sie steht. Beispiel: „c1“ findet „Console 1“.",
                                  "An abbreviation also searches for what it stands for. Example: “c1” finds “Console 1”."))
            HStack(spacing: DS.Space.s) {
                TextField(Loc.t("Kurz", "Short"), text: $newShort).frame(width: 90)
                Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundColor(DS.textTertiary)
                TextField(Loc.t("steht für …", "stands for …"), text: $newTarget).onSubmit(addAlias).frame(maxWidth: 260)
                Button(Loc.t("Hinzufügen", "Add"), action: addAlias)
                    .disabled(SearchTuning.normalize(newShort).isEmpty || SearchTuning.normalize(newTarget).isEmpty)
            }
            .textFieldStyle(.roundedBorder)
            if !model.config.searchAliases.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.config.searchAliases) { alias in
                        SettingsDivider()
                        aliasRow(alias)
                    }
                }
            }
        }
    }

    private func addAlias() {
        model.config.setSearchAlias(short: newShort, target: newTarget)
        query = SearchTuning.normalize(newShort)
        newShort = ""; newTarget = ""
    }

    private func aliasRow(_ alias: SearchAlias) -> some View {
        HStack(spacing: DS.Space.s) {
            Button { query = alias.short } label: {
                HStack(spacing: 6) {
                    Text(alias.short).font(DS.Font.code).foregroundColor(DS.textPrimary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(DS.raised))
                    Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).foregroundColor(DS.textTertiary)
                    Text(alias.target).font(DS.Font.caption).foregroundColor(DS.textSecondary).lineLimit(1)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            IconButton(symbol: "trash", help: Loc.t("Abkürzung löschen", "Delete abbreviation")) { model.config.removeSearchAlias(alias.id) }
        }
        .padding(.horizontal, DS.Space.s)
        .frame(height: 34)
    }

    // MARK: Live's own presets

    private var livePresetsCard: some View {
        SettingsCard(Loc.t("Live-Presets", "Live Presets"), symbol: "slider.horizontal.3") {
            SettingsSwitch(Loc.t("Presets zeigen, die mit Live kommen", "Show the presets that come with Live"),
                           Loc.t("In der Suche stehen sie unter deinen Plugins und Presets, in der Bibliothek ganz unten nach Device sortiert.",
                                 "The search lists them below your plugins and presets, the Library at the very bottom, sorted by device.")
                               + (livePresetsStatus.map { "\n" + $0 } ?? ""),
                           isOn: $model.config.showLivePresets, setting: .livePresets)
        }
    }

    private var livePresetsStatus: String? {
        guard model.config.showLivePresets else { return nil }
        if model.isConnected, (model.scriptVersion.flatMap { Int($0) } ?? 0) < 7 {
            return Loc.t("Braucht das neue Live-Script: Aktualisier es unter „\(SettingsPage.connection.title)“.",
                         "Needs the new Live script: update it under “\(SettingsPage.connection.title)”.")
        }
        if model.isReadingLivePresets { return Loc.t("Live liest sie gerade ein …", "Live is reading them …") }
        let count = catalog.items.lazy.filter { $0.source == .livePresets }.count
        return count == 0 ? nil : Loc.t("\(count) Presets", "\(count) presets")
    }

    private func ruleRow(_ rule: SearchRule) -> some View {
        let active = effectiveRule?.id == rule.id
        return HStack(spacing: DS.Space.s) {
            Button { query = rule.query } label: {
                HStack(spacing: DS.Space.s) {
                    Text(rule.query)
                        .font(DS.Font.code)
                        .foregroundColor(active ? .onBrandBlue : DS.textPrimary)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(active ? Color.brandBlue : DS.raised))
                    Text([rule.pinned.isEmpty ? nil : Loc.t("\(rule.pinned.count) oben", "\(rule.pinned.count) pinned"),
                          rule.hidden.isEmpty ? nil : Loc.t("\(rule.hidden.count) aus", "\(rule.hidden.count) hidden")]
                            .compactMap { $0 }.joined(separator: " · "))
                        .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            IconButton(symbol: "trash", help: Loc.t("Regel löschen", "Delete rule")) { model.config.removeSearchRule(rule.id) }
        }
        .padding(.horizontal, DS.Space.m)
        .frame(height: 42)
    }
}
