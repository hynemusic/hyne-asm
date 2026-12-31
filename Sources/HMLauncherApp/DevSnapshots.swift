import AppKit
import SwiftUI
import HMLauncherCore

/// Developer aids (debug builds only): environment switches that preview a theme/page and save screenshots of the
/// windows for design reviews (`scripts/snapshot-settings.sh`). The installed app is built in release and has none.
enum Dev {
    static func env(_ key: String) -> String? {
        #if DEBUG
        return ProcessInfo.processInfo.environment[key]
        #else
        return nil
        #endif
    }

    /// Automated runs stay out of sight: no Dock icon (the Dock keeps it as a dead one when the run is killed), no focus,
    /// invisible windows, no menu bar icon.
    static let quiet = env("HM_BENCH") != nil || env("HM_SNAPSHOT") != nil || env("HM_ONBOARDING_SNAPSHOT") != nil
        || env("HM_SNAPSHOT_PANEL") != nil || env("HM_SNAPSHOT_KNOWN") != nil || env("HM_SNAPSHOT_LOCATIONS") != nil
        || env("HM_SNAPSHOT_COLORPICKER") != nil || env("HM_SNAPSHOT_CHAIN") != nil || env("HM_SNAPSHOT_SHARED") != nil

    /// Shows a window of the app and puts the app into the Dock while it is open.
    @MainActor static func present(_ window: NSWindow?) {
        if quiet {
            window?.alphaValue = 0
            window?.ignoresMouseEvents = true
            window?.orderFrontRegardless()
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

#if DEBUG
extension AppDelegate {
    func runDevSnapshots() {
        // Developer aid: HM_SNAPSHOT=<file.png> opens settings and saves a picture of the window, then quits.
        if let path = Dev.env("HM_SNAPSHOT") {
            settings.show()
            settings.resize(height: Dev.env("HM_SETTINGS_HEIGHT").flatMap(Double.init)) // taller than the screen: a whole page at once
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.settings.snapshot(to: URL(fileURLWithPath: path))
                NSApp.terminate(nil)
            }
        }
        // Developer aid: HM_SNAPSHOT_MENU=<path without .png> + HM_MENU_ROW=<n> saves the right-click menu of the Library's nth row, then quits.
        if let path = Dev.env("HM_SNAPSHOT_MENU") {
            settings.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { RowMenuView.snapshotMenu(row: Dev.env("HM_MENU_ROW").flatMap { Int($0) } ?? 0, to: path) }
        }
        // Developer aid: HM_ONBOARDING_STEP=<0-4> + HM_ONBOARDING_SNAPSHOT=<file.png> saves that welcome step, then quits.
        if let raw = Dev.env("HM_ONBOARDING_STEP"), let step = OnboardingStep(rawValue: Int(raw) ?? 0),
           let path = Dev.env("HM_ONBOARDING_SNAPSHOT") {
            onboarding.show(step: step)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.onboarding.snapshot(to: URL(fileURLWithPath: path))
                NSApp.terminate(nil)
            }
        }
        // Developer aid: HM_SNAPSHOT_LOCATIONS=<file.png> saves the library-locations popover, then quits.
        if let path = Dev.env("HM_SNAPSHOT_LOCATIONS") {
            let host = NSHostingView(rootView: LibraryLocationsPopover(liveVersion: nil, onReload: {})
                .background(DS.surface).themedColorScheme().foregroundColor(DS.textPrimary))
            host.frame.size = host.fittingSize
            let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.center()
            w.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                NSApp.terminate(nil)
            }
        }
        // Developer aid: HM_SNAPSHOT_COLORPICKER=<file.png> saves the colour picker, then quits.
        if let path = Dev.env("HM_SNAPSHOT_COLORPICKER") {
            let host = NSHostingView(rootView: SimpleColorPicker(initial: "#3CABF7", recent: ["#FF0000", "#FFB901", "#3CABF7", "#22C55E", "#A855F7", "#333333"],
                                                                 onChange: { _ in }, onDone: {})
                .themedColorScheme().foregroundColor(DS.textPrimary))
            host.frame.size = host.fittingSize
            let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.center()
            w.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                NSApp.terminate(nil)
            }
        }
        /// Shows the view in a hidden window, saves its picture and quits.
        func save<V: View>(_ view: V, to path: String) {
            let host = NSHostingView(rootView: view)
            host.frame.size = host.fittingSize
            let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.center()
            w.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                NSApp.terminate(nil)
            }
        }
        // Developer aid: HM_SNAPSHOT_CHAIN=<file.png> saves the chain editor with the menu's first chain, then quits.
        // HM_CHAIN_TRACK=1: with the first track template.
        if let path = Dev.env("HM_SNAPSHOT_CHAIN"),
           let chain = model.config.categories.flatMap(\.entries).first(where: { $0.chain != nil && ($0.track != nil) == (Dev.env("HM_CHAIN_TRACK") != nil) }) {
            let model: AppModel = model
            save(ChainBuilderSheet(
                items: [], name: chain.title, steps: chain.chain ?? [], styles: chain.chainStyles ?? [], track: chain.track, onRead: { nil },
                ownStyle: { model.config.insertStyle(uri: $0.uri, index: model.searchIndex) }, onSave: { _, _, _ in }, onCancel: {}), to: path)
        }
        // Developer aid: HM_SNAPSHOT_SHARED=<file.png> saves the preview of the menu in HM_SHARED_LINK, then quits.
        if let path = Dev.env("HM_SNAPSHOT_SHARED"), let menu = try? MenuLink.read(Dev.env("HM_SHARED_LINK") ?? "") {
            model.catalog.loadCache()
            save(SharedMenuSheet(model: model, catalog: model.catalog, menu: menu, onDone: {}), to: path)
        }
        // Developer aid: HM_SNAPSHOT_KNOWN=<dir> saves the shortcut overview (plain and with a hovered shortcut), then quits.
        if let dir = Dev.env("HM_SNAPSHOT_KNOWN") {
            let out = URL(fileURLWithPath: dir)
            func render(_ name: String, hover: String?, then: @escaping () -> Void) {
                KnownShortcutsSheet.debugHover = hover
                let host = NSHostingView(rootView: KnownShortcutsSheet(config: model.config) {})
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 580), styleMask: [.borderless], backing: .buffered, defer: false)
                w.contentView = host
                w.center()
                w.orderFrontRegardless()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                        host.cacheDisplay(in: host.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name))
                    }
                    w.orderOut(nil)
                    then()
                }
            }
            let duplicate = KnownShortcuts.live.first { $0.title == Loc.t("Duplizieren", "Duplicate") }?.id
            render("known.png", hover: nil) { render("known-hover.png", hover: duplicate) { NSApp.terminate(nil) } }
        }
        // Developer aid: HM_SNAPSHOT_PANEL=<dir> saves the panel (plain, typed filter) and the quick search, then quits.
        if let dir = Dev.env("HM_SNAPSHOT_PANEL") {
            let out = URL(fileURLWithPath: dir)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                let screen = NSScreen.main?.visibleFrame ?? .zero
                self.panel.show(at: CGPoint(x: screen.midX - PanelView.width / 2, y: screen.maxY - 80))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.panel.snapshot(to: out.appendingPathComponent("panel.png"))
                    for _ in 0..<3 { _ = self.panel.handle(.right) } // a shorter category: height must stay
                    self.panel.snapshot(to: out.appendingPathComponent("panel-short-tab.png"))
                    // Opened fresh on the short category: one column wide.
                    self.panel.hide()
                    self.panel.show(at: CGPoint(x: screen.midX - PanelView.width / 2, y: screen.maxY - 80))
                    self.panel.snapshot(to: out.appendingPathComponent("panel-short-fresh.png"))
                    _ = self.panel.handle(.right); _ = self.panel.handle(.right) // back towards Favorites
                    for ch in "re" { _ = self.panel.handle(.character(ch)) }
                    _ = self.panel.handle(.down); _ = self.panel.handle(.down) // a highlighted (lit) entry
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        self.panel.snapshot(to: out.appendingPathComponent("panel-filter.png"))
                        for _ in 0..<9 { _ = self.panel.handle(.down) } // highlight on page 2: the page turns
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            self.panel.snapshot(to: out.appendingPathComponent("panel-page2.png"))
                            self.panel.hide()
                            self.quickSearch.show()
                            for ch in "pro" { _ = self.quickSearch.handle(.character(ch)) }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                self.quickSearch.snapshot(to: out.appendingPathComponent("quicksearch.png"))
                                // By manufacturer, with the text cursor between the two words.
                                for _ in 0..<3 { _ = self.quickSearch.handle(.backspace) }
                                for ch in "fabfilter pro" { _ = self.quickSearch.handle(.character(ch)) }
                                _ = self.quickSearch.handle(.wordLeft)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    self.quickSearch.snapshot(to: out.appendingPathComponent("quicksearch-cursor.png"))
                                    self.quickSearch.show()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                        self.quickSearch.snapshot(to: out.appendingPathComponent("quicksearch-empty.png"))
                                        self.quickSearch.show(.projects)
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                            self.quickSearch.snapshot(to: out.appendingPathComponent("projects.png"))
                                            for ch in "zzz" { _ = self.quickSearch.handle(.character(ch)) }
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                                self.quickSearch.snapshot(to: out.appendingPathComponent("projects-none.png"))
                                                self.model.config.projectSettings.folders = []
                                                self.quickSearch.show(.projects)
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                                    self.quickSearch.snapshot(to: out.appendingPathComponent("projects-nofolder.png"))
                                                    NSApp.terminate(nil)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

    }
}
#endif
