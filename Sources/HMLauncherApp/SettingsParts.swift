import SwiftUI
import HMLauncherCore

/// Where the settings window should go.
enum SettingsTarget: Equatable {
    case page(SettingsPage)
    /// Opens the setting's page, scrolls to it and lights it up.
    case setting(SettingID)
    case lesImport
}

/// The setting that is lit up right now, and the hint for settings that only exist in a right-click menu.
@MainActor
final class SettingsFocus: ObservableObject {
    static let shared = SettingsFocus()
    @Published private(set) var id: SettingID?
    @Published var hint: SettingInfo?
    private var fade: Task<Void, Never>?

    func light(_ setting: SettingID) {
        fade?.cancel()
        id = nil   // the same setting again scrolls and lights up again
        fade = Task {
            try? await Task.sleep(nanoseconds: 80_000_000) // the page has to be there first
            guard !Task.isCancelled else { return }
            id = setting
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled, Dev.env("HM_SETTINGS_SETTING") == nil else { return }
            id = nil
        }
    }
}

private struct SettingMarker: ViewModifier {
    let id: SettingID
    @ObservedObject private var focus = SettingsFocus.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ id: SettingID) { self.id = id }

    func body(content: Content) -> some View {
        let lit = focus.id == id
        content
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m).fill(Color.accent.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(Color.accent, lineWidth: 1.5))
                    .padding(-6)
                    .opacity(lit ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: lit ? 0.15 : 0.5), value: lit)
                    .allowsHitTesting(false)
            }
            .id(id)
    }
}

extension View {
    /// The place the settings search jumps to for `id`.
    @ViewBuilder func setting(_ id: SettingID?) -> some View {
        if let id { modifier(SettingMarker(id)) } else { self }
    }
}

/// Scrolls to the setting the search opened. For a page's scroll view.
struct SettingScroller<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @ObservedObject private var focus = SettingsFocus.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            content().onChange(of: focus.id) { id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

// MARK: - Cards and rows

/// A titled card on a settings page.
struct SettingsCard<Content: View>: View {
    let title: String
    let symbol: String
    var setting: SettingID?
    @ViewBuilder var content: () -> Content

    init(_ title: String, symbol: String, setting: SettingID? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.symbol = symbol; self.setting = setting; self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Label { Text(title).font(DS.Font.sectionTitle).foregroundColor(DS.textPrimary) } icon: { Image(systemName: symbol).foregroundColor(.accent) }
            VStack(alignment: .leading, spacing: DS.Space.m) { content() }
                .padding(DS.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .plate(lit: false, radius: DS.Radius.l, filled: true)
        }
        .setting(setting)
    }
}

/// Title and explanation on the left, the control on the right edge.
struct SettingsRow<Trailing: View>: View {
    let title: String
    let detail: String?
    let setting: SettingID?
    @ViewBuilder let trailing: () -> Trailing

    init(_ title: String, _ detail: String?, setting: SettingID? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title; self.detail = detail; self.setting = setting; self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: DS.Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                if let detail { SettingsCaption(detail) }
            }
            Spacer(minLength: DS.Space.m)
            trailing()
        }
        .setting(setting)
    }
}

/// A row with a switch; all switches of a page line up on the right.
struct SettingsSwitch: View {
    let title: String
    let detail: String?
    let setting: SettingID?
    @Binding var isOn: Bool

    init(_ title: String, _ detail: String?, isOn: Binding<Bool>, setting: SettingID? = nil) {
        self.title = title; self.detail = detail; self.setting = setting; _isOn = isOn
    }

    var body: some View {
        SettingsRow(title, detail, setting: setting) {
            Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
        }
    }
}

struct SettingsDivider: View {
    var body: some View { Rectangle().fill(DS.hairline).frame(height: 1) }
}

struct SettingsCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(DS.Font.caption).foregroundColor(DS.textTertiary).fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsWarning: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(DS.Font.caption).foregroundColor(DS.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Shortcuts

/// A titled card of shortcut rows with a button in its header ("Restore Defaults").
struct ShortcutSection<Content: View>: View {
    let title: String
    let symbol: String
    let note: String
    var resetTitle = Loc.t("Standard wiederherstellen", "Restore Defaults")
    var setting: SettingID?
    let reset: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Label { Text(title).font(DS.Font.sectionTitle).foregroundColor(DS.textPrimary) }
                    icon: { Image(systemName: symbol).foregroundColor(.accent) }
                Spacer()
                Button(resetTitle, action: reset)
                    .buttonStyle(.borderless).font(DS.Font.caption).foregroundColor(DS.textSecondary)
            }
            SettingsCaption(note)
            VStack(spacing: 0) { content() }
                .plate(lit: false, radius: DS.Radius.l, filled: true)
                .padding(.top, DS.Space.xs)
        }
        .setting(setting)
    }
}

struct ShortcutDivider: View {
    var body: some View { Rectangle().fill(DS.hairline).frame(height: 1).padding(.leading, DS.Space.l) }
}

/// One action with its key combinations: change, remove, add.
struct KeysRow: View {
    let label: String
    let config: LauncherConfig
    @Binding var combos: [KeyCombo]
    var maxCount = 2
    var requireModifier = true
    var allowFunctionKeys = false
    var setting: SettingID?
    /// Explains the action, below it.
    var note: String?
    var noteIsWarning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            keys
            if let note {
                Text(note).font(DS.Font.caption).foregroundColor(noteIsWarning ? DS.warning : DS.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, DS.Space.l).padding(.bottom, DS.Space.m)
            }
        }
        .setting(setting)
    }

    private var keys: some View {
        let clashes = requireModifier ? combos.flatMap { c in
            KnownShortcuts.conflicts(with: c, keyCode: KeyboardLayout.keyCode(for:)).map { "\(KeyNames.describe(c)) – \($0.app == .live ? "Ableton Live" : "macOS"): \($0.title)" }
        } : []
        return HStack(spacing: DS.Space.s) {
            Text(label).font(DS.Font.body).foregroundColor(DS.textPrimary)
            if !clashes.isEmpty {
                ConflictBadge(title: Loc.t("Auch belegt", "Also used"), lines: clashes)
            }
            Spacer(minLength: DS.Space.l)
            if combos.isEmpty {
                Text(Loc.t("aus", "off")).font(DS.Font.caption).foregroundColor(DS.textTertiary)
            }
            ForEach(Array(combos.enumerated()), id: \.offset) { i, combo in
                KeyRecorder(combo: combo, requireModifier: requireModifier, allowFunctionKeys: allowFunctionKeys,
                            onChange: { new in
                                guard new == combo || !requireModifier || KeyboardLayout.confirm(new, config: config) else { return }
                                combos[i] = new
                            },
                            onRemove: { combos.remove(at: i) })
            }
            if combos.count < maxCount {
                KeyRecorder(combo: nil, requireModifier: requireModifier, allowFunctionKeys: allowFunctionKeys,
                            onChange: { new in
                                guard !requireModifier || KeyboardLayout.confirm(new, config: config) else { return }
                                combos.append(new)
                            }, onRemove: nil)
            }
        }
        .padding(.horizontal, DS.Space.l)
        .frame(height: 48)
    }
}
