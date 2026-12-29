using System;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Page "Install" (like the Mac's): puts the Live script into Live's User Library, shows where it went, and helps
/// when Live doesn't connect.</summary>
sealed class InstallPage : Page
{
    const string Help = "https://github.com/hynemusic/hyne-asm#connect-live";
    const string Feedback = "https://www.reddit.com/r/ableton/comments/1y0o0ar/i_built_an_opensource_ableton_shortcut_manager/";

    public InstallPage(AppModel model, SettingsWindow window) : base(model, window) { }

    public override UIElement Build()
    {
        var state = ScriptInstaller.State;
        var panel = new StackPanel();
        panel.Children.Add(UI.PageHeader(Loc.T("Installation", "Install"),
            Loc.T("HYNE ASM spricht mit Live über das kleine Live-Script ASMbridge.", "HYNE ASM talks to Live through the small Live script ASMbridge.")));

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
                Loc.T("Kopier den Ordner ASMbridge in „Remote Scripts“ in deiner User Library. Fehlt „Remote Scripts“, leg den Ordner an. Mehr brauchst du nicht einzustellen: Nach dem Neustart von Live findet HYNE ASM es von selbst.",
                      "Copy the ASMbridge folder into “Remote Scripts” in your User Library. If there is no “Remote Scripts”, create it. There is nothing else to set: after Live restarts, HYNE ASM finds it by itself."),
                UI.Button(Loc.T("ASMbridge zum Kopieren zeigen", "Show ASMbridge to copy"), ShowForCopying), minHeight: 80),
            UI.Row("2. " + Loc.T("Live neu starten", "Restart Live"),
                Loc.T("Live liest neue Scripts nur beim Start ein.", "Live only picks up new scripts when it starts."), null),
            UI.Row("3. " + Loc.T("ASMbridge in Live wählen", "Choose ASMbridge in Live"),
                Model.IsConnected
                    ? "✓ " + Loc.T("Verbunden mit Live ", "Connected to Live ") + Model.Hello?.LiveVersion
                    : Loc.T("Live → Einstellungen (Strg+,) → Link, Tempo & MIDI → in einer freien Zeile unter „Control Surface“ ASMbridge wählen. Input und Output bleiben auf „None“.",
                            "Live → Settings (Ctrl+,) → Link, Tempo & MIDI → choose ASMbridge in a free row under “Control Surface”. Leave Input and Output on “None”."),
                null, minHeight: 80)));

        panel.Children.Add(UI.GroupHeader("\uE897", Loc.T("Klappt es nicht?", "Not working?")));
        panel.Children.Add(UI.Card(
            UI.Row(Loc.T("ASMbridge fehlt in der Liste", "ASMbridge isn't in the list"),
                Loc.T("Beende Live ganz und öffne es wieder. Fehlt es weiter, vergleiche den Ordner oben mit Live → Einstellungen → Library → „Ort der User Library“: Er muss darin liegen.",
                      "Quit Live completely and open it again. Still missing? Compare the folder above with Live → Settings → Library → “Location of User Library”: it has to be inside it."),
                UI.Button(Loc.T("Ordner öffnen", "Open folder"), OpenFolder), minHeight: 80),
            UI.Row(Loc.T("Ausgewählt, aber nicht verbunden", "Chosen, but not connected"),
                Loc.T("Installiere das Script neu, starte Live neu und wähle ASMbridge nur in einer einzigen Zeile.",
                      "Reinstall the script, restart Live, and choose ASMbridge in one row only."), null),
            UI.Row(Loc.T("Noch Fragen?", "Still stuck?"),
                Loc.T("Die Anleitung mit Bild steht auf GitHub.", "The guide with a picture is on GitHub."),
                Buttons(UI.Button(Loc.T("Anleitung öffnen", "Open the guide"), () => Open(Help)),
                        UI.Button(Loc.T("Problem melden", "Report a problem"), () => Open(Feedback))))));
        return UI.PageColumn(panel);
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

    void ShowForCopying()
    {
        try { Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + ScriptInstaller.ExportCopy() + "\"") { UseShellExecute = true }); }
        catch (Exception e) { UI.Tell(Window, "HYNE ASM", e.Message); }
    }

    /// <summary>The script's folder, or the closest one that exists.</summary>
    static void OpenFolder()
    {
        string? folder = ScriptInstaller.Target;
        while (folder != null && !Directory.Exists(folder)) folder = Path.GetDirectoryName(folder);
        if (folder != null) Process.Start(new ProcessStartInfo("explorer.exe", "\"" + folder + "\"") { UseShellExecute = true });
    }
}
