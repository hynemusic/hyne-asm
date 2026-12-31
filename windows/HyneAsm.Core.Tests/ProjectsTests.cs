using HyneAsm.Core.Json;

namespace HyneAsm.Core.Tests;

/// <summary>Twin of ProjectsTests.swift.</summary>
[Collection(LocCollection.Name)]
public sealed class ProjectsTests : IDisposable
{
    readonly string root = Path.Combine(Path.GetTempPath(), "hyne-projects-" + Guid.NewGuid());
    public ProjectsTests() => Directory.CreateDirectory(root);
    public void Dispose() => Directory.Delete(root, true);

    string At(params string[] parts) => Path.Combine(parts.Prepend(root).ToArray());
    string Folder(params string[] parts) => Directory.CreateDirectory(At(parts)).FullName;
    void File_(string path, double age = 0)
    {
        var full = At(path.Split('/'));
        Directory.CreateDirectory(Path.GetDirectoryName(full)!);
        File.WriteAllText(full, "");
        File.SetLastWriteTimeUtc(full, DateTime.UtcNow.AddDays(-age));
    }
    string[] Names(string query, bool backups = false) =>
        new ProjectIndex(Projects.Scan(new[] { root }).Sets).Search(query, backups).Select(s => s.Name).ToArray();

    static void IsIn(string expected, FolderCheck check) => Assert.Equal(new FolderCheck.AlreadyIn(expected), check);

    [Fact]
    public void Same_folder_twice_also_spelled_differently()
    {
        var sets = Folder("Sets");
        Assert.IsType<FolderCheck.New>(Projects.Check(sets, Array.Empty<string>()));
        IsIn(sets, Projects.Check(sets, new[] { sets }));
        IsIn(sets, Projects.Check(sets + Path.DirectorySeparatorChar, new[] { sets }));
        IsIn(sets, Projects.Check(Path.Combine(sets, "..", "Sets"), new[] { sets }));
        if (OperatingSystem.IsWindows()) IsIn(sets, Projects.Check(At("sets"), new[] { sets }));
    }

    [Fact]
    public void Same_folder_through_link()
    {
        if (OperatingSystem.IsWindows()) return;   // making links needs extra rights there
        var sets = Folder("Sets");
        var inside = Folder("Sets", "A");
        var link = At("Link");
        Directory.CreateSymbolicLink(link, sets);
        IsIn(sets, Projects.Check(link, new[] { sets }));
        IsIn(link, Projects.Check(sets, new[] { link }));
        IsIn(sets, Projects.Check(Path.Combine(link, "A"), new[] { sets }));
        IsIn(link, Projects.Check(inside, new[] { link }));
    }

    [Fact]
    public void Folder_inside_and_around_existing()
    {
        string a = Folder("Sets", "A"), b = Folder("Sets", "B"), sets = At("Sets");
        IsIn(sets, Projects.Check(a, new[] { sets }));
        Assert.Equal(new[] { a, b }, Assert.IsType<FolderCheck.Contains>(Projects.Check(sets, new[] { a, b })).Folders);
        Assert.Equal(new[] { a }, Assert.IsType<FolderCheck.Contains>(Projects.Check(Path.GetPathRoot(a)!, new[] { a })).Folders);
    }

    [Fact]
    public void Similar_name_is_not_inside()
    {
        string sets = Folder("Sets"), other = Folder("Sets 2");
        Assert.IsType<FolderCheck.New>(Projects.Check(other, new[] { sets }));
        Assert.IsType<FolderCheck.New>(Projects.Check(sets, new[] { other }));
    }

    [Fact]
    public void Finds_sets_in_subfolders_only()
    {
        File_("Demos/Summer Project/Summer.als");
        File_("Demos/Summer Project/Samples/kick.wav");
        File_("Demos/.hidden/Old.als");
        File_("Demos/Summer Project/._Summer.als");
        Assert.Equal(new[] { "Summer" }, Names(""));
        var set = Projects.Scan(new[] { root }).Sets[0];
        Assert.Equal("Summer Project", set.Project);
        Assert.EndsWith(Path.Combine("Demos", "Summer Project", "Summer.als"), set.Path);
    }

    [Fact]
    public void Project_is_the_folder_Live_made()
    {
        File_("Summer Project/Versions/Summer 2.als");
        File_("Loose/Idea.als");
        File_("Summer Project/Backup/Summer [2026-01-01 120000].als");
        Assert.Equal(new[] { "Loose", "Summer Project", "Summer Project" },
            Projects.Scan(new[] { root }).Sets.OrderBy(s => s.Name, StringComparer.Ordinal).Select(s => s.Project));
    }

    [Fact]
    public void File_listed_once()
    {
        File_("Sets/A/Song.als");
        Assert.Single(Projects.Scan(new[] { root, At("Sets"), root }).Sets);
    }

    [Fact]
    public void Same_name_in_two_places_listed_twice()
    {
        File_("A/Song.als"); File_("B/Song.als"); File_("B/Other.als");
        var index = new ProjectIndex(Projects.Scan(new[] { root }).Sets);
        var found = index.Search("song", false);
        Assert.Equal(2, found.Count);
        Assert.All(found, s => Assert.True(index.NeedsPath(s)));
        Assert.False(index.NeedsPath(index.Search("other", false)[0]));
    }

    [Fact]
    public void Backup_hidden_and_shown()
    {
        File_("Song Project/Song.als"); File_("Song Project/Backup/Song [2026].als", 1);
        Assert.Equal(new[] { "Song" }, Names("song"));
        Assert.Equal(new[] { "Song", "Song [2026]" }, Names("song", backups: true));
    }

    [Fact]
    public void Folder_called_backup_itself_is_not_hidden()
    {
        File_("Backup/Song.als");
        Assert.Single(new ProjectIndex(Projects.Scan(new[] { At("Backup") }).Sets).Search("", false));
    }

    [Fact]
    public void Newest_first_without_text()
    {
        File_("Old.als", 9); File_("New.als", 1); File_("Mid.als", 4);
        Assert.Equal(new[] { "New", "Mid", "Old" }, Names(""));
    }

    [Fact]
    public void Name_before_project_then_newest()
    {
        File_("Summer Project/Idea.als"); File_("X/Summer Nights.als", 5); File_("Y/Summer Demo.als", 2);
        Assert.Equal(new[] { "Summer Demo", "Summer Nights", "Idea" }, Names("summer"));
        Assert.Equal(new[] { "Idea" }, Names("summer idea"));
        Assert.Empty(Names("winter"));
    }

    [Fact]
    public void Missing_drive_is_reported()
    {
        File_("Sets/Song.als");
        var gone = At("not-there");
        var (sets, unreachable) = Projects.Scan(new[] { At("Sets"), gone });
        Assert.Equal(new[] { gone }, unreachable);
        Assert.Equal("Song", Assert.Single(sets).Name);
        IsIn(gone, Projects.Check(Path.Combine(gone, "A"), new[] { gone }));
    }

    [Fact]
    public void Defaults_left_out_of_file()
    {
        var c = LauncherConfig.MakeDefault();
        Assert.Equal("  ", c.ProjectSettings.Trigger);
        c.ProjectSettings = new();
        Assert.DoesNotContain("projects", SwiftJson.Serialize(c));
        c.ProjectSettings = new() { Folders = { "/a" }, Trigger = "" };
        Assert.Equal(c.ProjectSettings, SwiftJson.Deserialize<LauncherConfig>(SwiftJson.Serialize(c)).ProjectSettings);
        Assert.Equal("  ", SwiftJson.Deserialize<ProjectSettings>("{\"folders\":[\"/a\"]}").Trigger);
    }

    [Fact]
    public void Trigger_label_and_warning()
    {
        static ProjectSettings S(string t) => new() { Trigger = t };
        Assert.Equal("␣␣", S("  ").TriggerLabel);
        Assert.Equal("p␣", S("p ").TriggerLabel);
        Assert.All(new[] { "  ", "/", "p ", "" }, t => Assert.False(S(t).TriggerHidesPlugins));
        Assert.All(new[] { "p", "p1", "ö" }, t => Assert.True(S(t).TriggerHidesPlugins));
    }

    [Fact]
    public void Shortcut_has_an_owner()
    {
        var c = LauncherConfig.MakeDefault();
        Assert.False(c.IsSearchProjectsShortcut(35, ModifierSet.Ctrl));
        c.ProjectSettings = new() { Keys = { new KeyCombo(35, ModifierSet.Ctrl) } };
        Assert.True(c.IsSearchProjectsShortcut(35, ModifierSet.Ctrl));
        Assert.Equal(Loc.T("Projekte durchsuchen", "Search projects"), c.ShortcutOwner(new KeyCombo(35, ModifierSet.Ctrl)));
    }

    // Switching in the quick search

    static LiveSet Set(string name, int age = 0) => new($"/s/{name}.als", name, "P", new DateTime(2026, 1, 9).AddDays(-age), false);
    static QuickSearchState State(string trigger = "  ", QuickSearchMode mode = QuickSearchMode.Plugins, bool folder = true)
    {
        var settings = new ProjectSettings { Trigger = trigger };
        if (folder) settings.Folders.Add("/s");
        var items = new[] { new PluginItem("q:fab", "FabFilter", ItemSource.Plugins, new[] { "VST3" }) };
        var config = LauncherConfig.MakeDefault();
        return new(new QuickSearch(config, new SearchIndex(items, config, new HashSet<string>()), new Dictionary<string, int>()),
            new ProjectIndex(new[] { Set("Summer"), Set("Winter", 1) }), settings, mode);
    }
    static void Type(QuickSearchState s, string text) { foreach (var c in text) s.Handle(PanelKey.OfCharacter(c.ToString())); }
    static PanelAction Press(QuickSearchState s, PanelKeyKind kind) => s.Handle(PanelKey.Of(kind));
    static string[] Found(QuickSearchState s) => s.SetResults.Select(r => r.Name).ToArray();

    [Fact]
    public void Two_spaces_switch_in_empty_field()
    {
        var s = State();
        Type(s, " ");
        Assert.Equal(QuickSearchMode.Plugins, s.Mode);
        Type(s, " ");
        Assert.Equal(QuickSearchMode.Projects, s.Mode);
        Assert.Equal("", s.Query);
        Assert.Equal(new[] { "Summer", "Winter" }, Found(s));
        Type(s, "win");
        Assert.Equal(new[] { "Winter" }, Found(s));
    }

    [Fact]
    public void Fab_with_two_spaces_stays_with_plugins()
    {
        var s = State();
        Type(s, "fab  ");
        Assert.Equal(QuickSearchMode.Plugins, s.Mode);
        Assert.Equal("fab  ", s.Query);
        for (var i = 0; i < 3; i++) Press(s, PanelKeyKind.Left);
        Type(s, "  ");
        Assert.Equal(QuickSearchMode.Plugins, s.Mode);
    }

    [Fact]
    public void Deleting_down_to_the_trigger_does_not_switch()
    {
        var s = State();
        Type(s, " x");
        Press(s, PanelKeyKind.Left);
        Type(s, " ");
        Press(s, PanelKeyKind.DeleteForward);
        Assert.Equal("  ", s.Query);
        Assert.Equal(QuickSearchMode.Plugins, s.Mode);
    }

    [Fact]
    public void Own_trigger()
    {
        var slash = State("/");
        Type(slash, "/");
        Assert.Equal(QuickSearchMode.Projects, slash.Mode);
        var p = State("p ");
        Type(p, "p");
        Assert.Equal(QuickSearchMode.Plugins, p.Mode);
        Type(p, " ");
        Assert.Equal(QuickSearchMode.Projects, p.Mode);
        var digit = State("1");
        digit.Handle(PanelKey.OfDigit(1));
        Assert.Equal(QuickSearchMode.Projects, digit.Mode);
    }

    [Fact]
    public void Empty_trigger_never_switches_and_has_no_hint()
    {
        var s = State("");
        Assert.Null(s.Hint);
        Type(s, "  ");
        Assert.Equal(QuickSearchMode.Plugins, s.Mode);
    }

    [Fact]
    public void Hint_only_in_the_empty_plugin_field()
    {
        var s = State();
        Assert.Equal("␣␣", s.Hint);
        Type(s, "a");
        Assert.Null(s.Hint);
        Assert.Null(State(mode: QuickSearchMode.Projects).Hint);
    }

    [Fact]
    public void Backspace_in_empty_project_field_goes_back()
    {
        var s = State(mode: QuickSearchMode.Projects);
        Type(s, "w");
        Press(s, PanelKeyKind.Backspace);
        Assert.Equal(QuickSearchMode.Projects, s.Mode);
        Press(s, PanelKeyKind.Backspace);
        Assert.Equal(QuickSearchMode.Plugins, s.Mode);
        Type(s, "fab");
        Assert.Equal("FabFilter", s.Results[0].Row.Title);
    }

    [Fact]
    public void Return_opens_highlighted_set()
    {
        var s = State(mode: QuickSearchMode.Projects);
        Press(s, PanelKeyKind.Down);
        var action = Press(s, PanelKeyKind.ReturnKey);
        Assert.Equal(PanelActionKind.OpenSet, action.Kind);
        Assert.Equal("Winter", action.Set!.Name);
        Type(s, "zzz");
        Assert.Equal(PanelActionKind.None, Press(s, PanelKeyKind.ReturnKey).Kind);
    }

    [Fact]
    public void Two_spaces_in_the_project_search_are_just_text()
    {
        var s = State(mode: QuickSearchMode.Projects);
        Type(s, "  ");
        Assert.Equal(QuickSearchMode.Projects, s.Mode);
        Assert.Equal("  ", s.Query);
    }

    [Fact]
    public void No_folder_offers_to_choose_one()
    {
        var s = State(mode: QuickSearchMode.Projects, folder: false);
        Assert.True(s.NeedsProjectFolder);
        Assert.Empty(s.SetResults);
        Assert.Equal(PanelActionKind.ChooseProjectFolder, Press(s, PanelKeyKind.ReturnKey).Kind);
    }

    [Fact]
    public void New_list_keeps_typed_text()
    {
        var s = State(mode: QuickSearchMode.Projects);
        Type(s, "aut");
        s.Update(new ProjectIndex(new[] { Set("Autumn") }));
        Assert.Equal("aut", s.Query);
        Assert.Equal(new[] { "Autumn" }, Found(s));
    }
}
