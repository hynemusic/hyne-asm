using System.Text.Json;
using System.Text.Json.Nodes;
using HyneAsm.Core.Json;

namespace HyneAsm.Core.Tests;

/// <summary>Fixture handlers for menu links, track templates and updates (Swift: SharedFixtureExtras.swift).</summary>
public static partial class Fixtures
{
    static JsonNode? MenuLinkOp(JsonNode? input)
    {
        if (input!["categories"] is { } categories) return MenuLink.Payload(Str(input["name"]), Decode<List<Category>>(categories));
        SharedMenu menu;
        try { menu = MenuLink.Read(Str(input["link"])); } catch (NotAMenuLinkException) { return null; }
        var index = new EntryResolver.Index(input["installed"] is { } i ? Decode<List<PluginItem>>(i) : new List<PluginItem>());
        return new JsonObject
        {
            ["name"] = menu.Name, ["missing"] = Strings(menu.Missing(index)), ["payload"] = MenuLink.Payload(menu.Name, menu.Categories),
            ["uris"] = Strings(menu.Resolved(index).SelectMany(c => c.Entries).SelectMany(e => e.Children ?? new List<Entry> { e })
                .SelectMany(e => e.Chain?.Select(s => s.Uri).ToList() ?? new List<string> { e.Uri })),
        };
    }

    static JsonNode? TrackSteps(JsonNode? input)
    {
        var reading = Decode<TrackReading>(new JsonObject
        {
            ["name"] = "T", ["kind"] = "audio", ["sends"] = new JsonArray(), ["devices"] = input!["devices"]?.DeepClone() ?? new JsonArray(),
        });
        var (steps, missing) = reading.StepsIn(Decode<List<PluginItem>>(input["items"] ?? new JsonArray()));
        return new JsonObject { ["steps"] = Strings(steps.Select(s => s.Uri)), ["missing"] = Strings(missing) };
    }

    static JsonNode? UpdatesNewest(JsonNode? input)
    {
        AppUpdate? u;
        try { u = Updates.Newest(input!["releases"]?.ToJsonString() ?? "null", Str(input["platform"]) == "mac" ? UpdatePlatform.Mac : UpdatePlatform.Windows, Str(input["current"])); }
        catch (JsonException) { return "error"; }
        return u == null ? null : new JsonObject
        {
            ["version"] = u.Version, ["notes"] = Strings(u.Notes), ["download"] = u.Download.OriginalString, ["file"] = u.FileName,
            ["sha256"] = u.Sha256, ["size"] = u.Size, ["page"] = u.Page.OriginalString,
        };
    }
}
