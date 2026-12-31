import AppKit
import SwiftUI
import HMLauncherCore

/// Card on the Profiles page: share the menu as a link, open one from somebody else.
struct ShareMenuCard: View {
    let model: AppModel
    @State private var result: (text: String, warning: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.m) {
                Image(systemName: "link").font(.system(size: 14)).foregroundColor(.accent).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Loc.t("Menü per Link teilen", "Share the Menu by Link")).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                    Text(Loc.t("Das Menü steckt im Link, nichts wird hochgeladen. Eine einzelne Kategorie: Rechtsklick auf sie in der Bibliothek.",
                               "The menu is inside the link, nothing is uploaded. For a single category, right-click it in the Library."))
                        .font(DS.Font.caption).foregroundColor(DS.textTertiary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(Loc.t("Kopierten Link öffnen", "Open Copied Link")) { open() }
                Button(Loc.t("Link kopieren", "Copy Link")) { result = model.copyMenuLink(name: model.config.activeProfile.name, categories: model.config.categories) }
                    .buttonStyle(.borderedProminent).tint(.brandBlue)
            }
            if let result {
                if result.warning { SettingsWarning(result.text) } else {
                    Label(result.text, systemImage: "checkmark.circle.fill").font(DS.Font.caption).foregroundColor(DS.success)
                }
            }
        }
        .dsCard(padding: DS.Space.m)
    }

    private func open() {
        result = nil
        if !model.openSharedMenu(NSPasteboard.general.string(forType: .string) ?? "") {
            result = (Loc.t("In der Zwischenablage ist kein HYNE-ASM-Menülink. Kopier den Link ganz und versuch es noch einmal.",
                            "There is no HYNE ASM menu link on the clipboard. Copy the whole link and try again."), true)
        }
    }
}

extension AppModel {
    /// Puts a link to these categories on the clipboard and says how it went.
    @discardableResult
    func copyMenuLink(name: String, categories: [HMLauncherCore.Category]) -> (text: String, warning: Bool) {
        let link = MenuLink.url(name: name, categories: categories).absoluteString
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        guard link.count > MenuLink.comfortableLength else { return (Loc.t("Link kopiert.", "Link copied."), false) }
        return (Loc.t("Link kopiert. Er hat \(Loc.number(link.count)) Zeichen, Discord schneidet ihn ab. Schick lieber eine Kategorie oder die Datei aus „Exportieren …“.",
                      "Link copied. It has \(Loc.number(link.count)) characters, and Discord cuts it off. Better send one category, or the file from “Export …”."), true)
    }

    /// Shows the preview of a shared menu; false when the text isn't a link to one.
    @discardableResult
    func openSharedMenu(_ text: String) -> Bool {
        guard let menu = try? MenuLink.read(text) else { return false }
        sharedMenu = SharedMenuPreview(menu: menu)
        return true
    }

    /// The own menu is saved as a version first.
    func take(_ menu: SharedMenu, replace: Bool) throws {
        try saveVersion(name: Loc.t("Vor geteiltem Menü „\(menu.name)“", "Before shared menu “\(menu.name)”"), automatic: true)
        if replace { config.replaceMenu(with: menu, in: catalog.index) } else { config.add(menu, in: catalog.index) }
    }
}

struct SharedMenuPreview: Identifiable {
    let id = UUID()
    let menu: SharedMenu
}

/// What is in a shared menu, before anything changes.
struct SharedMenuSheet: View {
    @ObservedObject var model: AppModel
    @ObservedObject var catalog: PluginCatalog
    let menu: SharedMenu
    let onDone: () -> Void
    @State private var confirmReplace = false

    private var knowsPlugins: Bool { !catalog.items.isEmpty }
    /// One category alone isn't a whole menu.
    private var canReplace: Bool { menu.categories.count > 1 || menu.categories.first?.isFavorites == true }

    var body: some View {
        let missing = knowsPlugins ? menu.missing(in: catalog.index) : []
        VStack(alignment: .leading, spacing: DS.Space.l) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(menu.name.isEmpty ? Loc.t("Geteiltes Menü", "Shared Menu") : Loc.t("Geteiltes Menü „\(menu.name)“", "Shared Menu “\(menu.name)”"))
                    .font(DS.Font.title).foregroundColor(DS.textPrimary).lineLimit(2)
                summary(missing)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    ForEach(menu.categories) { category in
                        VStack(alignment: .leading, spacing: 2) {
                            Label(category.name, systemImage: category.isFavorites ? "star.fill" : "folder")
                                .font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                            ForEach(category.entries) { e in
                                row(e, indent: 0)
                                ForEach(e.children ?? []) { row($0, indent: 1) }
                            }
                        }
                    }
                }
                .padding(DS.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 340)
            .plate(lit: false, radius: DS.Radius.l, filled: true)
            SettingsCaption(Loc.t("Fehlende Plugins bleiben ausgegraut im Menü und gehen, sobald du sie installierst. Dein jetziges Menü wird vorher gesichert.",
                                  "Missing plugins stay in the menu greyed out and work once you install them. Your current menu is saved first."))
            HStack {
                Button(Loc.t("Abbrechen", "Cancel"), action: onDone).keyboardShortcut(.cancelAction)
                Spacer()
                if canReplace { Button(Loc.t("Mein Menü ersetzen …", "Replace My Menu …")) { confirmReplace = true } }
                Button(Loc.t("Zu meinem Menü hinzufügen", "Add to My Menu")) { take(replace: false) }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(.brandBlue)
            }
        }
        .padding(DS.Space.xl)
        .frame(width: 520)
        .background(DS.canvas)
        .themedColorScheme()
        .confirmationDialog(Loc.t("Dein Menü ersetzen?", "Replace your menu?"), isPresented: $confirmReplace) {
            Button(Loc.t("Ersetzen", "Replace"), role: .destructive) { take(replace: true) }
        } message: {
            Text(Loc.t("Das aktive Profil bekommt dieses Menü. Dein jetziges wird unter „Gesicherte Versionen“ abgelegt.",
                       "The active profile gets this menu. Your current one is kept under “Saved versions”."))
        }
    }

    @ViewBuilder private func summary(_ missing: [String]) -> some View {
        if !knowsPlugins {
            SettingsCaption(Loc.t("Öffne Live, dann siehst du hier, welche Plugins dir fehlen.", "Open Live to see here which plugins you don't have."))
        } else if missing.isEmpty {
            Label(Loc.t("Du hast alles, was darin ist.", "You have everything in it."), systemImage: "checkmark.circle.fill").font(DS.Font.secondary).foregroundColor(DS.success)
        } else {
            Label(missing.count == 1 ? Loc.t("Eins davon fehlt dir.", "You don't have one of them.") : Loc.t("\(missing.count) davon fehlen dir.", "You don't have \(missing.count) of them."),
                  systemImage: "exclamationmark.triangle.fill").font(DS.Font.secondary).foregroundColor(DS.warning)
        }
    }

    private func row(_ e: Entry, indent: Int) -> some View {
        let missing = knowsPlugins && SharedMenu.isMissing(e, in: catalog.index)
        return HStack(spacing: DS.Space.s) {
            if e.isSeparator {
                Rectangle().fill(DS.hairline).frame(height: 1)
                if !e.title.isEmpty { Text(e.title).font(DS.Font.caption).foregroundColor(DS.textTertiary); Rectangle().fill(DS.hairline).frame(height: 1) }
            } else {
                Image.icon(IconCatalog.symbolName(for: e.iconID), size: 12).font(.system(size: 11)).foregroundColor(Color(label: e.colorID) ?? DS.textSecondary).frame(width: 18)
                Text(e.title).font(DS.Font.body).foregroundColor(missing ? DS.textTertiary : DS.textPrimary).lineLimit(1)
                Spacer()
                if missing { Text(Loc.t("fehlt", "missing")).font(DS.Font.caption).foregroundColor(DS.warning) }
            }
        }
        .frame(height: 22)
        .padding(.leading, DS.Space.m + CGFloat(indent) * 18)
    }

    private func take(replace: Bool) {
        do { try model.take(menu, replace: replace) } catch { showError(error); return }
        onDone()
        model.settingsRequest = .page(.library)
    }
}
