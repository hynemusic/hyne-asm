using System.Text.Json.Nodes;
using HyneAsm.Core.Json;

namespace HyneAsm.Core.Tests;

/// <summary>Twin of InsertStyleTests.swift.</summary>
public class InsertStyleTests
{
    static readonly InsertStyle None = new(), Fold = new(fold: true), Closed = new(keepClosed: true);
    static readonly PluginItem Console = new("u:c1", "Console 1", ItemSource.Plugins, new[] { "VST3", "Softube" });
    static readonly PluginItem ConsoleAU = new("u:c1au", "Console 1", ItemSource.Plugins, new[] { "AUv2", "Softube" });
    static readonly PluginItem Diva = new("u:diva", "Diva", ItemSource.Plugins, new[] { "VST3", "u-he" });
    static readonly PluginItem[] All = { Console, ConsoleAU, Diva };
    static readonly SearchIndex Index = new(All, LauncherConfig.MakeDefault());
    static string Key => Index.UsageKeyOf(Console.Uri, Console.Source);

    /// <summary>Favorites: Diva, folder "Strips" with Console 1.</summary>
    static (LauncherConfig Config, Guid Category, Guid Folder) Menu()
    {
        var c = LauncherConfig.MakeDefault();
        c.AddEntry(Diva, c.FavoritesID);
        var folder = c.AddFolder("Strips", c.FavoritesID);
        c.AddEntry(Console, c.FavoritesID, folder);
        return (c, c.FavoritesID, folder);
    }
    static PanelState Panel(LauncherConfig c) => new(c, All);
    static InsertStyle[] Styles(LauncherConfig c, PanelRow row) => c.InsertStylesFor(row, Index).ToArray();
    static PanelRow Quick(LauncherConfig c, string text) => new QuickSearch(c, All, new Dictionary<string, int>()).Results(text)[0].Row;

    [Fact]
    public void No_tick_means_no_style()
    {
        var (c, _, folder) = Menu();
        Assert.Equal(new[] { None }, Styles(c, Panel(c).Rows[0]));
        Assert.Equal(new[] { None }, Styles(c, Panel(c).FolderRows(folder)[0]));
    }

    [Fact]
    public void Plugin_tick_applies_everywhere_and_to_all_formats()
    {
        var (c, _, folder) = Menu();
        c.SetInsertStyle(Fold, new[] { Key });
        Assert.Equal(new[] { Fold }, Styles(c, Panel(c).FolderRows(folder)[0]));
        Assert.Equal(new[] { Fold }, Styles(c, Quick(c, "console")));
        c.AddChain("Mix", new[] { Diva, Console }, c.FavoritesID);
        Assert.Equal(new[] { None, Fold }, Styles(c, Panel(c).Rows[^1]));
        Assert.Equal(Fold, c.InsertStyleOf(ConsoleAU.Uri, Index));
    }

    [Fact]
    public void Folder_tick_only_from_the_folder()
    {
        var (c, _, folder) = Menu();
        c.SetInsertStyle(Fold, folder);
        Assert.Equal(new[] { Fold }, Styles(c, Panel(c).FolderRows(folder)[0]));
        var open = Panel(c);
        open.OpenFolder(folder);
        Assert.Equal(new[] { Fold }, Styles(c, open.Rows[0]));
        Assert.Equal(new[] { None }, Styles(c, Panel(c).Rows[0]));
    }

    [Fact]
    public void Folder_and_category_ticks_are_ignored_in_searches()
    {
        var (c, category, folder) = Menu();
        c.SetInsertStyle(Fold, folder);
        c.SetInsertStyle(Closed, category);
        var s = Panel(c);
        foreach (var ch in "console") s.Handle(PanelKey.OfCharacter(ch.ToString()));
        Assert.Equal(new[] { None }, Styles(c, s.Rows[0]));
        Assert.Equal(new[] { None }, Styles(c, Quick(c, "console")));
    }

    [Fact]
    public void Category_tick_includes_its_folders_and_ticks_add_up()
    {
        var (c, category, folder) = Menu();
        c.SetInsertStyle(Closed, category);
        Assert.Equal(new[] { Closed }, Styles(c, Panel(c).Rows[0]));
        Assert.Equal(new[] { Closed }, Styles(c, Panel(c).FolderRows(folder)[0]));
        c.SetInsertStyle(Fold, new[] { Key });
        Assert.Equal(new[] { new InsertStyle(true, true) }, Styles(c, Panel(c).FolderRows(folder)[0]));
    }

    [Fact]
    public void Chain_step_tick_only_that_step()
    {
        var c = LauncherConfig.MakeDefault();
        var id = c.AddChain("Mix", new[] { Console, Diva }, c.FavoritesID, styles: new[] { Fold });
        Assert.Equal(new[] { Fold, None }, Styles(c, Panel(c).Rows[0]));
        Assert.Equal(new[] { Fold, None }, Styles(c, Quick(c, "mix")));
        c.UpdateChain(id, c.FavoritesID, "Mix", new[] { Diva }, Array.Empty<InsertStyle>());
        Assert.Equal(new[] { None }, Styles(c, Panel(c).Rows[0]));
    }

    [Fact]
    public void Stored_only_when_set()
    {
        var (c, _, folder) = Menu();
        Assert.DoesNotContain("insertStyle", SwiftJson.Serialize(c));
        Assert.DoesNotContain("chainStyles", SwiftJson.Serialize(c));
        c.SetInsertStyle(Fold, folder);
        c.SetInsertStyle(Closed, new[] { Key });
        var back = SwiftJson.Clone(c);
        Assert.Equal(Closed, back.InsertStyleOf(Key));
        Assert.Equal(Fold, back.FindEntry(folder, c.FavoritesID)!.InsertStyle);
        c.SetInsertStyle(None, folder);
        c.SetInsertStyle(None, new[] { Key });
        Assert.DoesNotContain("insertStyle", SwiftJson.Serialize(c));
    }

    [Fact]
    public void List_of_everything_with_a_tick()
    {
        var (c, category, folder) = Menu();
        Assert.Empty(c.StyledItems(Index));
        c.SetInsertStyle(Fold, new[] { Key });
        c.SetInsertStyle(Fold, category);
        c.SetInsertStyle(Closed, folder);
        c.AddChain("Mix", new[] { Console, Diva }, category, styles: new[] { None, Closed });
        Assert.Equal(new[] { "Console 1", "Favorites", "Strips", "Mix" }, c.StyledItems(Index).Select(i => i.Title));
        Assert.Equal(new[] { Fold, Fold, Closed, Closed }, c.StyledItems(Index).Select(i => i.Style));
    }

    [Fact]
    public void Styled_plugin_that_is_gone_still_has_a_readable_name()
    {
        var (c, _, _) = Menu();
        c.SetInsertStyle(Closed, new[] { "plugins|massive x" });
        Assert.Equal(new[] { "Massive X" }, c.StyledItems(Index).Select(i => i.Title));
    }

    [Fact]
    public void Damaged_tick_is_no_tick()
    {
        var (c, _, folder) = Menu();
        c.SetInsertStyle(Fold, folder);
        var node = JsonNode.Parse(SwiftJson.Serialize(c))!;
        node["categories"]![0]!["entries"]![1]!["insertStyle"] = "yes";
        Assert.Equal(None, SwiftJson.Deserialize<LauncherConfig>(node.ToJsonString())!.FindEntry(folder, c.FavoritesID)!.InsertStyle);
    }

    [Fact]
    public void Menu_ticks_one_of_the_two_and_shows_it_only_when_all_have_it()
    {
        var (c, category, folder) = Menu();
        var row = c.FindEntry(folder, category)!;
        var targets = StyleTarget.Of(new[] { row, row.Children![0] }, Index);
        c.SetInsertStyle(StyleTick.Fold, true, targets);
        Assert.True(c.HasInsertStyle(StyleTick.Fold, targets));
        c.SetInsertStyle(StyleTick.KeepClosed, true, new[] { targets[1] });
        c.SetInsertStyle(StyleTick.Fold, false, new[] { targets[1] });
        Assert.Equal(Closed, c.InsertStyleOf(Key));
        Assert.Equal(Fold, c.FindEntry(folder, category)!.InsertStyle);
        Assert.False(c.HasInsertStyle(StyleTick.Fold, targets));
        Assert.False(c.HasInsertStyle(StyleTick.Fold, Array.Empty<StyleTarget>()));
    }

    [Fact]
    public void Keep_closed_is_only_for_plugins_and_places()
    {
        var eq = new PluginItem("u:eq", "EQ Eight", ItemSource.AudioEffects, Array.Empty<string>());
        var targets = StyleTarget.Of(new[] { new Entry(eq), new Entry(Diva), Entry.SeparatorNamed(), Entry.ChainNamed("C", new() { Diva }) },
            new SearchIndex(new[] { eq, Diva }, LauncherConfig.MakeDefault()));
        Assert.Equal(new[] { false, true }, targets.Select(t => t.HasWindow));
        var c = LauncherConfig.MakeDefault();
        c.SetInsertStyle(StyleTick.KeepClosed, true, targets);
        Assert.Single(c.InsertStyles!);
        Assert.True(c.HasInsertStyle(StyleTick.KeepClosed, targets));
        Assert.True(StyleTarget.Place(Guid.NewGuid()).HasWindow);
    }

    [Fact]
    public void Chain_draft_keeps_ticks_with_their_steps()
    {
        var d = new ChainDraft(new[] { Console, Diva }, new[] { Fold });
        d.Move(0, 1);
        Assert.Equal(new[] { "Diva", "Console 1" }, d.Steps.Select(s => s.Name));
        Assert.Equal(new[] { None, Fold }, d.Styles);
        d.Append(Diva);
        Assert.Equal(new[] { None, Fold, None }, d.Styles);
        d.Remove(1);
        Assert.Equal(new[] { None, None }, d.Styles);
        d.Move(0, -1);
        Assert.Equal(2, d.Steps.Count);
    }
}
