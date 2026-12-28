using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Page "Behavior" (like the Mac's): clicking a plugin's X-Y field to open it, the panel (categories placement, grid or list and its size with a live
/// preview), where items land, hints, the Stream Deck link; plus starting with Windows.</summary>
sealed class BehaviorPage : Page
{
    public BehaviorPage(AppModel model, SettingsWindow window) : base(model, window) { }

    string? LivePresetsStatus()
    {
        if (!Model.Config.ShowLivePresets) return null;
        if (Model.IsConnected && (int.TryParse(Model.Hello?.ScriptVersion, out var v) ? v : 0) < 7)
            return Loc.T("Braucht das neue Live-Script: Tray-Menü → „Live-Script installieren …“, dann Live neu starten.",
                         "Needs the new Live script: tray menu → “Install Live Script …”, then restart Live.");
        if (Model.IsReadingLivePresets) return Loc.T("Live liest sie gerade ein …", "Live is reading them …");
        var count = Model.Catalog.Items.Count(i => i.Source == ItemSource.LivePresets);
        return count == 0 ? null : Loc.T($"{Loc.Number(count)} Presets", $"{Loc.Number(count)} presets");
    }

    public override UIElement Build()
    {
        var c = Model.Config;
        var panel = new StackPanel();
        panel.Children.Add(UI.PageHeader(Loc.T("Verhalten", "Behavior"),
            Loc.T("Wo Plugins in Live landen und was andere Geräte auslösen können.", "Where plugins land in Live and what other devices can trigger.")));

        // Plugin windows
        panel.Children.Add(UI.GroupHeader("", Loc.T("Plugin-Fenster", "Plugin Windows")));
        panel.Children.Add(UI.Card(UI.Row(Loc.T("Klick ins X-Y-Feld öffnet das Plugin", "Click the X-Y field to open the plugin"),
            Loc.T("Ein Klick ins große Feld rechts in einem Plugin öffnet oder schließt sein Fenster, der X-Y-Punkt bleibt stehen. Sind mehrere Plugins ausgewählt (Umschalt-Klick), öffnen sich alle. Mit gedrückter Alt- oder Strg-Taste bedienst du das Feld wie gewohnt.",
                  "A click in the big field on the right of a plugin opens or closes its window, and the X-Y dot stays put. With several plugins selected (Shift-click), all of them open. Hold Alt or Ctrl to use the field as usual."),
            UI.Toggle(c.PluginWindowSettings.XyClick, v => { c.PluginWindowSettings = c.PluginWindowSettings with { XyClick = v }; Changed(); }), minHeight: 96)));

        // Inserting
        panel.Children.Add(UI.GroupHeader("", Loc.T("Einfügen", "Inserting")));
        var caps = Model.Hello?.Capabilities;
        var where = new StackPanel { Margin = new Thickness(0, 14, 0, 14) };
        where.Children.Add(UI.Text(Loc.T("Wo landen Plugins, Racks und Ketten?", "Where do plugins, racks and chains land?"), 14, weight: FontWeights.SemiBold));
        var seg = UI.Segmented(new[] { (Loc.T("Am Ende der Kette", "End of the chain"), InsertPosition.End), (Loc.T("Hinter dem ausgewählten Device", "After the selected device"), InsertPosition.AfterSelected) },
            c.Insert.Position, v => { c.Insert = new InsertOptions(v, c.Insert.AllSelectedTracks); Changed(); }, minWidth: 220);
        ((FrameworkElement)seg).Margin = new Thickness(48, 12, 0, 10);
        where.Children.Add(seg);
        where.Children.Add(UI.Caption(caps is { MoveDevice: false }
            ? Loc.T("„Hinter dem ausgewählten Device“ braucht ein neueres Live-Script (Tray → Live-Script installieren).", "“After the selected device” needs a newer Live script (tray → Install Live Script).")
            : Loc.T("Ohne ausgewähltes Device landet es am Ende.", "With no device selected it goes to the end.")));
        panel.Children.Add(UI.Card(where,
            UI.Row(Loc.T("Auf alle ausgewählten Spuren einfügen", "Insert on all selected tracks"),
                Loc.T("Sind in Live mehrere Spuren ausgewählt, bekommt jede ihr eigenes.", "With several tracks selected in Live, each one gets its own instance."),
                UI.Toggle(c.Insert.AllSelectedTracks, v => { c.Insert = new InsertOptions(c.Insert.Position, v); Changed(); }))));

        // Live's own presets
        panel.Children.Add(UI.GroupHeader("\uE8F1", Loc.T("Live-Presets", "Live Presets")));
        var about = Loc.T("In der Suche stehen sie unter deinen Plugins und Presets, in der Bibliothek ganz unten nach Device sortiert.",
                          "The search lists them below your plugins and presets, the Library at the very bottom, sorted by device.");
        panel.Children.Add(UI.Card(UI.Row(Loc.T("Presets zeigen, die mit Live kommen", "Show the presets that come with Live"),
            LivePresetsStatus() is { } presetStatus ? about + "\n" + presetStatus : about,
            UI.Toggle(c.ShowLivePresets, v => { c.ShowLivePresets = v; Changed(); }), minHeight: 80)));

        // Hints
        panel.Children.Add(UI.GroupHeader("", Loc.T("Hinweise", "Hints")));
        panel.Children.Add(UI.Card(UI.Row(Loc.T("Kaum genutzte Einträge in der Statistik zeigen", "Show rarely used entries on Stats"),
            Loc.T("Listet Panel-Einträge, die du fast nie einfügst, damit du aufräumen kannst.", "Lists panel entries you hardly ever insert, so you can tidy up."),
            UI.Toggle(c.ShowRarelyUsed, v => { c.ShowRarelyUsed = v; Changed(); }))));

        // Stream Deck
        panel.Children.Add(UI.GroupHeader("", "Stream Deck"));
        var server = Model.StreamDeck;
        var rows = new System.Collections.Generic.List<UIElement>
        {
            UI.Row(Loc.T("Stream-Deck-Verbindung", "Stream Deck connection"),
                (!c.StreamDeckEnabled ? Loc.T("Aus. Eingeschaltet erreicht sie nur dieser PC (127.0.0.1).", "Off. When on, only this PC can reach it (127.0.0.1).")
                : server.Error is { } err ? Loc.T("Konnte nicht starten: ", "Couldn't start: ") + err
                : Loc.T($"Läuft auf 127.0.0.1:{RemoteCommand.HttpPort}. Nur dieser PC erreicht sie.", $"Running on 127.0.0.1:{RemoteCommand.HttpPort}. Only this PC can reach it."))
                + "\n" + Loc.T("Jeder Link trägt einen geheimen Schlüssel, damit Webseiten im Browser die Verbindung nicht nutzen können.", "Every link carries a secret key, so web pages in your browser can't use the connection."),
                UI.Toggle(c.StreamDeckEnabled, v => { c.StreamDeckEnabled = v; Changed(); })),
            UI.Row(Loc.T("So richtest du eine Taste ein", "Set up a key"),
                Loc.T("In Stream Deck die Aktion „Website“ auf eine Taste ziehen, einen Link unten einfügen und „Im Hintergrund aufrufen“ anhaken.",
                      "In Stream Deck, drag the “Website” action onto a key, paste a link from below and tick “Access in background”."), null),
        };
        if (c.StreamDeckEnabled)
            foreach (var (title, command) in new (string, RemoteCommand)[]
            {
                (Loc.T("Schnellsuche öffnen", "Open quick search"), RemoteCommand.QuickSearch),
                (Loc.T("Panel an der Maus öffnen", "Open the panel at the mouse"), RemoteCommand.Panel),
                (Loc.T("Nächstes Profil", "Next profile"), RemoteCommand.NextProfile),
                (Loc.T("Alle Plugin-Fenster schließen", "Close all plugin windows"), RemoteCommand.ClosePluginWindows),
                ("Tempo 128", RemoteCommand.OfAction(new LiveAction(LiveActionKind.SetTempo, 128))),
            })
            {
                var link = command.Link(http: true, c.StreamDeckToken).OriginalString;
                rows.Add(UI.Row(title, link, UI.SmallButton(Loc.T("Kopieren", "Copy"), () => { Clipboard.SetText(link); Model.Hud.Show(Loc.T("Kopiert", "Copied")); })));
            }
        rows.Add(UI.Row(Loc.T("Ohne Stream Deck", "Without a Stream Deck"),
            Loc.T("Dieselben Befehle funktionieren als hyneasm://-Link, z. B. hyneasm://insert?name=Pro-Q%204.", "The same commands work as hyneasm:// links, e.g. hyneasm://insert?name=Pro-Q%204."), null));
        panel.Children.Add(UI.Card(rows.ToArray()));

        // Your presets: several folders, one is used without asking
        var ws = WindowsSettings.Current;
        panel.Children.Add(UI.GroupHeader("", Loc.T("Eigene Presets", "Your Presets"),
            Loc.T("Presets (.adg, .adv, .vstpreset …), die du in die Bibliothek ziehst und die Live noch nicht kennt, werden in einen dieser Ordner kopiert. Mit mehreren Ordnern fragt HYNE ASM beim Ziehen, wohin.",
                  "Presets (.adg, .adv, .vstpreset …) you drop into the Library that Live doesn't know yet are copied into one of these folders. With several folders, HYNE ASM asks where when you drop."),
            UI.Link(Loc.T("Ordner hinzufügen …", "Add folder …"), () =>
            {
                using var dialog = new System.Windows.Forms.FolderBrowserDialog { UseDescriptionForTitle = true, Description = Loc.T("Ordner für Presets", "Folder for presets"), SelectedPath = ScriptInstaller.UserLibrary };
                if (dialog.ShowDialog() != System.Windows.Forms.DialogResult.OK) return;
                ws.AddFolder(dialog.SelectedPath);
                Window.Redraw();
            }, "")));
        var folderRows = new System.Collections.Generic.List<UIElement>();
        for (var i = 0; i < ws.Folders.Count; i++)
        {
            var index = i;
            var path = ws.Folders[i];
            var isDefault = i == Math.Clamp(ws.DefaultPresetFolder, 0, ws.Folders.Count - 1);
            var inLibrary = PresetImport.IsInside(System.IO.Path.Combine(path, "x"), ScriptInstaller.UserLibrary);
            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            if (isDefault) buttons.Children.Add(UI.Text(Loc.T("Standard", "Default"), 12.5, Theme.Accent, FontWeights.SemiBold));
            else buttons.Children.Add(UI.SmallButton(Loc.T("Als Standard", "Make default"), () => { ws.MakeDefault(index); Window.Redraw(); }));
            buttons.Children.Add(UI.IconButton("", () =>
            {
                System.IO.Directory.CreateDirectory(path);
                System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("explorer.exe", path) { UseShellExecute = true });
            }, Loc.T("Im Explorer öffnen", "Open in Explorer")));
            if (ws.PresetFolders.Count > 1)
                buttons.Children.Add(UI.IconButton("", () => { ws.RemoveFolder(index); Window.Redraw(); }, Loc.T("Aus der Liste entfernen (der Ordner bleibt)", "Remove from the list (the folder stays)")));
            var title = System.IO.Path.GetFileName(path.TrimEnd('\\', '/'));
            folderRows.Add(UI.Row(title.Length > 0 ? title : path,
                path + (inLibrary ? "" : "\n" + Loc.T("Außerhalb der User Library: in Live unter „Orte“ hinzufügen, sonst findet Live die Presets nicht.",
                                                     "Outside the User Library: add it in Live under “Places”, or Live won't find the presets.")),
                buttons, UI.IconTile("", isDefault ? Theme.Accent : Theme.TextSecondary)));
        }
        panel.Children.Add(UI.Card(folderRows.ToArray()));

        // Windows
        panel.Children.Add(UI.GroupHeader("", "Windows"));
        panel.Children.Add(UI.Card(UI.Row(Loc.T("Mit Windows starten", "Start with Windows"), Loc.T("Startet still im Infobereich.", "Starts quietly in the notification area."),
            UI.Toggle(WindowsDefaults.StartsWithWindows, v => { WindowsDefaults.StartsWithWindows = v; Window.Redraw(); }))));
        return UI.PageColumn(panel);
    }
}
