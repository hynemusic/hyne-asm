import AppKit
import SwiftUI
import HMLauncherCore

/// Left navigation of the settings window, like System Settings: brand, search field, pages, Live status and language.
struct SettingsSidebar: View {
    /// The page on screen (LES Import counts as Profiles).
    let page: SettingsPage
    @ObservedObject var model: AppModel
    let pluginCount: Int
    let go: (SettingsTarget) -> Void
    @State private var query = Dev.env("HM_SETTINGS_SEARCH") ?? ""
    @State private var picked = 0
    @FocusState private var searching: Bool
    @State private var keys: Any?

    private var results: [SettingInfo] { SettingsSearch.results(query) }
    private var isSearching: Bool { query.contains { !$0.isWhitespace } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.top, 44) // room for the window's traffic lights
                .padding(.horizontal, DS.Space.l)
                .padding(.bottom, DS.Space.m)
            if !Palette.current.logoColors.isEmpty {
                LogoStripe(height: 3).padding(.horizontal, DS.Space.l).padding(.bottom, DS.Space.m)
            }
            SearchField(placeholder: Loc.t("Einstellungen suchen", "Search settings"), text: $query)
                .focused($searching)
                .padding(.horizontal, DS.Space.m)
                .padding(.bottom, DS.Space.m)
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    if isSearching { resultList } else {
                        ForEach(SettingsGroup.allCases, id: \.self) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.title.localizedUppercase).font(DS.Font.sectionLabel).kerning(0.5).foregroundColor(DS.textTertiary)
                                    .padding(.horizontal, DS.Space.s).padding(.bottom, 2)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(group.pages, id: \.self) { navRow($0) }
                            }
                        }
                    }
                }
                .padding(.horizontal, DS.Space.s)
            }
            footer
                .padding(DS.Space.l)
        }
        .background(DS.sidebar)
        .onChange(of: query) { _ in picked = 0 }
        .onAppear {
            guard keys == nil else { return }
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { searchKey($0) }
        }
        .onDisappear {
            if let keys { NSEvent.removeMonitor(keys) }
            keys = nil
        }
    }

    // MARK: Search

    /// Arrows pick a result, Enter opens it, Esc clears the field.
    private func searchKey(_ event: NSEvent) -> NSEvent? {
        guard searching, isSearching, event.window == NSApp.keyWindow else { return event }
        switch event.keyCode {
        case 125: picked = min(picked + 1, max(results.count - 1, 0))
        case 126: picked = max(picked - 1, 0)
        case 36, 76: if results.indices.contains(picked) { open(results[picked]) }
        case 53: query = ""
        default: return event
        }
        return nil
    }

    private func open(_ info: SettingInfo) {
        query = ""
        searching = false
        go(.setting(info.id))
    }

    @ViewBuilder private var resultList: some View {
        let results = results
        if results.isEmpty {
            Text(Loc.t("Keine Einstellung gefunden", "No setting found"))
                .font(DS.Font.secondary).foregroundColor(DS.textTertiary)
                .frame(maxWidth: .infinity).padding(.top, DS.Space.l)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(results.enumerated()), id: \.element.id) { i, info in
                    Button { open(info) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(info.title).font(DS.Font.bodyStrong).foregroundColor(i == picked ? DS.textPrimary : DS.textSecondary)
                                .lineLimit(2).multilineTextAlignment(.leading)
                            Text(info.page?.title ?? Loc.t("Unten in dieser Leiste", "At the bottom of this bar"))
                                .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, DS.Space.s).padding(.vertical, 6)
                        .plate(lit: i == picked, radius: DS.Radius.m)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(i == picked ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Pages

    private func symbol(_ page: SettingsPage) -> String {
        switch page {
        case .library: return "square.grid.2x2"
        case .profiles: return "person.2.crop.square.stack"
        case .appearance: return "paintpalette"
        case .open: return "command"
        case .insert: return "macwindow.badge.plus"
        case .search: return "text.magnifyingglass"
        case .stats: return "chart.bar.xaxis"
        case .connection: return "link"
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("HYNE ASM").font(DS.Font.sectionTitle).fontWeight(.bold).foregroundColor(DS.textPrimary)
                Text("Ableton Shortcuts Manager").font(DS.Font.caption).foregroundColor(DS.textTertiary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func navRow(_ item: SettingsPage) -> some View {
        let selected = page == item
        return Button { go(.page(item)) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol(item))
                    .font(.themed(13, .medium))
                    // Lit like a pad's icon: accent with a glow on the open page.
                    .foregroundColor(selected ? .accent : DS.textSecondary)
                    .shadow(color: selected ? Color.accent.opacity(0.7) : .clear, radius: 4)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.s).fill(DS.raised))
                Text(item.title).font(DS.Font.bodyStrong).foregroundColor(selected ? DS.textPrimary : DS.textSecondary)
                Spacer(minLength: 0)
                if item == .connection, model.connectionNeedsYou {
                    Circle().fill(DS.warning).frame(width: 7, height: 7)
                        .accessibilityLabel(Loc.t("Hier fehlt noch etwas", "Something is missing here"))
                }
            }
            .padding(.horizontal, DS.Space.s)
            .padding(.vertical, 5)
            .plate(lit: selected, radius: DS.Radius.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            UpdateNote(updater: model.updater) { go(.setting(.updates)) }
            Button { go(.page(.connection)) } label: { status }.buttonStyle(.plain)
                .tooltip(Loc.t("Verbindung und Hilfe", "Connection and help"))
            Picker(selection: $model.config.language) {
                Text(Loc.t("Automatisch", "Automatic")).tag(Language?.none)
                Text("Deutsch").tag(Language?.some(.de))
                Text("English").tag(Language?.some(.en))
            } label: {
                Image(systemName: "globe").foregroundColor(DS.textTertiary)
            }
            .controlSize(.small)
            .tooltip(Loc.t("Sprache", "Language"))
            .setting(.language)
            if let version = Self.version {
                Text("Version \(version)")
                    .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    .textSelection(.enabled)   // to copy into a bug report
            }
        }
    }

    private var scriptProblem: Bool { model.scriptState != .installed }

    private var status: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(!model.hasPermission ? DS.warning : model.isConnected ? DS.success : scriptProblem ? DS.warning : DS.textTertiary)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.isConnected ? Loc.t("Mit Live verbunden", "Connected to Live") : Loc.t("Live nicht verbunden", "Live not connected"))
                    .font(DS.Font.caption.weight(.medium)).foregroundColor(DS.textSecondary)
                Text(!model.hasPermission ? Loc.t("Klicks in Live erlauben", "Allow clicks in Live") : model.isConnected
                     ? "Live \(model.liveVersion ?? "") · \(Loc.number(pluginCount)) " + Loc.t("Einträge", "items")
                     : model.scriptState == .missing ? Loc.t("Live-Script installieren", "Install the Live script")
                     : model.scriptState == .outdated ? Loc.t("Live-Script aktualisieren", "Update the Live script")
                     : Loc.t("In Live ASMbridge wählen", "Select ASMbridge in Live"))
                    .font(DS.Font.caption).foregroundColor(DS.textTertiary).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Nil when the app runs outside its bundle (development).
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
}

/// "Update to 1.5.0" at the bottom of the sidebar, only while there is one.
private struct UpdateNote: View {
    @ObservedObject var updater: Updater
    let open: () -> Void

    var body: some View {
        if let update = updater.update {
            Button(action: open) {
                Label(Loc.t("Update auf \(update.version)", "Update to \(update.version)"), systemImage: "arrow.down.circle.fill")
                    .font(DS.Font.bodyStrong).foregroundColor(.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, DS.Space.s).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.m).fill(Color.accent.opacity(0.12)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A tiny picture of a theme: its panel with two rows, a highlighted one and the accents.
struct ThemeSwatch: View {
    let palette: Palette

    var body: some View {
        GeometryReader { geo in
            let r = 6 * palette.radiusScale
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: r).fill(palette.panelSurface)
                if !palette.logoColors.isEmpty {
                    HStack(spacing: 0) { ForEach(Array(palette.logoColors.enumerated()), id: \.offset) { Rectangle().fill($0.element) } }
                        .frame(height: 2.5)
                }
                RoundedRectangle(cornerRadius: r).strokeBorder(palette.panelStroke)
                VStack(alignment: .leading, spacing: geo.size.height * 0.08) {
                    HStack(spacing: 3) {
                        Capsule().fill(palette.accent).frame(width: geo.size.width * 0.18, height: 2.5)
                        Spacer()
                    }
                    RoundedRectangle(cornerRadius: r * 0.5).fill(palette.accentStrong.opacity(0.45))
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1).fill(palette.accent).frame(width: 3).padding(2)
                        }
                    RoundedRectangle(cornerRadius: r * 0.5).fill(palette.panelRow)
                }
                .padding(geo.size.width * 0.09)
            }
        }
    }
}
