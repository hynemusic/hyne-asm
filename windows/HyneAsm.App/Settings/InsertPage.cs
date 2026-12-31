using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Page "Insert &amp; Windows" (like the Mac's): where inserted items land, on which tracks, what opens and closes plugin
/// windows, and the list of everything that is inserted folded or with its window closed.</summary>
sealed class InsertPage : Page
{
    public InsertPage(AppModel model, SettingsWindow window) : base(model, window) { }

    public override UIElement Build()
    {
        var c = Model.Config;
        var panel = new StackPanel();
        panel.Children.Add(UI.PageHeader(SettingsPage.Insert.Title(),
            Loc.T("Wo Plugins in Live landen und was mit ihren Fenstern passiert.", "Where plugins land in Live and what happens to their windows.")));

        // Inserting
        panel.Children.Add(UI.GroupHeader("\uE710", Loc.T("Einfügen", "Inserting")));
        var where = new StackPanel { Margin = new Thickness(0, 14, 0, 14) };
        where.Children.Add(UI.Text(Loc.T("Wo landen Plugins, Racks und Ketten?", "Where do plugins, racks and chains land?"), 14, weight: FontWeights.SemiBold));
        var seg = UI.Segmented(new[] { (Loc.T("Am Ende der Kette", "End of the chain"), InsertPosition.End), (Loc.T("Hinter dem ausgewählten Device", "After the selected device"), InsertPosition.AfterSelected) },
            c.Insert.Position, v => { c.Insert = new InsertOptions(v, c.Insert.AllSelectedTracks); Changed(); }, minWidth: 200);
        seg.Margin = new Thickness(0, 12, 0, 10);
        where.Children.Add(seg);
        where.Children.Add(UI.Caption(Model.Hello?.Capabilities is { MoveDevice: false }
            ? Loc.T($"„Hinter dem ausgewählten Device“ braucht ein neueres Live-Script. Aktualisier es unter „{SettingsPage.Connection.Title()}“.",
                    $"“After the selected device” needs a newer Live script. Update it under “{SettingsPage.Connection.Title()}”.")
            : Loc.T("Ohne ausgewähltes Device landet es am Ende.", "With no device selected it goes to the end.")));
        panel.Children.Add(UI.Card(where.Setting(SettingID.InsertPosition),
            UI.Row(Loc.T("Auf alle ausgewählten Spuren einfügen", "Insert on all selected tracks"),
                Loc.T("Sind in Live mehrere Spuren markiert, bekommt jede eine eigene Instanz.", "With several tracks selected in Live, each one gets its own instance."),
                UI.Toggle(c.Insert.AllSelectedTracks, v => { c.Insert = new InsertOptions(c.Insert.Position, v); Changed(); })).Setting(SettingID.AllSelectedTracks)));

        // Folded & Closed
        var index = Model.SearchIndex;
        var styled = c.StyledItems(index);
        panel.Children.Add(UI.GroupHeader(InsertStyleText.FoldGlyph, Loc.T("Eingeklappt & Geschlossen", "Folded & Closed"),
            Loc.T("Alles mit einem Häkchen bei „Eingeklappt einfügen“ oder „Plugin-Fenster geschlossen halten“. Die Häkchen setzt du per Rechtsklick in der Bibliothek oder in einer Kette.",
                  "Everything with a tick at “Insert Folded” or “Keep Plugin Window Closed”. You set the ticks with a right-click in the Library, or in a chain.")));
        panel.Children.Add((styled.Count == 0
            ? UI.Card(UI.Row(Loc.T("Noch nichts", "Nothing yet"), Loc.T("Ohne Häkchen fügt HYNE ASM alles ganz normal ein.", "Without a tick, HYNE ASM inserts everything as usual."), null))
            : UI.Card(styled.Select(i => StyledRow(i, index)).ToArray())).Setting(SettingID.FoldedClosed));

        // Plugin windows
        var s = c.Shortcuts;
        panel.Children.Add(UI.GroupHeader("\uE737", Loc.T("Plugin-Fenster", "Plugin Windows"), Loc.T("Kürzel brauchen Strg, Alt oder Win.", "Shortcuts need Ctrl, Alt or Win."),
            RestoreLink(() => c.ResetPluginWindowKeys(WindowsDefaults.Shortcuts))));
        panel.Children.Add(UI.Card(
            Line(Loc.T("Alle Plugin-Fenster der Spur öffnen", "Open all plugin windows of the track"), c.PluginWindowSettings.OpenAll,
                l => c.PluginWindowSettings = c.PluginWindowSettings with { OpenAll = l }, max: 2,
                detail: Loc.T("Öffnet alle Plugins der ausgewählten Spur, auch die in Racks. Sind schon alle offen, schließt dasselbe Kürzel sie wieder.",
                              "Opens every plugin on the selected track, racks included. If they're all open already, the same shortcut closes them.")).Setting(SettingID.OpenWindowsKey),
            Line(Loc.T("Fokussiertes Plugin-Fenster schließen", "Close focused plugin window"), s.CloseFocused is { } f ? new List<KeyCombo> { f } : new(), l => s.CloseFocused = l.FirstOrDefault(), max: 1).Setting(SettingID.CloseFocusedKey),
            Line(Loc.T("Alle Plugin-Fenster schließen", "Close all plugin windows"), s.CloseAll, l => s.CloseAll = l).Setting(SettingID.CloseAllKey)));

        // X-Y field
        panel.Children.Add(UI.GroupHeader("\uE7C2", Loc.T("X-Y-Feld", "X-Y Field")));
        panel.Children.Add(UI.Card(UI.Row(Loc.T("Klick ins X-Y-Feld öffnet das Plugin", "Click the X-Y field to open the plugin"),
            Loc.T("Ein Klick ins große Feld rechts in einem Plugin öffnet oder schließt sein Fenster, der X-Y-Punkt bleibt stehen. Sind mehrere Plugins ausgewählt (Umschalt-Klick), öffnen sich alle. Mit gedrückter Alt- oder Strg-Taste bedienst du das Feld wie gewohnt.",
                  "A click in the big field on the right of a plugin opens or closes its window, and the X-Y dot stays put. With several plugins selected (Shift-click), all of them open. Hold Alt or Ctrl to use the field as usual."),
            UI.Toggle(c.PluginWindowSettings.XyClick, v => { c.PluginWindowSettings = c.PluginWindowSettings with { XyClick = v }; Changed(); }), minHeight: 96).Setting(SettingID.XyClick)));
        return UI.PageColumn(panel);
    }

    /// <summary>One thing with a tick: its ticks can be changed or removed here, a chain opens in the chain editor.</summary>
    UIElement StyledRow(StyledItem item, SearchIndex index)
    {
        var c = Model.Config;
        void Set(InsertStyle style)
        {
            if (item.Kind == StyledKind.Plugin) c.SetInsertStyle(style, new[] { item.Key });
            else c.SetInsertStyle(style, item.Id);
            Changed();
        }
        var (glyph, kind) = item.Kind switch
        {
            StyledKind.Plugin => ("\uEA86", Loc.T("Überall, wo es eingefügt wird", "Wherever it is inserted")),
            StyledKind.Category => ("\uF0E2", Loc.T("Kategorie", "Category")),
            StyledKind.Folder => ("\uE8B7", Loc.T("Ordner", "Folder")),
            _ => ("\uE71B", Loc.T("Kette", "Chain")),
        };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal };
        if (item.Kind == StyledKind.Chain)
        {
            if (InsertStyleText.Mark(item.Style, Theme.Accent) is { } mark) buttons.Children.Add(mark);
            buttons.Children.Add(UI.SmallButton(Loc.T("Bearbeiten …", "Edit …"), () =>
            {
                if (c.FindEntry(item.Id, item.CategoryID) is { } chain) ChainEditor.Edit(Window, Model, item.CategoryID, chain);
            }));
        }
        else
        {
            var hasWindow = item.Kind != StyledKind.Plugin || item.Style.KeepClosed || index.GlobalRow(item.Key)?.Source == ItemSource.Plugins;
            buttons.Children.Add(InsertStyleText.Toggle(StyleTick.Fold, item.Style.Fold, () => Set(item.Style with { Fold = !item.Style.Fold })));
            var closed = InsertStyleText.Toggle(StyleTick.KeepClosed, item.Style.KeepClosed, () => Set(item.Style with { KeepClosed = !item.Style.KeepClosed }));
            if (!hasWindow) closed.Visibility = Visibility.Hidden;   // keeps its place, so the rows line up
            buttons.Children.Add(closed);
            buttons.Children.Add(UI.IconButton("\uE711", () => Set(new InsertStyle()), Loc.T("Häkchen entfernen", "Remove the ticks")));
        }
        return UI.Row(item.Title, kind, buttons, UI.IconTile(glyph, Theme.TextSecondary));
    }
}
