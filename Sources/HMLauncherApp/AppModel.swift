import AppKit
import Combine
import Foundation
import HMLauncherCore

/// Shared app state. Every config change is saved immediately.
@MainActor
final class AppModel: ObservableObject {
    @Published var config: LauncherConfig {
        didSet {
            Loc.language = Language.resolve(config.language)
            if oldValue.colorLabels != config.colorLabels { ColorPalette.active = config.colorLabels }
            if oldValue.theme != config.theme || oldValue.themeColors != config.themeColors { Self.applyTheme(config.theme, colors: config.themeColors) }
            if oldValue.showLivePresets != config.showLivePresets {
                catalog.showsLivePresets = config.showLivePresets
                refreshLivePresets()
            }
            projects.use(folders: config.projectSettings.folders)
            invalidateSearchIndex()
            saveConfig()
        }
    }
    /// The sets of the project folders, for the quick search.
    let projects = ProjectStore()
    @Published private(set) var isConnected = false
    @Published private(set) var liveVersion: String?
    /// What the running Live script supports (insert after the selected device, all selected tracks).
    @Published private(set) var capabilities: BridgeCapabilities?
    @Published private(set) var scriptVersion: String?
    /// Kind of the track selected in Live (script version 6 and later), for the category the panel opens on.
    private(set) var trackType: TrackType?
    /// The panel was opened at least once since launch (welcome window, "Try it").
    @Published var panelOpened = false
    /// A config file existed when the app started (new users have none: the welcome window opens).
    let configExistedAtLaunch: Bool
    /// Settings should go there (set by the welcome window and the quick search, read by the Settings view).
    @Published var settingsRequest: SettingsTarget?
    /// A track read from Live, for the Settings view to open as a new template.
    @Published var trackReading: TrackReading?
    /// A menu from a link, for the Settings view to show.
    @Published var sharedMenu: SharedMenuPreview?
    let updater = Updater()
    let catalog: PluginCatalog
    private var catalogWatch: AnyCancellable?
    private var usageWatch: AnyCancellable?
    private var cachedIndex: SearchIndex?
    /// The last index built, used while a new one is being built: with big libraries a build takes seconds,
    /// and building on the main thread would freeze the panel. Briefly stale is better than frozen.
    private var lastIndex: SearchIndex?
    private var indexRebuild: Task<Void, Never>?

    /// Search data for the panel and the quick search, rebuilt only when the plugin list or the menu changed.
    /// Local HTTP endpoint for Stream Deck (the Connection page shows its state).
    let streamDeck = StreamDeckServer()
    /// When each item was first seen, for NEW badges.
    let seen = SeenStore(url: SeenStore.defaultURL)
    /// Newly installed items not yet filed or inserted (badge + "New" group in the settings browser).
    @Published private(set) var newURIs: Set<String> = []

    var searchIndex: SearchIndex {
        if let cachedIndex { return cachedIndex }
        if let lastIndex { return lastIndex } // the rebuild in the background takes over when done
        let index = SearchIndex(items: catalog.items, config: config, newURIs: newURIs) // only before the very first build
        cachedIndex = index
        lastIndex = index
        return index
    }

    /// Drops the index and builds the new one shortly after (changes often come in bursts, e.g. while typing a
    /// name), so the next double-right-click finds it ready.
    private func invalidateSearchIndex() {
        cachedIndex = nil
        indexRebuild?.cancel()
        let items = catalog.items, config = config, seen = seen, counts = usage.counts
        indexRebuild = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            // Built off the main thread, so editing in the settings never stutters.
            let (index, fresh) = await Task.detached(priority: .utility) { () -> (SearchIndex, Set<String>) in
                seen.update(with: items)
                let fresh = NewItems.uris(items: items, seen: seen, config: config, usage: counts)
                return (SearchIndex(items: items, config: config, newURIs: fresh), fresh)
            }.value
            guard !Task.isCancelled, let self else { return }
            if self.newURIs != fresh { self.newURIs = fresh }
            if self.cachedIndex == nil { self.cachedIndex = index; self.lastIndex = index }
        }
    }
    let versions = MenuVersionStore(directory: MenuVersionStore.defaultDirectory)
    /// Insert counts per plugin, used to rank search results.
    let usage = UsageStore(url: UsageStore.defaultURL)
    @Published private(set) var versionList: [MenuVersion] = []
    let client: BridgeClient
    private let store: ConfigStore

    init(store: ConfigStore = ConfigStore(url: ConfigStore.defaultURL), client: BridgeClient = BridgeClient(port: Dev.env("HM_PORT").flatMap(UInt16.init) ?? 47820)) {
        self.store = store
        self.client = client
        configExistedAtLaunch = FileManager.default.fileExists(atPath: store.url.path)
        let loaded = store.load()
        Loc.language = Language.resolve(loaded.language)
        config = loaded
        Self.applyTheme(loaded.theme, colors: loaded.themeColors)
        ColorPalette.active = loaded.colorLabels
        catalog = PluginCatalog(cacheURL: PluginCatalog.defaultCacheURL, client: client)
        catalog.showsLivePresets = loaded.showLivePresets
        saveConfig() // persists migrations right away
        catalogWatch = catalog.$items.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.invalidateSearchIndex() }
        }
        usageWatch = NotificationCenter.default.publisher(for: UsageStore.didChange).sink { [weak self] _ in
            DispatchQueue.main.async { self?.invalidateSearchIndex() }
        }
        invalidateSearchIndex() // first NEW check
        MenuColors.add = { [weak self] hex in self?.config.addColorLabel(hex: hex) }
    }

    /// HM_THEME=<name> previews a theme without saving it (developer aid for screenshots).
    private static func applyTheme(_ theme: AppTheme, colors: ThemeColors?) {
        let preview = Dev.env("HM_THEME").flatMap(AppTheme.init(rawValue:))
        Palette.apply(preview ?? theme, colors: colors)
    }

    func start() {
        catalog.loadCache()
        projects.use(folders: config.projectSettings.folders)
        Task {
            await client.setConnectionHandler { connected in
                Task { @MainActor [weak self] in self?.connectionChanged(connected) }
            }
            await client.setTrackHandler { type in
                Task { @MainActor [weak self] in self?.trackType = type }
            }
            await client.start()
        }
    }

    func saveConfig() {
        do { try store.save(config) } catch { NSLog("HYNE ASM: saving config failed: \(error)") }
    }

    // MARK: Menu versions, import, export

    func reloadVersions() {
        versionList = (try? versions.list()) ?? []
    }

    func saveVersion(name: String, automatic: Bool) throws {
        try versions.save(name: name, categories: config.categories, isAutomatic: automatic)
        reloadVersions()
    }

    /// Every change of the whole menu first saves the current state as an automatic version.
    private func backup(_ reason: String) throws {
        try saveVersion(name: reason, automatic: true)
    }

    func push(_ draft: ImportDraft, mode: ImportMode) throws {
        try backup(Loc.t("Vor LES-Import", "Before LES import"))
        config.apply(draft, mode: mode)
    }

    func restoreVersion(_ version: MenuVersion) throws {
        let doc = try versions.load(version.id)
        try backup(Loc.t("Vor Wiederherstellen von „\(version.name)“", "Before restoring “\(version.name)”"))
        config.restoreMenu(doc.categories)
    }

    func importMenuFile(_ url: URL) throws {
        let doc = try MenuDocument.read(from: url)
        try backup(Loc.t("Vor Import von „\(doc.name)“", "Before importing “\(doc.name)”"))
        config.restoreMenu(doc.categories)
    }

    func exportMenu(to url: URL) throws {
        try MenuDocument(name: url.deletingPathExtension().lastPathComponent, categories: config.categories).write(to: url)
    }

    func deleteVersion(_ version: MenuVersion) {
        try? versions.delete(version.id)
        reloadVersions()
    }

    // MARK: Inserting

    private let hud = HUD()

    /// The one way anything gets inserted (panel, quick search, plugin shortcuts): load into the selected track,
    /// count the insert, show a short message near the mouse if it fails.
    func insert(_ row: PanelRow) {
        if let action = row.action {
            run(action, usageKey: row.usageKey)
        } else {
            insert(uris: row.chain ?? [row.uri], usageKey: row.usageKey, styles: config.insertStyles(for: row, index: searchIndex),
                   track: row.track.map { ($0, row.title) })
        }
    }

    /// One plugin by its address; `place`: the ticks of the folder and category it is picked from.
    func insert(uri: String, usageKey: String, place: InsertStyle = InsertStyle()) {
        insert(uris: [uri], usageKey: usageKey, styles: [config.insertStyle(uri: uri, index: searchIndex).union(place)])
    }

    /// Live's process, for closing plugin windows (set by the app delegate).
    var livePID: () -> pid_t? = { nil }
    private var toldAboutFolding = false

    func run(_ action: LiveAction, usageKey: String) {
        let client = client, usage = usage, hud = hud
        Task { @MainActor in
            do {
                try await client.run(action)
                usage.record(usageKey)
            } catch BridgeError.notConnected {
                hud.show(Loc.t("Nicht mit Live verbunden", "Not connected to Live"))
            } catch BridgeError.remote(let code) where code == "unknown_cmd" {
                hud.show(Loc.t("Live-Script aktualisieren (Einstellungen → Verbindung)", "Update the Live script (Settings → Connection)"))
            } catch {
                hud.show(Loc.t("Aktion fehlgeschlagen", "Action failed"))
            }
        }
    }

    /// One plugin or a chain, where the settings say (end of chain / after the selected device,
    /// selected track / all selected tracks).
    /// `track`: creates this track (with this name) for them first.
    private func insert(uris: [String], usageKey: String, styles: [InsertStyle], track: (template: TrackTemplate, name: String)? = nil) {
        let client = client, usage = usage, hud = hud, options = config.insert
        let version = scriptVersion.flatMap { Int($0) } ?? 4, oldScript = version < 4
        let fold = styles.map(\.fold)
        let keepsClosed = styles.contains(where: \.keepClosed)
        let items = keepsClosed ? zip(uris, styles).map { NewWindows.Item(name: searchIndex.name(ofURI: $0), keepClosed: $1.keepClosed) } : []
        let pid = keepsClosed ? livePID() : nil
        Task { @MainActor in
            do {
                let watch = await Task.detached { pid.flatMap { WindowCloser.Watch(pid: $0) } }.value
                if let track {
                    try await client.newTrack(track.template, name: track.name, uris: uris, fold: fold)
                } else if oldScript, uris.count > 1 {
                    // Scripts before version 4 load one item per request: send a chain step by step.
                    for uri in uris { try await client.load(uris: [uri], options: options) }
                } else {
                    try await client.load(uris: uris, options: options, fold: fold)
                }
                usage.record(usageKey)
                if let watch {
                    Task.detached { await watch.closeNew(items, allTracks: track == nil && options.allSelectedTracks) }
                }
                if fold.contains(true), version < 9, !toldAboutFolding {
                    toldAboutFolding = true
                    hud.show(Loc.t("Zum Einklappen das Live-Script aktualisieren und Live neu starten (Einstellungen → Verbindung)",
                                   "To insert folded, update the Live script and restart Live (Settings → Connection)"))
                }
            } catch BridgeError.notConnected {
                hud.show(Loc.t("Nicht mit Live verbunden", "Not connected to Live"))
            } catch BridgeError.remote(let code) where code.hasPrefix("not_found") {
                hud.show(Loc.t("Plugin nicht gefunden", "Plugin not found"))
            } catch BridgeError.remote(let code) where track != nil && !code.hasPrefix("load_failed") {
                hud.show(Self.trackProblem(code))
            } catch {
                hud.show(Loc.t("Laden fehlgeschlagen", "Loading failed"))
            }
        }
    }

    private static func trackProblem(_ code: String) -> String {
        if code == "unknown_cmd" {
            return Loc.t("Für Spur-Vorlagen das Live-Script aktualisieren und Live neu starten (Einstellungen → Verbindung)",
                         "For track templates, update the Live script and restart Live (Settings → Connection)")
        }
        if code == "unknown_kind" { return Loc.t("Wähl in Live eine MIDI-, Audio- oder Return-Spur aus", "Select a MIDI, audio or return track in Live") }
        return Loc.t("Live konnte die Spur nicht anlegen", "Live couldn't create the track")
    }

    /// The track selected in Live; nil when it can't be read (a short message says why).
    func readSelectedTrack() async -> TrackReading? {
        do { return try await client.readTrack() } catch BridgeError.notConnected {
            hud.show(Loc.t("Nicht mit Live verbunden", "Not connected to Live"))
        } catch BridgeError.remote(let code) where code == "unknown_cmd" || code == "unknown_kind" {
            hud.show(Self.trackProblem(code))
        } catch {
            hud.show(Loc.t("Die Spur ließ sich nicht lesen", "The track couldn't be read"))
        }
        return nil
    }

    func showMessage(_ text: String) { hud.show(text) }

    /// Opens a set in the Live that is running. Live itself asks about unsaved changes.
    func open(_ set: LiveSet) {
        let live = livePID().flatMap { NSRunningApplication(processIdentifier: $0)?.bundleURL }
        let url = URL(fileURLWithPath: set.path)
        Task { @MainActor in
            // Off the main thread: a drive that went to sleep answers late.
            guard await Task.detached(operation: { FileManager.default.fileExists(atPath: url.path) }).value else {
                showMessage(Loc.t("Set nicht gefunden", "Set not found"))
                projects.refresh()
                return
            }
            guard let live else { return showMessage(Loc.t("Live läuft nicht", "Live isn't running")) }
            do { _ = try await NSWorkspace.shared.open([url], withApplicationAt: live, configuration: NSWorkspace.OpenConfiguration()) }
            catch { showMessage(Loc.t("Set konnte nicht geöffnet werden", "Couldn't open the set")) }
        }
    }

    /// The ↻ button: Live rescans its browser.
    func refreshCatalog() {
        Task {
            try? await catalog.refresh(rescan: true)
            refreshLivePresets(rescan: true)
        }
    }

    /// Live is reading its own presets for the list (runs beside everything else).
    @Published private(set) var isReadingLivePresets = false

    private func refreshLivePresets(rescan: Bool = false) {
        guard config.showLivePresets, isConnected, !isReadingLivePresets else { return }
        isReadingLivePresets = true
        Task {
            try? await catalog.refreshLivePresets(rescan: rescan)
            isReadingLivePresets = false
        }
    }

    /// The Live script in Live's User Library, as of the last `refreshScript`.
    @Published private(set) var scriptState = LiveScript.State.installed
    @Published private(set) var scriptLibrary = PresetImport.userLibraryURL

    /// Looks up where Live keeps its User Library and whether the script there is this app's.
    func refreshScript() {
        let library = ScriptInstaller.userLibrary
        let state = ScriptInstaller.state(in: library)
        if library != scriptLibrary { scriptLibrary = library }
        if state != scriptState { scriptState = state }
        let running = ScriptInstaller.isLiveRunning
        if running != liveRunning { liveRunning = running }
    }

    @Published private(set) var liveRunning = false

    /// Live still runs an older script than this app's, for example after an update until Live is restarted.
    var runsOldScript: Bool { isConnected && LiveScript.isOutdated(running: scriptVersion) }

    /// Something on the Connection page is left to do. Live simply not being open doesn't count.
    var connectionNeedsYou: Bool {
        !hasPermission || scriptState == .outdated || runsOldScript || (!isConnected && (scriptState == .missing || liveRunning))
    }

    /// Whether macOS lets the app notice clicks and keys, and whether it is listening.
    @Published var hasPermission = Permissions.isTrusted
    @Published var isListening = false
    /// Right-clicks since the app started (all, and those in Live). Shown until the panel has opened once.
    @Published var rightClicks = (all: 0, inLive: 0)
    /// Presses that arrived twice and were counted once.
    var duplicateClicks = 0

    func installScript() throws {
        refreshScript()
        defer { refreshScript() }
        try ScriptInstaller.install(into: scriptLibrary)
    }

    private func connectionChanged(_ connected: Bool) {
        isConnected = connected
        guard connected else { liveVersion = nil; capabilities = nil; scriptVersion = nil; trackType = nil; return }
        Task {
            let hello = try? await client.hello()
            liveVersion = hello?.liveVersion
            capabilities = hello?.capabilities
            scriptVersion = hello?.scriptVersion
            trackType = hello?.trackType
            try? await catalog.refresh()
            refreshLivePresets()
        }
    }
}
