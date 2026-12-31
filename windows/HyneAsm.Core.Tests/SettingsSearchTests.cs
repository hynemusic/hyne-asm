namespace HyneAsm.Core.Tests;

/// <summary>Same cases as Tests/HMLauncherCoreTests/SettingsSearchTests.swift.</summary>
[Collection(LocCollection.Name)]
public class SettingsSearchTests : IDisposable
{
    readonly Language before = Loc.Language;
    public SettingsSearchTests() => Loc.Language = Language.En;
    public void Dispose() => Loc.Language = before;

    static SettingID? First(string query) => SettingsSearch.Results(query).FirstOrDefault()?.Id;

    [Fact]
    public void Pages_in_order_with_groups()
    {
        Assert.Equal(new[] { "Library", "Profiles", "Appearance", "Open & Shortcuts", "Insert & Windows", "Search & Projects", "Stats", "Connection" },
            Enum.GetValues<SettingsPage>().Select(p => p.Title()));
        Assert.Equal(new[] { "Your Menu", "In Live", "App" }, Enum.GetValues<SettingsGroup>().Select(g => g.Title()));
        Assert.Equal(Enum.GetValues<SettingsPage>(), Enum.GetValues<SettingsGroup>().SelectMany(g => g.Pages()));
        Assert.Equal(new[] { 3, 3, 2 }, Enum.GetValues<SettingsGroup>().Select(g => g.Pages().Count()));
    }

    [Fact]
    public void Stream_finds_stream_deck() =>
        Assert.Equal(new[] { SettingID.StreamDeck, SettingID.StreamDeckLinks }, SettingsSearch.Results("stream").Select(i => i.Id).Order());

    [Fact]
    public void Collapse_finds_insert_folded()
    {
        Assert.Equal(SettingID.InsertFolded, First("collapse"));
        Assert.NotNull(SettingsSearch.Results("collapse")[0].RightClickHint);
    }

    [Fact]
    public void German_words_work_in_english()
    {
        Assert.Equal(SettingID.ProjectFolders, First("projektordner"));
        Assert.Equal(SettingID.Language, First("sprache"));
        Loc.Language = Language.De;
        Assert.Equal(SettingID.ProjectFolders, First("project folders"));
        Assert.Equal("Projektordner", SettingsSearch.Results("projektordner")[0].Title);
    }

    [Fact]
    public void Small_typo() => Assert.Equal(SettingID.Abbreviations, First("abreviations"));

    [Fact]
    public void No_match()
    {
        Assert.Empty(SettingsSearch.Results("qqxz"));
        Assert.Empty(SettingsSearch.Results("  "));
    }

    [Fact]
    public void Every_setting_has_an_entry_and_finds_itself()
    {
        Assert.Equal(Enum.GetValues<SettingID>().Where(i => i != SettingID.ClickPermission), SettingsSearch.All.Select(i => i.Id));
        foreach (var info in SettingsSearch.All)
            foreach (var name in new[] { info.En, info.De })
                Assert.True(SettingsSearch.Results(name).Take(3).Any(i => i.Id == info.Id), name);
    }

    /// <summary>The jump needs the marker on the page itself.</summary>
    [Fact]
    public void Every_setting_is_marked_in_the_app()
    {
        var code = string.Concat(Directory.GetFiles(Path.Combine(Fixtures.RepoRoot(), "windows", "HyneAsm.App", "Settings"), "*.cs").Select(File.ReadAllText));
        Assert.Empty(SettingsSearch.All.Where(i => i.RightClickHint == null && !code.Contains($".Setting(SettingID.{i.Id})")).Select(i => i.Id));
    }

    [Fact]
    public void Restoring_plugin_window_keys_keeps_the_quick_search()
    {
        var c = LauncherConfig.MakeDefault();
        var own = new List<KeyCombo> { new(35, ModifierSet.Ctrl) };
        var defaults = ShortcutSettings.Default;
        c.Shortcuts.QuickSearch = own.ToList(); c.Shortcuts.NextProfile = own.ToList(); c.Shortcuts.CloseAll = own.ToList(); c.Shortcuts.CloseFocused = own[0];
        c.PluginWindowSettings = c.PluginWindowSettings with { XyClick = false, OpenAll = own.ToList() };
        c.ResetPluginWindowKeys(defaults);
        Assert.Equal(own, c.Shortcuts.QuickSearch);
        Assert.Equal(own, c.Shortcuts.NextProfile);
        Assert.False(c.PluginWindowSettings.XyClick);
        Assert.Equal(defaults.CloseAll, c.Shortcuts.CloseAll);
        Assert.Equal(defaults.CloseFocused, c.Shortcuts.CloseFocused);
        Assert.Empty(c.PluginWindowSettings.OpenAll);
    }
}
