import Foundation

/// Forgiving name search: case, spaces and punctuation don't matter, words may be abbreviated and every
/// typed word must appear. "pro q 4", "proq4", "pro 4" all find "Pro-Q 4"; "pro 4" does not find "Pro-L 2".
/// Higher score = better match (name starts with it > words in order > words anywhere > letters inside).
public enum SearchMatcher {
    /// A text made ready for matching, once: names are compared with every typed letter, thousands at a time.
    /// Nearly all names (and searches) are "plain", with only letters below U+0300. For those, comparing bytes gives
    /// the same answers as comparing characters and needs no allocations; the rest keeps its strings.
    public struct Prepared: Sendable {
        /// Lowercase text, then its letters and digits only, then its words, back to back (UTF-8).
        fileprivate let bytes: [UInt8]
        /// Where the lowercase text and the compact text end, then the end of every word.
        fileprivate let ends: [UInt16]
        /// The lowercase text without spaces around it.
        fileprivate let trimmed: Range<Int>
        /// Which letters occur, and which start a word: rules out most names without looking at them.
        fileprivate let letters: UInt64
        fileprivate let firsts: UInt64
        fileprivate let text: String
        /// Set for texts that aren't plain.
        fileprivate let strings: Strings?

        public init(_ text: String) {
            self.text = text
            let lower = text.lowercased()
            let compact = SearchMatcher.compact(lower)
            let words = SearchMatcher.words(text)
            var bytes: [UInt8] = []
            bytes.reserveCapacity(lower.utf8.count + 2 * compact.utf8.count)
            var ends: [UInt16] = []
            ends.reserveCapacity(words.count + 2)
            bytes += lower.utf8
            ends.append(UInt16(truncatingIfNeeded: bytes.count))
            let start = bytes.count
            bytes += compact.utf8
            ends.append(UInt16(truncatingIfNeeded: bytes.count))
            letters = bytes[start...].reduce(0) { $0 | SearchMatcher.bit($1) }
            var firsts: UInt64 = 0
            for w in words {
                if let f = w.utf8.first { firsts |= SearchMatcher.bit(f) }
                bytes += w.utf8
                ends.append(UInt16(truncatingIfNeeded: bytes.count))
            }
            self.firsts = firsts
            let plain = bytes.count <= Int(UInt16.max) && text.unicodeScalars.allSatisfy { $0.value < 0x300 }
                && lower.unicodeScalars.allSatisfy { $0.value < 0x300 }
            strings = plain ? nil : Strings(lower: lower, compact: compact, words: words)
            let front = lower.unicodeScalars.prefix { SearchMatcher.isBlank($0) }.reduce(0) { $0 + $1.utf8.count }
            let back = lower.unicodeScalars.reversed().prefix { SearchMatcher.isBlank($0) }.reduce(0) { $0 + $1.utf8.count }
            trimmed = min(front, start)..<max(min(front, start), start - back)
            self.bytes = bytes
            self.ends = ends
        }

        fileprivate var isEmpty: Bool { trimmed.isEmpty || ends[0] == ends[1] }
        fileprivate var slow: Strings { strings ?? Strings(lower: text.lowercased(), compact: SearchMatcher.compact(text.lowercased()), words: SearchMatcher.words(text)) }
    }

    fileprivate final class Strings: Sendable {
        let lower: String, compact: String, words: [String], wordBytes: [[UInt8]]
        init(lower: String, compact: String, words: [String]) {
            self.lower = lower
            self.compact = compact
            self.words = words
            wordBytes = words.map { Array($0.utf8) }
        }
    }

    fileprivate static func isBlank(_ s: Unicode.Scalar) -> Bool {
        s.value < 0x80 ? s.value == 0x20 || s.value == 0x09 : CharacterSet.whitespaces.contains(s)
    }

    /// a–z and 0–9 have a bit each, everything else shares the rest.
    @inline(__always) fileprivate static func bit(_ b: UInt8) -> UInt64 {
        switch b {
        case 97...122: return 1 << UInt64(b - 97)
        case 48...57: return 1 << UInt64(b - 48 + 26)
        default: return 1 << UInt64(36 + b % 28)
        }
    }

    /// A plain text's parts as byte ranges, for the time of one comparison.
    fileprivate struct View {
        typealias Bytes = UnsafeBufferPointer<UInt8>
        let base: Bytes, ends: UnsafeBufferPointer<UInt16>
        @inline(__always) func part(_ i: Int) -> Bytes {
            Bytes(rebasing: base[(i == 0 ? 0 : Int(ends[i - 1]))..<Int(ends[i])])
        }
        var lower: Bytes { @inline(__always) get { part(0) } }
        var compact: Bytes { @inline(__always) get { part(1) } }
        var wordCount: Int { @inline(__always) get { ends.count - 2 } }
        @inline(__always) func word(_ i: Int) -> Bytes { part(i + 2) }
        @inline(__always) func anyWord(from first: Int = 0, startsWith w: Bytes) -> Int? {
            var i = first
            while i < wordCount { if SearchMatcher.starts(word(i), w) { return i }; i += 1 }
            return nil
        }
    }

    @inline(__always) fileprivate static func view<R>(_ p: Prepared, _ body: (View) -> R) -> R {
        p.bytes.withUnsafeBufferPointer { b in p.ends.withUnsafeBufferPointer { body(View(base: b, ends: $0)) } }
    }

    @inline(__always) fileprivate static func starts(_ s: View.Bytes, _ prefix: View.Bytes) -> Bool {
        guard prefix.count <= s.count else { return false }
        var i = 0
        while i < prefix.count { if s[i] != prefix[i] { return false }; i += 1 }
        return true
    }

    fileprivate static func contains(_ s: View.Bytes, _ part: View.Bytes) -> Bool {
        guard let first = part.first else { return true }
        var i = 0
        while i + part.count <= s.count {
            if s[i] == first, starts(View.Bytes(rebasing: s[i...]), part) { return true }
            i += 1
        }
        return false
    }

    public static func score(_ name: String, _ query: String) -> Int? {
        score(Prepared(name), Prepared(query))
    }

    public static func score(_ name: Prepared, _ query: Prepared) -> Int? {
        guard name.strings == nil, query.strings == nil else { return slowScore(name.slow, query.slow) }
        if query.isEmpty { return 0 }
        // Every match below needs all typed letters in the name, or every typed word's first letter at a word start.
        let hasLetters = query.letters & ~name.letters == 0, hasFirsts = query.firsts & ~name.firsts == 0
        guard hasLetters || hasFirsts else { return nil }
        return view(name) { n in view(query) { q in
            let compact = q.compact, words = q.wordCount
            if hasLetters {
                if starts(n.lower, View.Bytes(rebasing: q.lower[query.trimmed])) { return 100 }
                if starts(n.compact, compact) { return 90 }
            }
            if hasFirsts {
                var at = 0, i = 0
                while i < words, let hit = n.anyWord(from: at, startsWith: q.word(i)) { at = hit + 1; i += 1 }
                if i == words { return words > 0 && n.wordCount > 0 && starts(n.word(0), q.word(0)) ? 85 : 80 }
                if (0..<words).allSatisfy({ n.anyWord(startsWith: q.word($0)) != nil }) { return 70 }
            }
            if hasLetters {
                if contains(n.compact, compact) { return 60 }
                if (0..<words).allSatisfy({ contains(n.compact, q.word($0)) }) { return 50 }
            }
            return hasFirsts && typoMatch(q, n) ? typoScore : nil
        } }
    }

    private static func slowScore(_ name: Strings, _ query: Strings) -> Int? {
        let q = query.lower.trimmingCharacters(in: .whitespaces)
        if q.isEmpty || query.compact.isEmpty { return 0 }
        if name.lower.hasPrefix(q) { return 100 }
        if name.compact.hasPrefix(query.compact) { return 90 }
        if prefixesInOrder(query.words, name.words) { return query.words.first.map { name.words.first?.hasPrefix($0) == true } == true ? 85 : 80 }
        if query.words.allSatisfy({ w in name.words.contains { $0.hasPrefix(w) } }) { return 70 }
        if name.compact.contains(query.compact) { return 60 }
        if query.words.allSatisfy({ name.compact.contains($0) }) { return 50 }
        if typoMatch(query.wordBytes, name.wordBytes) { return typoScore }
        return nil
    }

    /// Score of a match with a typo — below every exact match, above a tag match.
    public static let typoScore = 40
    /// Score of an item found only through its kind ("comp" → every compressor).
    public static let tagScore = 30

    /// Score of a plugin found through its manufacturer ("fabfilter", "fabfilter q") — below every name hit, above a typo.
    public static let vendorScore = 45

    /// Every typed word starts a word of the name or belongs to the manufacturer (two letters at least), and one does.
    static func vendorMatch(_ name: Prepared, _ query: Prepared, vendor: Prepared) -> Bool {
        guard name.strings == nil, query.strings == nil, vendor.strings == nil else { return slowVendorMatch(name.slow, query.slow, vendor: vendor.slow) }
        return view(query) { q in view(vendor) { v in
            if starts(v.compact, q.compact), letterCount(q.compact) >= 2 { return true }
            // Every word below has to start a word of the name or the manufacturer.
            guard query.firsts & ~(name.firsts | vendor.firsts) == 0 else { return false }
            return view(name) { n in
                var hit = false
                for i in 0..<q.wordCount {
                    let w = q.word(i)
                    let inVendor = v.anyWord(startsWith: w)
                    if inVendor != nil || starts(v.compact, w), letterCount(w) >= 2 { hit = true; continue }
                    if inVendor != nil, (0..<v.wordCount).contains(where: { v.word($0).count == w.count && starts(v.word($0), w) }) { continue }   // the "u" of "u-he"
                    guard n.anyWord(startsWith: w) != nil || starts(n.compact, w) else { return false }
                }
                return hit
            }
        } }
    }

    /// Characters, not bytes ("ä" is one).
    @inline(__always) private static func letterCount(_ b: View.Bytes) -> Int { b.reduce(0) { $1 & 0xC0 == 0x80 ? $0 : $0 + 1 } }

    private static func slowVendorMatch(_ name: Strings, _ query: Strings, vendor: Strings) -> Bool {
        if query.compact.count >= 2, vendor.compact.hasPrefix(query.compact) { return true }
        var hit = false
        for w in query.words {
            if w.count >= 2, vendor.compact.hasPrefix(w) || vendor.words.contains(where: { $0.hasPrefix(w) }) { hit = true; continue }
            if vendor.words.contains(w) { continue }   // the "u" of "u-he"
            guard name.words.contains(where: { $0.hasPrefix(w) }) || name.compact.hasPrefix(w) else { return false }
        }
        return hit
    }

    /// Name score, else a manufacturer hit, else a tag hit when the item's icon kind is one the query stands for.
    public static func score(_ name: Prepared, _ query: Prepared, vendor: Prepared? = nil, iconID: String, tagIcons: Set<String>) -> Int? {
        let s = score(name, query)
        if s ?? 0 < vendorScore, let vendor, query.ends[0] != query.ends[1], vendorMatch(name, query, vendor: vendor) { return vendorScore }
        if let s { return s }
        return !tagIcons.isEmpty && tagIcons.contains(iconID) ? tagScore : nil
    }

    /// Every typed word appears in the name, words of ≥ 4 letters with one typo (≥ 7 letters: two).
    /// Shorter words and numbers must match exactly — too many names are one edit away from "eq" or "pro".
    /// Typos in the first letter are not forgiven: that keeps the check cheap for 20,000 names.
    static func typoMatch(_ query: [[UInt8]], _ name: [[UInt8]]) -> Bool {
        guard !query.isEmpty, query.contains(where: { $0.count >= 4 }) else { return false }
        return query.allSatisfy { w in
            if name.contains(where: { $0.starts(with: w) }) { return true }   // exact: no distance needed
            // Short words and numbers must match exactly ("Pro-Q 4" is not "Pro-Q 3").
            if w.count < 4 || !w.contains(where: { (97...122).contains($0) }) { return false }
            let allowed = w.count >= 7 ? 2 : 1
            return w.withUnsafeBufferPointer { wp in
                name.contains { n in
                    guard n.first == w.first else { return false }
                    return n.withUnsafeBufferPointer { np in
                        let prefix = UnsafeBufferPointer(rebasing: np[..<min(np.count, wp.count)])
                        return editDistance(wp, prefix, limit: allowed) <= allowed
                            || (abs(np.count - wp.count) <= allowed && editDistance(wp, np, limit: allowed) <= allowed)
                    }
                }
            }
        }
    }

    /// The same for two plain texts, without copying their words.
    fileprivate static func typoMatch(_ query: View, _ name: View) -> Bool {
        guard (0..<query.wordCount).contains(where: { query.word($0).count >= 4 }) else { return false }
        return (0..<query.wordCount).allSatisfy { i in
            let w = query.word(i)
            if name.anyWord(startsWith: w) != nil { return true }
            if w.count < 4 || !w.contains(where: { (97...122).contains($0) }) { return false }
            let allowed = w.count >= 7 ? 2 : 1
            return (0..<name.wordCount).contains { j in
                let n = name.word(j)
                guard n.first == w.first else { return false }
                return editDistance(w, View.Bytes(rebasing: n[..<min(n.count, w.count)]), limit: allowed) <= allowed
                    || (abs(n.count - w.count) <= allowed && editDistance(w, n, limit: allowed) <= allowed)
            }
        }
    }

    /// Edit distance with swapped neighbours counting as one edit ("sreum" → "serum"). Stops early once every
    /// path exceeds `limit` (returns limit + 1 then). Rows live in one stack buffer: no allocation per call.
    static func editDistance(_ a: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>, limit: Int = .max) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        if abs(a.count - b.count) > limit { return limit + 1 }
        let width = b.count + 1
        return withUnsafeTemporaryAllocation(of: Int.self, capacity: width * 3) { buf in
            var prev2 = 0, prev = width, cur = 2 * width   // row offsets
            for j in 0...b.count { buf[prev + j] = j; buf[prev2 + j] = 0 }
            for i in 1...a.count {
                buf[cur] = i
                var rowMin = i
                for j in 1...b.count {
                    let cost = a[i - 1] == b[j - 1] ? 0 : 1
                    var v = Swift.min(buf[prev + j] + 1, buf[cur + j - 1] + 1, buf[prev + j - 1] + cost)
                    if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = Swift.min(v, buf[prev2 + j - 2] + 1) }
                    buf[cur + j] = v
                    rowMin = Swift.min(rowMin, v)
                }
                if rowMin > limit { return limit + 1 }
                (prev2, prev, cur) = (prev, cur, prev2)
            }
            return buf[prev + b.count]
        }
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        Array(a.utf8).withUnsafeBufferPointer { ap in Array(b.utf8).withUnsafeBufferPointer { bp in editDistance(ap, bp) } }
    }

    private static func prefixesInOrder(_ query: [String], _ name: [String]) -> Bool {
        var i = 0
        for w in query {
            guard let hit = name[i...].firstIndex(where: { $0.hasPrefix(w) }) else { return false }
            i = hit + 1
        }
        return true
    }

    static func compact(_ s: String) -> String {
        var s = s
        let ascii = s.withUTF8 { b -> String? in
            guard b.allSatisfy({ $0 < 0x80 }) else { return nil }
            if b.allSatisfy(isLetterOrDigit) { return String(decoding: b, as: UTF8.self) }
            return String(decoding: b.filter(isLetterOrDigit), as: UTF8.self)
        }
        if let ascii { return ascii }
        return String(s.unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
    }

    /// Words split at spaces/punctuation and at camelCase ("ValhallaVintageVerb" → valhalla, vintage, verb).
    static func words(_ s: String) -> [String] {
        var s = s
        if let ascii = s.withUTF8(asciiWords) { return ascii }
        var result: [String] = []
        var current = ""
        var previous: Character?
        for ch in s {
            if !(ch.isLetter || ch.isNumber) {
                if !current.isEmpty { result.append(current); current = "" }
            } else {
                if let p = previous, p.isLowercase, ch.isUppercase, !current.isEmpty { result.append(current); current = "" }
                current.append(ch)
            }
            previous = ch
        }
        if !current.isEmpty { result.append(current) }
        return result.map { $0.lowercased() }
    }

    @inline(__always) private static func isLetterOrDigit(_ b: UInt8) -> Bool {
        (97...122).contains(b) || (65...90).contains(b) || (48...57).contains(b)
    }

    private static func asciiWords(_ b: UnsafeBufferPointer<UInt8>) -> [String]? {
        guard b.allSatisfy({ $0 < 0x80 }) else { return nil }
        var result: [String] = []
        var current: [UInt8] = []
        var previousIsLower = false
        for c in b {
            let upper = (65...90).contains(c)
            if !isLetterOrDigit(c) || (upper && previousIsLower), !current.isEmpty {
                result.append(String(decoding: current, as: UTF8.self))
                current.removeAll(keepingCapacity: true)
            }
            if isLetterOrDigit(c) { current.append(upper ? c + 32 : c) }
            previousIsLower = (97...122).contains(c)
        }
        if !current.isEmpty { result.append(String(decoding: current, as: UTF8.self)) }
        return result
    }
}

/// How often each plugin was inserted (key: `PluginVariants.Keys.key`, so all formats count together).
public final class UsageStore {
    public private(set) var counts: [String: Int]
    private let url: URL

    public init(url: URL) {
        self.url = url
        counts = (try? JSONDecoder().decode([String: Int].self, from: Data(contentsOf: url))) ?? [:]
    }

    public static var defaultURL: URL {
        ConfigStore.defaultURL.deletingLastPathComponent().appendingPathComponent("usage.json")
    }

    /// Posted after every change, so an open Stats page can refresh.
    public static let didChange = Notification.Name("HYNEASM.usageDidChange")

    public func record(_ key: String) {
        counts[key, default: 0] += 1
        save()
    }

    /// Replaces everything (import "replace", reset with `[:]`).
    public func replaceAll(_ newCounts: [String: Int]) {
        counts = newCounts.filter { $0.value > 0 }
        save()
    }

    /// Adds imported counts to the existing ones.
    public func merge(_ other: [String: Int]) {
        for (key, value) in other where value > 0 { counts[key, default: 0] += value }
        save()
    }

    public func reset() { replaceAll([:]) }

    /// Forgets one plugin's count (Stats page), so it no longer ranks higher in search.
    public func remove(_ key: String) {
        counts[key] = nil
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(counts).write(to: url, options: .atomic)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

/// The file the Stats page exports and imports: the insert counts that rank search results.
public struct UsageExport: Codable, Equatable {
    public static let formatID = "hyne-asm-usage"
    public static let fileExtension = "hmlusage"

    public var format = UsageExport.formatID
    public var version = 1
    public var exported: Date
    public var counts: [String: Int]

    public init(counts: [String: Int], exported: Date = Date()) {
        self.counts = counts
        self.exported = exported
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public enum ReadError: Error { case notUsageFile }

    /// Reads an export, or a raw usage.json copied out of the app's folder.
    public static func read(_ data: Data) throws -> [String: Int] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let file = try? decoder.decode(UsageExport.self, from: data), file.format == formatID { return file.counts }
        if let raw = try? decoder.decode([String: Int].self, from: data), raw.keys.allSatisfy({ $0.contains("|") }) { return raw }
        throw ReadError.notUsageFile
    }
}
