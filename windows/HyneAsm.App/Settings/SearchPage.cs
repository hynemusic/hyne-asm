using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Page "Search &amp; Projects" (like the Mac's): type a search, see the results exactly as the quick search ranks them, and
/// pin, reorder or hide results for that search term (the rules apply to the panel filter and the quick search); abbreviations;
/// the folders with Live sets; Live's presets and the folders for the user's own.</summary>
sealed class SearchPage : Page
{
    readonly FrameworkElement field;
    readonly TextBox query;
    readonly ContentControl results = new();
    readonly ContentControl folders = new() { Focusable = false };

    public SearchPage(AppModel model, SettingsWindow window) : base(model, window)
    {
        (field, query) = UI.SearchField("", Loc.T("Suchbegriff, z. B. „comp“ oder „serum“", "Search term, e.g. “comp” or “serum”"));
        query.TextChanged += (_, _) => FillResults();
        Model.Projects.Changed += FillFolders;
        window.Closed += (_, _) => Model.Projects.Changed -= FillFolders;
    }

    public override void Shown() => Model.Projects.Refresh();

    public override UIElement Build()
    {
        var c = Model.Config;
        var panel = new StackPanel();
        panel.Children.Add(UI.PageHeader(SettingsPage.Search.Title(), Loc.T("Was die Suche findet und in welcher Reihenfolge.", "What the search finds, and in which order.")));

        // Rules
        panel.Children.Add(UI.GroupHeader("\uE721", Loc.T("Suchregeln", "Search rules"),
            Loc.T("Tipp einen Suchbegriff und bestimm, was oben steht und was gar nicht erscheint. Gilt im Panel und in der Schnellsuche, auch für längere Eingaben: eine Regel für „ser“ gilt auch bei „serum“.",
                  "Type a search term and decide what is on top and what doesn't show at all. Applies to the panel and the quick search, also to longer input: a rule for “ser” also applies to “serum”.")));
        if (field.Parent is Panel old) old.Children.Remove(field);
        // A big field: the search is the point of this page.
        field.HorizontalAlignment = HorizontalAlignment.Stretch;
        field.MinHeight = 48;
        query.FontSize = 17;
        panel.Children.Add(field.Setting(SettingID.SearchRules));
        if (results.Parent is Panel oldResults) oldResults.Children.Remove(results);
        results.Margin = new Thickness(0, 14, 0, 0);
        panel.Children.Add(results);
        FillResults();

        if (Model.Config.SearchRules.Count > 0) panel.Children.Add(UI.Label(Loc.T("Deine Regeln", "Your rules")));
        if (Model.Config.SearchRules.Count > 0) panel.Children.Add(UI.Card(Model.Config.SearchRules.ToList().Select(rule =>
        {
            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            buttons.Children.Add(UI.SmallButton(Loc.T("Zeigen", "Show"), () => query.Text = rule.Query));
            buttons.Children.Add(UI.IconButton("", () => { Model.Config.RemoveSearchRule(rule.Id); Changed(); }, Loc.T("Regel löschen", "Delete rule")));
            return (UIElement)UI.Row("„" + rule.Query + "“", Loc.T($"{rule.Pinned.Count} angepinnt · {rule.Hidden.Count} ausgeblendet", $"{rule.Pinned.Count} pinned · {rule.Hidden.Count} hidden"), buttons);
        }).ToArray()));

        // Abbreviations: "c1" also searches for "console 1".
        panel.Children.Add(UI.GroupHeader("\uE8D2", Loc.T("Abkürzungen", "Abbreviations")));
        var shortBox = UI.TextBox("", Loc.T("Kurz, z. B. c1", "Short, e.g. c1"));
        shortBox.Width = 150;
        var targetBox = UI.TextBox("", Loc.T("steht für, z. B. Console 1", "stands for, e.g. Console 1"));
        targetBox.Width = 260;
        targetBox.Margin = new Thickness(8, 0, 8, 0);
        void AddAlias()
        {
            if (SearchTuning.Normalize(shortBox.Text).Length == 0 || SearchTuning.Normalize(targetBox.Text).Length == 0) return;
            var s = shortBox.Text;
            Model.Config.SetSearchAlias(s, targetBox.Text);
            Changed();
            query.Text = SearchTuning.Normalize(s);
        }
        targetBox.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) AddAlias(); };
        var form = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 12, 0, 12) };
        form.Children.Add(shortBox);
        form.Children.Add(UI.Text("→", 14, Theme.TextTertiary));
        form.Children.Add(targetBox);
        form.Children.Add(UI.SmallButton(Loc.T("Hinzufügen", "Add"), AddAlias));
        var aliasRows = new List<UIElement>
        {
            UI.Row(Loc.T("Neue Abkürzung", "New abbreviation"), Loc.T("Eine Abkürzung sucht zusätzlich nach dem, wofür sie steht, und zeigt diese Treffer zuerst. Beispiel: „c1“ findet „Console 1“.",
                "An abbreviation also searches for what it stands for and shows those results first. Example: “c1” finds “Console 1”."), null, minHeight: 64),
            form,
        };
        foreach (var alias in Model.Config.SearchAliases.ToList())
        {
            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            buttons.Children.Add(UI.SmallButton(Loc.T("Zeigen", "Show"), () => query.Text = alias.Short));
            buttons.Children.Add(UI.IconButton("", () => { Model.Config.RemoveSearchAlias(alias.Id); Changed(); }, Loc.T("Abkürzung löschen", "Delete abbreviation")));
            aliasRows.Add(UI.Row("„" + alias.Short + "“  →  " + alias.Target, null, buttons));
        }
        panel.Children.Add(UI.Card(aliasRows.ToArray()).Setting(SettingID.Abbreviations));


        // Projects
        panel.Children.Add(UI.GroupHeader("\uE8D6", Loc.T("Projekte", "Projects")));
        if (folders.Parent is Panel oldFolders) oldFolders.Children.Remove(folders);
        FillFolders();
        panel.Children.Add(UI.Card(folders.Setting(SettingID.ProjectFolders), TriggerRow().Setting(SettingID.ProjectTrigger),
            UI.Row(Loc.T("Backup-Sets zeigen", "Show backup sets"), Loc.T("Auch die Sicherungen aus Lives „Backup“-Ordnern.", "Also the copies in Live's “Backup” folders."),
                UI.Toggle(c.ProjectSettings.ShowBackups, v => { c.ProjectSettings = c.ProjectSettings with { ShowBackups = v }; Changed(); })).Setting(SettingID.ProjectBackups)));

        // Live's own presets
        panel.Children.Add(UI.GroupHeader("\uE8F1", Loc.T("Live-Presets", "Live Presets")));
        var about = Loc.T("In der Suche stehen sie unter deinen Plugins und Presets, in der Bibliothek ganz unten nach Device sortiert.",
                          "The search lists them below your plugins and presets, the Library at the very bottom, sorted by device.");
        panel.Children.Add(UI.Card(UI.Row(Loc.T("Presets zeigen, die mit Live kommen", "Show the presets that come with Live"),
            LivePresetsStatus() is { } presetStatus ? about + "\n" + presetStatus : about,
            UI.Toggle(c.ShowLivePresets, v => { c.ShowLivePresets = v; Changed(); }), minHeight: 80).Setting(SettingID.LivePresets)));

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
        var folderRows = new List<UIElement>();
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
        panel.Children.Add(UI.Card(folderRows.ToArray()).Setting(SettingID.OwnPresets));

        return UI.PageColumn(panel);
    }

    // MARK: Projects

    /// <summary>The folders with Live sets; filled again when they have been read.</summary>
    void FillFolders()
    {
        var settings = Model.Config.ProjectSettings;
        var rows = new StackPanel();
        rows.Children.Add(UI.Row(Loc.T("Projektordner", "Project Folders"),
            Loc.T("Die Schnellsuche findet alle Live-Sets in diesen Ordnern und ihren Unterordnern.", "The quick search finds every Live set in these folders and their subfolders."),
            UI.SmallButton(Loc.T("Ordner hinzufügen …", "Add Folder …"), AddProjectFolders, "\uE710")));
        foreach (var folder in settings.Folders)
        {
            var missing = Model.Projects.Unreachable.Contains(folder);
            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            if (!missing) buttons.Children.Add(UI.IconButton("\uE838", () => ScriptInstaller.OpenClosest(folder), Loc.T("Im Explorer öffnen", "Open in Explorer")));
            buttons.Children.Add(UI.IconButton("\uE711", () =>
            {
                Model.Config.ProjectSettings = Model.Config.ProjectSettings with { Folders = Model.Config.ProjectSettings.Folders.Where(f => f != folder).ToList() };
                Changed();
            }, Loc.T("Aus der Liste nehmen (der Ordner bleibt)", "Take off the list (the folder stays)")));
            var name = System.IO.Path.GetFileName(folder.TrimEnd('\\', '/'));
            rows.Children.Add(UI.Row(name.Length > 0 ? name : folder, missing ? Loc.T("Nicht erreichbar: ", "Not reachable: ") + folder : folder, buttons,
                UI.IconTile(missing ? "\uE7BA" : "\uE8B7", missing ? SettingMarks.Warning : Theme.TextSecondary)));
        }
        if (settings.Folders.Count > 0)
        {
            var shown = Model.Projects.Index.Sets.Count(s => settings.ShowBackups || !s.IsBackup);
            var status = UI.Caption(Model.Projects.IsReading && Model.Projects.Index.Sets.Count == 0
                ? Loc.T("Ordner werden gelesen …", "Reading the folders …")
                : Loc.T($"{Loc.Number(shown)} Live-Sets gefunden", $"{Loc.Number(shown)} Live sets found"));
            status.Margin = new Thickness(0, 4, 0, 12);
            rows.Children.Add(status);
        }
        folders.Content = rows;
    }

    void AddProjectFolders()
    {
        var dialog = new Microsoft.Win32.OpenFolderDialog { Multiselect = true, Title = Loc.T("Ordner mit Live-Sets", "Folder with Live sets") };
        if (dialog.ShowDialog(Window) != true) return;
        foreach (var folder in dialog.FolderNames) AddProjectFolder(folder);
        Changed();
    }

    void AddProjectFolder(string folder)
    {
        var settings = Model.Config.ProjectSettings;
        switch (Projects.Check(folder, settings.Folders))
        {
            case FolderCheck.New:
                Model.Config.ProjectSettings = settings with { Folders = settings.Folders.Append(folder).ToList() };
                break;
            case FolderCheck.AlreadyIn already:
                UI.Tell(Window, Loc.T("Schon dabei", "Already included"), Loc.T($"„{folder}“ ist schon dabei, durch „{already.Folder}“.", $"“{folder}” is already included, through “{already.Folder}”."));
                break;
            case FolderCheck.Contains contains:
                if (!UI.Confirm(Window, Loc.T($"Durch „{System.IO.Path.GetFileName(folder)}“ ersetzen?", $"Replace with “{System.IO.Path.GetFileName(folder)}”?"),
                        Loc.T("Dieser Ordner enthält schon:", "This folder already contains:") + "\n" + string.Join("\n", contains.Folders), Loc.T("Ersetzen", "Replace"))) return;
                Model.Config.ProjectSettings = settings with { Folders = settings.Folders.Where(f => !contains.Folders.Contains(f)).Append(folder).ToList() };
                break;
        }
    }

    /// <summary>What to type to search the projects. Spaces are shown, and typed, as ␣; saved while typing.</summary>
    FrameworkElement TriggerRow()
    {
        var standard = new ProjectSettings().Trigger;
        var box = UI.TextBox(Model.Config.ProjectSettings.TriggerLabel);
        box.Width = 110;
        box.MaxLength = 12;
        box.TextAlignment = TextAlignment.Center;
        var reset = UI.SmallButton(Loc.T("Standard", "Default"), () => box.Text = standard);
        reset.Margin = new Thickness(0, 0, 10, 0);
        var warning = UI.Text("", 12.5, SettingMarks.Warning, wrap: true);
        warning.Margin = new Thickness(0, 0, 0, 12);
        void Update()
        {
            var now = Model.Config.ProjectSettings;
            reset.Visibility = now.Trigger == standard ? Visibility.Collapsed : Visibility.Visible;
            warning.Visibility = now.TriggerHidesPlugins ? Visibility.Visible : Visibility.Collapsed;
            warning.Text = Loc.T($"Plugins, die mit „{now.Trigger}“ anfangen, findest du so nicht mehr. Nimm ein Zeichen wie „/“ oder ein Leerzeichen dazu.",
                                 $"You can't find plugins that start with “{now.Trigger}” this way. Add a character such as “/” or a space.");
        }
        box.TextChanged += (_, _) =>
        {
            if (box.Text.Contains(' '))
            {
                var caret = box.CaretIndex;
                box.Text = box.Text.Replace(' ', '␣');   // comes back here with the new text
                box.CaretIndex = caret;
                return;
            }
            Model.Config.ProjectSettings = Model.Config.ProjectSettings with { Trigger = box.Text.Replace('␣', ' ') };
            Window.WithoutRedraw(Changed);
            Update();
        };
        Update();
        var right = new StackPanel { Orientation = Orientation.Horizontal };
        right.Children.Add(reset);
        right.Children.Add(box);
        var stack = new StackPanel();
        stack.Children.Add(UI.Row(Loc.T("Eingabe für die Projektsuche", "Type to search projects"),
            Loc.T("Tipp das in die leere Schnellsuche, um zu deinen Projekten zu wechseln. ␣ steht für die Leertaste. Leer heißt aus.",
                  "Type this in the empty quick search to switch to your projects. ␣ stands for a space. Empty means off."), right));
        stack.Children.Add(warning);
        return stack;
    }

    string? LivePresetsStatus()
    {
        if (!Model.Config.ShowLivePresets) return null;
        if (Model.IsConnected && (int.TryParse(Model.Hello?.ScriptVersion, out var v) ? v : 0) < 7)
            return Loc.T($"Braucht das neue Live-Script: Aktualisier es unter „{SettingsPage.Connection.Title()}“ und starte Live neu.",
                         $"Needs the new Live script: update it under “{SettingsPage.Connection.Title()}”, then restart Live.");
        if (Model.IsReadingLivePresets) return Loc.T("Live liest sie gerade ein …", "Live is reading them …");
        var count = Model.Catalog.Items.Count(i => i.Source == ItemSource.LivePresets);
        return count == 0 ? null : Loc.T($"{Loc.Number(count)} Presets", $"{Loc.Number(count)} presets");
    }


    void FillResults()
    {
        var q = query.Text.Trim();
        if (q.Length == 0) { results.Content = null; return; }
        var rule = Model.Config.SearchRuleExactly(q);
        var hits = new QuickSearch(Model.Config, Model.SearchIndex, Model.Usage.Counts).Results(q).Take(25).ToList();
        var rows = hits.Select((h, i) =>
        {
            var row = h.Row;
            var key = row.UsageKey;
            var pinned = rule?.Pinned.Contains(key) == true;
            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            if (pinned)
            {
                buttons.Children.Add(UI.IconButton("", () => { Model.Config.MovePinnedSearchResult(key, -1, q); Changed(); }, Loc.T("Höher", "Up")));
                buttons.Children.Add(UI.IconButton("", () => { Model.Config.MovePinnedSearchResult(key, 1, q); Changed(); }, Loc.T("Tiefer", "Down")));
                buttons.Children.Add(UI.SmallButton(Loc.T("Lösen", "Unpin"), () => { Model.Config.UnpinSearchResult(key, q); Changed(); }));
            }
            else buttons.Children.Add(UI.SmallButton(Loc.T("Anpinnen", "Pin"), () => { Model.Config.PinSearchResult(key, q); Changed(); }, ""));
            buttons.Children.Add(UI.IconButton("", () => { Model.Config.HideSearchResult(key, q); Changed(); }, Loc.T("Ausblenden", "Hide")));
            var lead = UI.Text($"{i + 1}", 12.5, pinned ? Theme.Accent : Theme.TextTertiary);
            lead.Width = 22;
            return (UIElement)UI.Row(row.Title, h.Place ?? (row.Source == ItemSource.LivePresets
                ? PluginGrouping.PlaceLabel(new PluginItem(row.Uri, row.Name, row.Source, row.Path))
                : PluginGrouping.FormatLabel(new PluginItem(row.Uri, row.Name, row.Source, row.Path))), buttons, lead, 52);
        }).ToList();
        if (rows.Count == 0) rows.Add(UI.Row(Loc.T("Keine Treffer", "No results"), null, null));
        if (rule is { Hidden.Count: > 0 })
            foreach (var key in rule.Hidden.ToList())
                rows.Add(UI.Row(UsageStats.ReadableName(key), Loc.T("ausgeblendet", "hidden"), UI.SmallButton(Loc.T("Wieder zeigen", "Show again"), () => { Model.Config.UnhideSearchResult(key, q); Changed(); })));
        results.Content = UI.Card(rows.ToArray());
    }
}
