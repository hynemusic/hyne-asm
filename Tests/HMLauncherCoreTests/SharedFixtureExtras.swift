import XCTest
@testable import HMLauncherCore

/// Shared-fixture handlers for menu links, track templates and updates
/// (C#: windows/HyneAsm.Core.Tests/Fixtures.Extras.cs).
extension SharedFixtureTests {
    /// `{name, categories}` → the text inside the link, `{link, installed?}` → what is read from it, and what is missing.
    static func menuLink(_ input: JSONValue) throws -> JSONValue {
        if let categories = input["categories"] {
            let payload = MenuLink.payload(name: try string(input["name"]), categories: try decode([HMLauncherCore.Category].self, categories))
            return .string(utf8(payload))
        }
        guard let menu = try? MenuLink.read(try string(input["link"])) else { return .null }
        let index = EntryResolver.Index(try input["installed"].map { try decode([PluginItem].self, $0) } ?? [])
        return .object(["name": .string(menu.name), "missing": .array(menu.missing(in: index).map(JSONValue.string)),
                        "payload": .string(utf8(MenuLink.payload(name: menu.name, categories: menu.categories))),
                        "uris": .array(menu.resolved(in: index).flatMap(\.entries).flatMap { $0.children ?? [$0] }
                            .flatMap { e in e.chain.map { $0.map(\.uri) } ?? [e.uri] }.map(JSONValue.string))])
    }

    /// `{devices, items}` → addresses of the found devices, names of the missing ones.
    static func trackSteps(_ input: JSONValue) throws -> JSONValue {
        let reading = try decode(TrackReading.self, .object(["name": .string("T"), "kind": .string("audio"), "sends": .array([]), "devices": input["devices"] ?? .array([])]))
        let found = reading.steps(in: try decode([PluginItem].self, input["items"] ?? .array([])))
        return .object(["steps": .array(found.steps.map { .string($0.uri) }), "missing": .array(found.missing.map(JSONValue.string))])
    }

    /// `{releases, platform, current}` → the update offered, or null.
    static func updatesNewest(_ input: JSONValue) throws -> JSONValue {
        let json = try JSONEncoder().encode(input["releases"] ?? .null)
        let found: AppUpdate?
        do { found = try Updates.newest(in: json, for: try string(input["platform"]) == "mac" ? .mac : .windows, current: try string(input["current"])) } catch { return .string("error") }
        guard let u = found else { return .null }
        return .object(["version": .string(u.version), "notes": .array(u.notes.map(JSONValue.string)), "download": .string(u.download.absoluteString),
                        "file": .string(u.fileName), "sha256": .string(u.sha256), "size": .number(Double(u.size)), "page": .string(u.page.absoluteString)])
    }
}
