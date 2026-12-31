import CryptoKit
import Foundation

/// A newer version on GitHub, ready to download.
public struct AppUpdate: Equatable, Sendable {
    public let version: String
    /// What's new, one line each.
    public let notes: [String]
    public let download: URL
    public let fileName: String
    /// Checksum GitHub worked out when the file was uploaded.
    public let sha256: String
    public let size: Int
    public let page: URL
}

/// Finds newer versions in GitHub's list of releases.
public enum Updates {
    public enum Platform: Sendable { case mac, windows }

    /// The newest releases (Mac and Windows have their own, so both are in the list).
    public static let list = URL(string: "https://api.github.com/repos/hynemusic/hyne-asm/releases?per_page=30")!
    public static let downloads = "https://github.com/hynemusic/hyne-asm/releases/download/"

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String, size: Int, digest: String?, browser_download_url: String }
        let tag_name: String, draft: Bool, prerelease: Bool, body: String?, html_url: String, assets: [Asset]
    }

    /// Nil when there is nothing newer. Releases without a checksum, from another address or named differently are skipped.
    public static func newest(in json: Data, for platform: Platform, current: String) throws -> AppUpdate? {
        try JSONDecoder().decode([Release].self, from: json).compactMap { r -> AppUpdate? in
            let prefix = platform == .mac ? "v" : "win-v"
            guard !r.draft, !r.prerelease, r.tag_name.hasPrefix(prefix) else { return nil }
            let version = String(r.tag_name.dropFirst(prefix.count))
            let file = platform == .mac ? "HYNE-ASM-\(version).zip" : "HYNE-ASM-Windows-Setup-\(version).exe"
            guard isNewer(version, than: current), let asset = r.assets.first(where: { $0.name == file }),
                  let digest = asset.digest, digest.hasPrefix("sha256:"), asset.browser_download_url == downloads + r.tag_name + "/" + file,
                  let url = URL(string: asset.browser_download_url), let page = URL(string: r.html_url) else { return nil }
            let sum = digest.dropFirst(7).lowercased()
            guard sum.count == 64, sum.allSatisfy({ "0123456789abcdef".contains($0) }) else { return nil }
            return AppUpdate(version: version, notes: notes(r.body ?? ""), download: url, fileName: file, sha256: sum, size: asset.size, page: page)
        }.max { isNewer($1.version, than: $0.version) }
    }

    /// "1.10.0" is newer than "1.9.9". False when one of them isn't a version.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        guard let a = numbers(a), let b = numbers(b) else { return false }
        return b.lexicographicallyPrecedes(a)
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "0123456789".contains($0) } }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }

    /// The list under "What's new" in the release's text.
    private static func notes(_ body: String) -> [String] {
        var inside = false, notes: [String] = []
        for line in body.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("#") { inside = line.lowercased().contains("what's new"); continue }
            if inside, line.hasPrefix("- ") || line.hasPrefix("* ") { notes.append(String(line.dropFirst(2))) }
        }
        return notes
    }

    public static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

public extension LauncherConfig {
    /// Look for updates once a day; on unless switched off (only then it is in the file).
    var checksForUpdates: Bool {
        get { updateCheck ?? true }
        set { updateCheck = newValue ? nil : false }
    }
}
