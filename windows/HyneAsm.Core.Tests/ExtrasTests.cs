using System.Text.Json.Nodes;
using HyneAsm.Core.Json;

namespace HyneAsm.Core.Tests;

/// <summary>What the shared fixtures don't cover of track templates, menu links and updates.</summary>
public sealed class ExtrasTests
{
    static readonly EntryResolver.Index Nothing = new(Array.Empty<PluginItem>());

    [Fact]
    public void A_template_survives_the_file_and_a_damaged_one_does_not_break_the_menu()
    {
        var c = LauncherConfig.MakeDefault();
        var fav = c.Categories[0].Id;
        var track = new TrackTemplate(TrackKind.Return, 0xFF94A6, new[] { new TrackSend("Reverb", 0.25) });
        var id = c.AddChain("Verb", Array.Empty<PluginItem>(), fav, track: track);
        var text = SwiftJson.Serialize(c);
        var read = SwiftJson.Deserialize<LauncherConfig>(text);
        Assert.Equal(track, read.FindEntry(id, fav)!.Track);
        Assert.Equal("space", read.FindEntry(id, fav)!.IconID);
        var broken = SwiftJson.Deserialize<LauncherConfig>(text.Replace("\"kind\":\"return\"", "\"kind\":7").Replace("\"level\":0.25", "\"level\":\"x\""));
        Assert.Equal(new TrackTemplate(TrackKind.Midi, 0xFF94A6), broken.FindEntry(id, fav)!.Track);
        c.UpdateChain(id, fav, "Plain", Array.Empty<PluginItem>());
        Assert.Null(c.FindEntry(id, fav)!.Track);
    }

    [Fact]
    public void A_template_without_plugins_can_be_picked_a_chain_without_steps_cannot()
    {
        var index = new SearchIndex(Array.Empty<PluginItem>(), LauncherConfig.MakeDefault(), new HashSet<string>());
        var e = Entry.ChainNamed("Empty", new());
        Assert.False(PanelRow.Special(e, index, null)!.IsAvailable);
        e.Track = new TrackTemplate(TrackKind.Midi);
        Assert.True(PanelRow.Special(e, index, null)!.IsAvailable);
    }

    [Fact]
    public void A_link_brings_the_menu_back()
    {
        var c = LauncherConfig.MakeDefault();
        c.AddEntry(new PluginItem("u:s", "Serum 2", ItemSource.Plugins, new[] { "VST3", "Xfer" }), c.Categories[0].Id);
        var link = MenuLink.Url("Jo", c.Categories);
        Assert.StartsWith(MenuLink.Page + "#", link);
        Assert.DoesNotContain("=", link);
        var menu = MenuLink.Read("  <" + link + ">\n");
        Assert.Equal("Jo", menu.Name);
        Assert.Equal(new[] { "Serum 2" }, menu.Missing(Nothing));
        Assert.Throws<NotAMenuLinkException>(() => MenuLink.Read(link[..^8]));
        Assert.Throws<NotAMenuLinkException>(() => MenuLink.Read(new string('A', 70_000)));
    }

    [Fact]
    public void Adding_a_shared_menu_leaves_the_own_one_alone()
    {
        var c = LauncherConfig.MakeDefault();
        c.Categories[1].TrackTypes = new() { TrackType.Audio };
        var shared = new SharedMenu("Jo", LauncherConfig.MakeDefault().Categories);
        shared.Categories[1].TrackTypes = new() { TrackType.Audio };
        c.Add(shared, Nothing);
        Assert.Equal(new[] { "Favorites", "Instruments", "Effects", "Favorites (Jo)", "Instruments 2", "Effects 2" }, c.Categories.Select(x => x.Name));
        Assert.Single(c.Categories, x => x.IsFavorites);
        Assert.Single(c.Categories, x => x.TrackTypes != null);
        Assert.Equal(6, c.Categories.Select(x => x.Id).Distinct().Count());
        c.ReplaceMenu(shared, Nothing);
        Assert.Equal(3, c.Categories.Count);
    }

    [Fact]
    public void An_action_named_like_a_plugin_stays_an_action()
    {
        var undo = new Entry(new LiveAction(LiveActionKind.Undo));
        var plugin = new PluginItem("u:x", undo.Name, ItemSource.Plugins, Array.Empty<string>());
        var menu = new SharedMenu("", new() { new Category("A", entries: new() { undo }) });
        Assert.Equal("", menu.Resolved(new EntryResolver.Index(new[] { plugin }))[0].Entries[0].Uri);
    }

    [Fact]
    public void Looking_for_updates_is_on_and_only_stored_when_off()
    {
        var c = LauncherConfig.MakeDefault();
        Assert.True(c.ChecksForUpdates);
        Assert.DoesNotContain("updateCheck", SwiftJson.Serialize(c));
        c.ChecksForUpdates = false;
        Assert.False(SwiftJson.Deserialize<LauncherConfig>(SwiftJson.Serialize(c)).ChecksForUpdates);
    }

    [Fact]
    public async Task The_client_sends_a_template_and_reads_a_track()
    {
        var server = new FakeBridgeServer();
        server.Start();
        JsonObject? got = null;
        server.Respond = r =>
        {
            if ((string?)r["cmd"] == "read_track")
                return FakeBridgeServer.Ok(r, JsonNode.Parse("""{"name":"Bus","kind":"audio","color":255,"sends":[{"name":"Verb","level":0.5}],"devices":[{"name":"EQ","device":"EQ Eight","plugin":false}]}""")!.AsObject());
            got = r;
            return FakeBridgeServer.Ok(r, new JsonObject());
        };
        using var client = new BridgeClient(port: server.Port);
        client.Start();
        Assert.True(await FakeBridgeServer.WaitUntil(() => client.IsConnected));
        await client.NewTrack(new TrackTemplate(TrackKind.Audio, 255, new[] { new TrackSend("Verb", 0.5) }), "Vocal", new[] { "u:q3" }, new[] { true });
        Assert.Equal("""{"cmd":"new_track","kind":"audio","name":"Vocal","uris":["u:q3"],"sends":[{"name":"Verb","level":0.5}],"color":255,"fold":[true]}""",
            new JsonObject(got!.Where(p => p.Key != "id").Select(p => KeyValuePair.Create(p.Key, p.Value?.DeepClone()))).ToJsonString());
        var track = await client.ReadTrack();
        Assert.Equal(new TrackTemplate(TrackKind.Audio, 255, new[] { new TrackSend("Verb", 0.5) }), track.Template);
        Assert.Equal("EQ Eight", track.Devices[0].DeviceName);
        client.Stop();
        server.Stop();
    }
}
