import AppKit
import Combine
import HMLauncherCore

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var localized: [(NSMenuItem, () -> String)] = []
    var onOpenSettings: (() -> Void)?
    var onShowIntroduction: (() -> Void)?

    init(model: AppModel) {
        self.model = model
        super.init()
        statusItem.button?.image = Self.doubleKeyIcon()
        if Dev.quiet { NSStatusBar.system.removeStatusItem(statusItem) }
        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        profilesItem.submenu = NSMenu()
        menu.addItem(profilesItem)
        menu.addItem(.separator())
        menu.addItem(updateItem)
        menu.addItem(item({ Loc.t("Einstellungen …", "Settings …") }, #selector(openSettings), ","))
        menu.addItem(item({ Loc.t("Ausgewählte Spur als Vorlage sichern …", "Save Selected Track as Template …") }, #selector(saveTrack)))
        menu.addItem(item({ Loc.t("Live-Script installieren …", "Install Live Script …") }, #selector(installScript)))
        menu.addItem(item({ Loc.t("Plugin-Liste neu laden", "Reload Plugin List") }, #selector(reload)))
        menu.addItem(item({ Loc.t("Einführung zeigen …", "Show Introduction …") }, #selector(showIntroduction)))
        menu.addItem(.separator())
        menu.addItem(item({ Loc.t("HYNE ASM beenden", "Quit HYNE ASM") }, #selector(quit), "q"))
        statusItem.menu = menu
    }

    /// The ASM "Double Key" logo as a menu-bar template image (docs/logo/final): two offset rounded
    /// squares, overlap knocked out. Drawn as vectors so it is sharp at every scale and follows
    /// the menu bar's light/dark appearance. Geometry from the 256-unit logo canvas.
    static func doubleKeyIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            let s: CGFloat = 16 / 184          // logo spans 36…220 on its 256 canvas → 16 pt
            let o: CGFloat = 1 - 36 * s        // 1 pt margin
            func key(_ x: CGFloat, _ y: CGFloat) -> NSRect {
                NSRect(x: o + x * s, y: o + y * s, width: 128 * s, height: 128 * s)
            }
            let path = NSBezierPath()
            path.windingRule = .evenOdd
            path.append(NSBezierPath(roundedRect: key(36, 36), xRadius: 28 * s, yRadius: 28 * s))
            path.append(NSBezierPath(roundedRect: key(92, 92), xRadius: 28 * s, yRadius: 28 * s))
            NSColor.black.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "HYNE ASM"
        return image
    }

    private lazy var updateItem = item({ [weak self] in
        let version = self?.model.updater.update?.version ?? ""
        return Loc.t("Update auf \(version) …", "Update to \(version) …")
    }, #selector(showUpdate))
    private let profilesItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    func menuNeedsUpdate(_ menu: NSMenu) {
        for (item, title) in localized { item.title = title() }
        updateItem.isHidden = model.updater.update == nil
        // Profiles: the active one ticked; choosing another switches the menu.
        profilesItem.title = Loc.t("Profil: ", "Profile: ") + model.config.activeProfile.name
        profilesItem.submenu?.removeAllItems()
        for profile in model.config.profiles {
            let i = NSMenuItem(title: profile.name, action: #selector(switchProfile(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = profile.id
            i.state = profile.id == model.config.activeProfileID ? .on : .off
            profilesItem.submenu?.addItem(i)
        }
        if !model.hasPermission {
            statusLine.title = Loc.t("Klicks in Live nicht erlaubt: Einstellungen → Verbindung", "Clicks in Live not allowed: Settings → Connection")
        } else if model.isConnected {
            statusLine.title = Loc.t("Verbunden mit Live", "Connected to Live") + " \(model.liveVersion ?? "") · \(model.catalog.items.count) Plugins"
        } else {
            statusLine.title = Loc.t("Nicht mit Live verbunden", "Not connected to Live")
        }
    }

    @objc private func switchProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        model.config.switchProfile(to: id)
    }

    private func item(_ title: @escaping () -> String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title(), action: action, keyEquivalent: key)
        i.target = self
        localized.append((i, title))
        return i
    }

    @objc private func openSettings() { onOpenSettings?() }
    @objc private func showUpdate() { model.settingsRequest = .setting(.updates); onOpenSettings?() }
    @objc private func saveTrack() {
        Task { @MainActor in
            guard let reading = await model.readSelectedTrack() else { return }
            model.trackReading = reading
            onOpenSettings?()
        }
    }
    @objc private func showIntroduction() { onShowIntroduction?() }
    @objc private func reload() { model.refreshCatalog() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func installScript() {
        let alert = NSAlert()
        do {
            try model.installScript()
            alert.messageText = Loc.t("Live-Script installiert", "Live script installed")
            alert.informativeText = Loc.t("""
            1. Live neu starten.
            2. Live → Einstellungen → Link/Tempo/MIDI.
            3. In einer freien Zeile unter „Control Surface“ „ASMbridge“ wählen, Input und Output auf „None“.

            Installiert in: \(model.scriptLibrary.path)
            """, """
            1. Restart Live.
            2. Live → Settings → Link/Tempo/MIDI.
            3. In a free row under “Control Surface” choose “ASMbridge”, Input and Output “None”.

            Installed in: \(model.scriptLibrary.path)
            """)
        } catch {
            alert.messageText = Loc.t("Installation fehlgeschlagen", "Installation failed")
            alert.informativeText = error.localizedDescription
        }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
