import SwiftUI
import HMLauncherCore

extension InsertStyle {
    static var foldTitle: String { Loc.t("Eingeklappt einfügen", "Insert Folded") }
    static var closedTitle: String { Loc.t("Plugin-Fenster geschlossen halten", "Keep Plugin Window Closed") }
    static let foldSymbol = "rectangle.compress.vertical"
    static let closedSymbol = "xmark.rectangle"
}

/// The two ticks in a right-click menu, for one or several entries.
struct InsertStyleMenu: View {
    @Binding var config: LauncherConfig
    let targets: [StyleTarget]

    var body: some View {
        if !targets.isEmpty {
            Toggle(InsertStyle.foldTitle, isOn: binding(\.fold))
            if targets.contains(where: \.hasWindow) { Toggle(InsertStyle.closedTitle, isOn: binding(\.keepClosed)) }
        }
    }

    private func binding(_ tick: WritableKeyPath<InsertStyle, Bool>) -> Binding<Bool> {
        Binding(get: { config.hasInsertStyle(tick, targets) }, set: { config.setInsertStyle(tick, $0, for: targets) })
    }
}

/// Shows in the settings that something is inserted folded / with its window closed.
struct InsertStyleMark: View {
    let style: InsertStyle

    var body: some View {
        if !style.isEmpty {
            HStack(spacing: 3) {
                if style.fold { Image(systemName: InsertStyle.foldSymbol).help(Loc.t("Wird eingeklappt eingefügt", "Inserted folded")) }
                if style.keepClosed { Image(systemName: InsertStyle.closedSymbol).help(Loc.t("Plugin-Fenster bleibt geschlossen", "Plugin window stays closed")) }
            }
            .font(.system(size: 9.5, weight: .medium))
            .accessibilityElement(children: .combine)
        }
    }
}

/// The two ticks of a chain step. Locked where the plugin itself already has the tick.
struct ChainStepTicks: View {
    @Binding var style: InsertStyle
    let own: InsertStyle
    let hasWindow: Bool

    var body: some View {
        HStack(spacing: 0) {
            tick(InsertStyle.foldSymbol, InsertStyle.foldTitle, \.fold)
            // Keeps its place, so the buttons of all steps line up.
            tick(InsertStyle.closedSymbol, InsertStyle.closedTitle, \.keepClosed).opacity(hasWindow ? 1 : 0).disabled(!hasWindow)
        }
    }

    private func tick(_ symbol: String, _ title: String, _ key: WritableKeyPath<InsertStyle, Bool>) -> some View {
        let locked = own[keyPath: key], on = locked || style[keyPath: key]
        return Button { style[keyPath: key].toggle() } label: {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                .foregroundColor(on ? .accent : DS.textTertiary)
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: DS.Radius.s).fill(on ? Color.accent.opacity(0.16) : .clear))
                .opacity(locked ? 0.55 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .tooltip(locked ? title + Loc.t(" (schon beim Plugin gesetzt)", " (already set for the plugin)") : title)
        .accessibilityLabel(title)
        .accessibilityValue(on ? Loc.t("an", "on") : Loc.t("aus", "off"))
    }
}
