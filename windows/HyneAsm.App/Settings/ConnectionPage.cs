using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Page "Connection" (like the Mac's): is Live connected, the steps to get there (folded away while everything works),
/// help, the Stream Deck link, and starting with Windows.</summary>
sealed class ConnectionPage : Page
{
    const string Help = "https://github.com/hynemusic/hyne-asm#connect-live";
    const string Feedback = "https://www.reddit.com/r/ableton/comments/1y0o0ar/i_built_an_opensource_ableton_shortcut_manager/";

    public ConnectionPage(AppModel model, SettingsWindow window) : base(model, window) { }

    bool showSteps;
    ContentControl? updates;

    public override void Reveal(SettingID setting) { if (setting == SettingID.LiveScript) showSteps = true; }

    public override UIElement Build()
    {
        var c = Model.Config;
        var state = ScriptInstaller.State;
        var works = Model.IsConnected && state != ScriptState.Outdated && !Model.RunsOldScript;
        var panel = new StackPanel();
        panel.Children.Add(UI.PageHeader(SettingsPage.Connection.Title(),
            Loc.T("HYNE ASM spricht mit Live über das kleine Live-Script ASMbridge.", "HYNE ASM talks to Live through the small Live script ASMbridge.")));

        // Status
        var running = Model.IsLiveRunning;
        var needsYou = !works && (Model.RunsOldScript || state != ScriptState.Installed || running);
        var title = works ? Loc.T("Alles läuft", "Everything works")
            : Model.RunsOldScript && state == ScriptState.Installed ? Loc.T("Starte Live neu, dann ist das Update fertig", "Restart Live to finish the update")
            : state == ScriptState.Outdated || Model.RunsOldScript ? Loc.T("Das Live-Script ist veraltet", "The Live script is out of date")
            : state == ScriptState.Missing ? Loc.T("Das Live-Script fehlt noch", "The Live script isn't installed yet")
            : running ? Loc.T("Nicht mit Live verbunden", "Not connected to Live") : Loc.T("Live ist nicht offen", "Live isn't open");
        var detail = works ? $"Live {Model.Hello?.LiveVersion} · {Loc.Number(Model.Catalog.Items.Count)} " + Loc.T("Einträge", "items")
            : state != ScriptState.Installed ? Loc.T("Folge den Schritten unten.", "Follow the steps below.")
            : Model.RunsOldScript ? Loc.T("Live arbeitet noch mit dem alten Script.", "Live is still using the old script.")
            : running ? Loc.T("Starte Live neu und wähl ASMbridge, siehe Schritte 2 und 3.", "Restart Live and choose ASMbridge, see steps 2 and 3.")
            : Loc.T("Sobald du Live öffnest, verbindet sich HYNE ASM von selbst.", "As soon as you open Live, HYNE ASM connects by itself.");
        panel.Children.Add(UI.Card(UI.Row(title, detail,
            works ? UI.SmallButton(showSteps ? Loc.T("Schritte ausblenden", "Hide the steps") : Loc.T("Schritte zeigen", "Show the steps"), () => { showSteps = !showSteps; Window.Redraw(); }) : null,
            UI.IconTile(works ? "\uE73E" : needsYou ? "\uE7BA" : "\uE708", works ? Theme.B(System.Windows.Media.Color.FromRgb(0x4C, 0xCC, 0x80)) : needsYou ? SettingMarks.Warning : Theme.TextTertiary), 72)));

        if (!works || showSteps)
        {
            panel.Children.Add(UI.GroupHeader("\uE71B", Loc.T("Live verbinden", "Connect Live")));
            var text = state switch
            {
                ScriptState.Missing when Model.IsConnected => Loc.T("Läuft in Live, aus einem anderen Ordner als dem hier.", "Running in Live, from a different folder than this one."),
                ScriptState.Missing => Loc.T("Noch nicht installiert.", "Not installed yet."),
                ScriptState.Outdated => Loc.T("Installiert, aber nicht die Version dieser App. Bitte aktualisieren.", "Installed, but not this app's version. Please update it."),
                _ => Loc.T("Installiert und aktuell.", "Installed and up to date."),
            };
            var button = state switch
            {
                ScriptState.Missing => Loc.T("Installieren", "Install"),
                ScriptState.Outdated => Loc.T("Aktualisieren", "Update"),
                _ => Loc.T("Neu installieren", "Reinstall"),
            };
            panel.Children.Add(UI.Card(
                UI.Row("1. " + Loc.T("ASMbridge installieren", "Install ASMbridge"), text + "\n" + ScriptInstaller.Target,
                    UI.Button(button, () => TrayIcon.InstallScript(Model)), minHeight: 80),
                UI.Row(Loc.T("Lieber von Hand?", "Rather do it by hand?"),
                    Loc.T("Kopier den Ordner ASMbridge in „Remote Scripts“ in deiner User Library. Mehr brauchst du nicht einzustellen: Nach dem Neustart von Live findet HYNE ASM es von selbst.",
                          "Copy the ASMbridge folder into “Remote Scripts” in your User Library. There is nothing else to set: after Live restarts, HYNE ASM finds it by itself."),
                    Buttons(UI.Button(Loc.T("ASMbridge zeigen", "Show ASMbridge"), () => Try(ScriptInstaller.ShowCopy)),
                            UI.Button(Loc.T("„Remote Scripts“ öffnen", "Open “Remote Scripts”"), () => Try(ScriptInstaller.OpenScriptsFolder))), minHeight: 80),
                UI.Row("2. " + Loc.T("Live neu starten", "Restart Live"),
                    Loc.T("Live liest neue Scripts nur beim Start ein.", "Live only picks up new scripts when it starts."), null),
                UI.Row("3. " + Loc.T("ASMbridge in Live wählen", "Choose ASMbridge in Live"),
                    Model.IsConnected
                        ? "✓ " + Loc.T("Verbunden mit Live ", "Connected to Live ") + Model.Hello?.LiveVersion
                        : Loc.T("Live → Einstellungen (Strg+,) → Link, Tempo & MIDI → in einer freien Zeile unter „Control Surface“ ASMbridge wählen. Input und Output bleiben auf „None“.",
                                "Live → Settings (Ctrl+,) → Link, Tempo & MIDI → choose ASMbridge in a free row under “Control Surface”. Leave Input and Output on “None”."),
                    null, minHeight: 80)).Setting(SettingID.LiveScript));
        }

        panel.Children.Add(UI.GroupHeader("\uE897", Loc.T("Klappt es nicht?", "Not working?")));
        panel.Children.Add(UI.Card(
            UI.Row(Loc.T("ASMbridge fehlt in der Liste", "ASMbridge isn't in the list"),
                Loc.T("Beende Live ganz und öffne es wieder. Fehlt es weiter, vergleiche den Ordner oben mit Live → Einstellungen → Library → „Ort der User Library“: Er muss darin liegen.",
                      "Quit Live completely and open it again. Still missing? Compare the folder above with Live → Settings → Library → “Location of User Library”: it has to be inside it."),
                UI.Button(Loc.T("Ordner öffnen", "Open folder"), () => ScriptInstaller.OpenClosest(ScriptInstaller.Target)), minHeight: 80),
            UI.Row(Loc.T("Ausgewählt, aber nicht verbunden", "Chosen, but not connected"),
                Loc.T("Installiere das Script neu, starte Live neu und wähle ASMbridge nur in einer einzigen Zeile.",
                      "Reinstall the script, restart Live, and choose ASMbridge in one row only."), null),
            UI.Row(Loc.T("Noch Fragen?", "Still stuck?"),
                Loc.T("Die Anleitung mit Bild steht auf GitHub.", "The guide with a picture is on GitHub."),
                Buttons(UI.Button(Loc.T("Anleitung öffnen", "Open the guide"), () => Open(Help)),
                        UI.Button(Loc.T("Problem melden", "Report a problem"), () => Open(Feedback))))).Setting(SettingID.Help));

        updates = new ContentControl { Content = UpdatesCard(), Focusable = false };
        panel.Children.Add(UI.GroupHeader("\uE896", "Updates"));
        panel.Children.Add(updates.Setting(SettingID.Updates));

        // Stream Deck
        panel.Children.Add(UI.GroupHeader("\uE80A", "Stream Deck"));
        var server = Model.StreamDeck;
        var rows = new List<UIElement>
        {
            UI.Row(Loc.T("Stream-Deck-Verbindung", "Stream Deck connection"),
                (!c.StreamDeckEnabled ? Loc.T("Aus. Eingeschaltet erreicht sie nur dieser PC (127.0.0.1).", "Off. When on, only this PC can reach it (127.0.0.1).")
                : server.Error is { } err ? Loc.T("Konnte nicht starten: ", "Couldn't start: ") + err
                : Loc.T($"Läuft auf 127.0.0.1:{RemoteCommand.HttpPort}. Nur dieser PC erreicht sie.", $"Running on 127.0.0.1:{RemoteCommand.HttpPort}. Only this PC can reach it."))
                + "\n" + Loc.T("Jeder Link trägt einen geheimen Schlüssel, damit Webseiten im Browser die Verbindung nicht nutzen können.", "Every link carries a secret key, so web pages in your browser can't use the connection."),
                UI.Toggle(c.StreamDeckEnabled, v => { c.StreamDeckEnabled = v; Changed(); })).Setting(SettingID.StreamDeck),
            UI.Row(Loc.T("So richtest du eine Taste ein", "Set up a key"),
                Loc.T("In Stream Deck die Aktion „Website“ auf eine Taste ziehen, einen Link unten einfügen und „Im Hintergrund aufrufen“ anhaken.",
                      "In Stream Deck, drag the “Website” action onto a key, paste a link from below and tick “Access in background”."), null),
        };
        var links = new StackPanel();
        if (!c.StreamDeckEnabled)
            links.Children.Add(UI.Row(Loc.T("Fertige Links", "Ready-made links"), Loc.T("Schalte die Verbindung ein, dann stehen sie hier.", "Switch the connection on and they show up here."), null));
        else
            foreach (var (name, command) in new (string, RemoteCommand)[]
            {
                (Loc.T("Schnellsuche öffnen", "Open quick search"), RemoteCommand.QuickSearch),
                (Loc.T("Panel an der Maus öffnen", "Open the panel at the mouse"), RemoteCommand.Panel),
                (Loc.T("Nächstes Profil", "Next profile"), RemoteCommand.NextProfile),
                (Loc.T("Alle Plugin-Fenster schließen", "Close all plugin windows"), RemoteCommand.ClosePluginWindows),
                ("Tempo 128", RemoteCommand.OfAction(new LiveAction(LiveActionKind.SetTempo, 128))),
            })
            {
                var link = command.Link(http: true, c.StreamDeckToken).OriginalString;
                links.Children.Add(UI.Row(name, link, UI.SmallButton(Loc.T("Kopieren", "Copy"), () => { Clipboard.SetText(link); Model.Hud.Show(Loc.T("Kopiert", "Copied")); })));
            }
        rows.Add(links.Setting(SettingID.StreamDeckLinks));
        rows.Add(UI.Row(Loc.T("Ohne Stream Deck", "Without a Stream Deck"),
            Loc.T("Dieselben Befehle funktionieren als hyneasm://-Link, z. B. hyneasm://insert?name=Pro-Q%204.", "The same commands work as hyneasm:// links, e.g. hyneasm://insert?name=Pro-Q%204."), null));
        panel.Children.Add(UI.Card(rows.ToArray()));

        // Windows
        panel.Children.Add(UI.GroupHeader("", "Windows"));
        panel.Children.Add(UI.Card(UI.Row(Loc.T("Mit Windows starten", "Start with Windows"), Loc.T("Startet still im Infobereich.", "Starts quietly in the notification area."),
            UI.Toggle(WindowsDefaults.StartsWithWindows, v => { WindowsDefaults.StartsWithWindows = v; Window.Redraw(); })).Setting(SettingID.StartWithWindows)));
        return UI.PageColumn(panel);
    }

    /// <summary>Only the card, so a running download doesn't redraw the page.</summary>
    public void RefreshUpdates() { if (updates != null) updates.Content = UpdatesCard(); }

    UIElement UpdatesCard()
    {
        var u = Model.Updater;
        var title = u.Update is { } next ? Loc.T($"Version {next.Version} ist da", $"Version {next.Version} is here")
            : u.State == UpdateState.UpToDate ? Loc.T("Du hast die neueste Version", "You have the newest version") : "HYNE ASM " + Updater.Version;
        var detail = u.State switch
        {
            UpdateState.Checking => Loc.T("Suche nach Updates …", "Looking for updates …"),
            UpdateState.Downloading => Loc.T($"Wird geladen … {u.Percent} %", $"Downloading … {u.Percent} %"),
            UpdateState.Installing => Loc.T("Wird geprüft und installiert …", "Checking and installing …"),
            _ when u.Update != null => Loc.T("HYNE ASM startet dabei kurz neu. Dein Menü bleibt, wie es ist.", "HYNE ASM restarts for a moment. Your menu stays as it is."),
            UpdateState.UpToDate => "Version " + Updater.Version,
            _ => null,
        };
        var button = u.Update == null ? UI.Button(Loc.T("Jetzt suchen", "Check Now"), () => _ = u.Check(byHand: true))
            : UI.Primary(Loc.T("Jetzt aktualisieren", "Update Now"), () => _ = u.Install());
        button.IsEnabled = !u.IsBusy;
        button.Opacity = u.IsBusy ? 0.45 : 1;
        var rows = new List<UIElement> { UI.Row(title, detail, button) };
        if (u.Update is { Notes.Count: > 0 } update)
        {
            var notes = new StackPanel { Margin = new Thickness(0, 12, 0, 12) };
            notes.Children.Add(UI.Text(Loc.T("Was ist neu", "What's new"), 13, weight: FontWeights.SemiBold));
            foreach (var note in update.Notes)
            {
                var line = UI.Text("•  " + note, 13, Theme.TextSecondary, wrap: true);
                line.Margin = new Thickness(0, 4, 0, 0);
                notes.Children.Add(line);
            }
            rows.Add(notes);
        }
        if (u.State == UpdateState.Failed)
            rows.Add(UI.Row(Loc.T("Das hat nicht geklappt", "That didn't work"), u.Problem,
                UI.SmallButton(Loc.T("Download-Seite öffnen", "Open Download Page"), () => Open(u.Update?.Page.AbsoluteUri ?? Updater.Releases))));
        rows.Add(UI.Row(Loc.T("Einmal am Tag nach Updates suchen", "Look for updates once a day"),
            Loc.T("Fragt GitHub nach der neuesten Version. Über dich wird nichts gesendet.", "Asks GitHub for the newest version. Nothing about you is sent."),
            UI.Toggle(Model.Config.ChecksForUpdates, v => { Model.Config.ChecksForUpdates = v; Changed(); })));
        return UI.Card(rows.ToArray());
    }

    static UIElement Buttons(params FrameworkElement[] buttons)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var b in buttons)
        {
            if (row.Children.Count > 0) b.Margin = new Thickness(8, 0, 0, 0);
            row.Children.Add(b);
        }
        return row;
    }

    static void Open(string url) => Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });

    void Try(Action action)
    {
        try { action(); }
        catch (Exception e) { UI.Tell(Window, "HYNE ASM", e.Message); }
    }
}
