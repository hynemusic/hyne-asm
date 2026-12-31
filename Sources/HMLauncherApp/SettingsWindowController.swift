import AppKit
import SwiftUI
import Combine
import HMLauncherCore

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?
    private var titleUpdates: AnyCancellable?

    init(model: AppModel) { self.model = model }

    func show() {
        model.refreshScript()
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(model: model, catalog: model.catalog))
            // The window keeps its own size; otherwise it grows/shrinks with each page's preferred size.
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.title = Self.title
            titleUpdates = model.$config.sink { [weak w] _ in DispatchQueue.main.async { w?.title = Self.title } }
            w.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
            // The sidebar reaches up behind the traffic lights, like System Settings.
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.contentMinSize = NSSize(width: 1000, height: 560)
            w.setContentSize(NSSize(width: 1320, height: 820))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("HYNE ASM Settings")   // remembers the size you drag it to
            window = w
        }
        Dev.present(window)
    }

    /// Developer aid for pictures.
    func resize(height: Double?) {
        guard let height, let window else { return }
        window.styleMask = .borderless
        window.setFrame(NSRect(x: 0, y: 0, width: Dev.env("HM_SETTINGS_WIDTH").flatMap(Double.init) ?? 1320, height: height), display: true)
    }

    func snapshot(to url: URL) {
        guard let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    static var title: String { "HYNE ASM – " + Loc.t("Einstellungen", "Settings") }

    /// Back to a menu-bar-only app, unless another window (the welcome window) is still open.
    func windowWillClose(_ notification: Notification) {
        if NSApp.windows.filter({ $0.isVisible && $0 !== window && $0.styleMask.contains(.titled) }).isEmpty {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
