import SwiftUI
import HMLauncherCore

/// The part of the chain editor that makes the chain a track template: kind of track, colour, sends.
struct TrackTemplateFields: View {
    @Binding var track: TrackTemplate
    /// Colour read from Live that isn't in the row of swatches.
    private var colors: [Int] { (track.color.map { TrackTemplate.colors.contains($0) ? [] : [$0] } ?? []) + TrackTemplate.colors }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Picker(Loc.t("Art", "Kind"), selection: $track.kind) {
                ForEach(TrackTemplate.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            HStack(spacing: 2) {
                Text(Loc.t("Spurfarbe", "Track color")).font(DS.Font.body).foregroundColor(DS.textSecondary).fixedSize()
                Spacer()
                swatch(nil)
                ForEach(colors, id: \.self) { swatch($0) }
            }
            if track.kind != .return { sends }
        }
    }

    private func swatch(_ color: Int?) -> some View {
        Button { track.color = color } label: {
            ZStack {
                if let color { Circle().fill(Color(rgb: color)) } else {
                    Circle().strokeBorder(DS.textTertiary)
                    Rectangle().fill(DS.textTertiary).frame(width: 1, height: 14).rotationEffect(.degrees(45))
                }
            }
            .frame(width: 16, height: 16)
            .padding(2)
            .overlay(Circle().strokeBorder(track.color == color ? Color.accent : .clear, lineWidth: 2).padding(-1))
        }
        .buttonStyle(.plain)
        .help(color == nil ? Loc.t("Farbe, die Live wählt", "The color Live picks") : "")
        .accessibilityLabel(color.map { String(format: "#%06X", $0) } ?? Loc.t("Farbe, die Live wählt", "The color Live picks"))
        .accessibilityAddTraits(track.color == color ? .isSelected : [])
    }

    private var sends: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack {
                Text("Sends").font(DS.Font.body).foregroundColor(DS.textSecondary)
                Spacer()
                Button { track.sends.append(TrackSend(name: "", level: 0.5)) } label: { Label(Loc.t("Send hinzufügen", "Add Send"), systemImage: "plus") }
                    .controlSize(.small)
            }
            ForEach(track.sends.indices, id: \.self) { i in
                HStack(spacing: DS.Space.s) {
                    TextField(Loc.t("Name der Return-Spur, z. B. Reverb", "Name of the return track, e.g. Reverb"), text: $track.sends[safe: i].name)
                        .textFieldStyle(.roundedBorder)
                    Slider(value: $track.sends[safe: i].level, in: 0...1).frame(width: 130)
                    Text("\(Int((track.sends[i].level * 100).rounded())) %").font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textTertiary).frame(width: 40, alignment: .trailing)
                    IconButton(symbol: "xmark", help: Loc.t("Entfernen", "Remove")) { if track.sends.indices.contains(i) { track.sends.remove(at: i) } }
                }
            }
            if !track.sends.isEmpty {
                SettingsCaption(Loc.t("Gesucht wird die Return-Spur mit diesem Namen. Fehlt sie im Set, bleibt der Send zu.",
                                      "Looks for the return track with this name. If a set doesn't have it, the send stays closed."))
            }
        }
    }
}

private extension Array where Element == TrackSend {
    /// SwiftUI still asks for a removed row once.
    subscript(safe i: Int) -> TrackSend {
        get { indices.contains(i) ? self[i] : TrackSend(name: "", level: 0) }
        set { if indices.contains(i) { self[i] = newValue } }
    }
}

extension Color {
    /// Red, green and blue as one number, like Live has it.
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
