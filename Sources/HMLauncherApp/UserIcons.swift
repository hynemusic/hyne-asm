import AppKit
import SwiftUI
import HMLauncherCore

/// Icons the user added (single files, a folder or a .zip icon pack), kept as copies in
/// "~/Library/Application Support/HYNE ASM/Icons". Their ids are "user:<file name>" (`IconCatalog.userPrefix`).
/// One-colour icons (black, white or grey on transparent) are drawn like the built-in ones, tinted with the
/// theme and colour labels; colourful ones keep their colours.
@MainActor
final class UserIcons: ObservableObject {
    static let shared = UserIcons()

    static let fileTypes = ["png", "svg", "pdf", "jpg", "jpeg", "tif", "tiff", "icns", "gif", "heic", "webp"]

    static var folder: URL {
        ConfigStore.defaultURL.deletingLastPathComponent().appendingPathComponent("Icons", isDirectory: true)
    }

    /// Ids of all user icons, sorted by name.
    @Published private(set) var ids: [String] = []

    private struct Loaded { let image: NSImage; let template: Bool }
    private var cache: [String: Loaded] = [:]

    private init() { reload() }

    func reload() {
        cache = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        ids = files.filter { Self.fileTypes.contains($0.pathExtension.lowercased()) }
            .map { IconCatalog.userPrefix + $0.lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Readable name for the picker: the file name without extension.
    static func label(_ id: String) -> String {
        (String(id.dropFirst(IconCatalog.userPrefix.count)) as NSString).deletingPathExtension
    }

    /// The icon at `size` points (nil when its file is gone).
    func image(_ id: String, size: CGFloat) -> NSImage? {
        guard IconCatalog.isUser(id) else { return nil }
        let loaded: Loaded
        if let hit = cache[id] {
            loaded = hit
        } else {
            let url = Self.folder.appendingPathComponent(String(id.dropFirst(IconCatalog.userPrefix.count)))
            guard let image = NSImage(contentsOf: url) else { return nil }
            loaded = Loaded(image: image, template: Self.isMonochrome(image))
            cache[id] = loaded
        }
        let copy = loaded.image.copy() as! NSImage
        let s = loaded.image.size
        let scale = size / max(s.width, s.height, 1)
        copy.size = NSSize(width: max(1, s.width * scale), height: max(1, s.height * scale))
        copy.isTemplate = loaded.template
        return copy
    }

    /// Copies icon files in: single images, folders (searched one level deep and in subfolders) and .zip packs.
    /// Returns the ids added (an existing file of the same name is replaced).
    @discardableResult
    func importItems(_ urls: [URL]) -> [String] {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var added: [String] = []
        for url in urls { added += importItem(url, depth: 0) }
        reload()
        return added
    }

    private func importItem(_ url: URL, depth: Int) -> [String] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return [] }
        if isDir.boolValue {
            guard depth < 4 else { return [] }
            let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            return children.flatMap { importItem($0, depth: depth + 1) }
        }
        let ext = url.pathExtension.lowercased()
        if ext == "zip" { return importZip(url) }
        guard Self.fileTypes.contains(ext), NSImage(contentsOf: url) != nil else { return [] }
        let name = Self.safeName(url.lastPathComponent)
        let target = Self.folder.appendingPathComponent(name)
        try? fm.removeItem(at: target)
        guard (try? fm.copyItem(at: url, to: target)) != nil else { return [] }
        return [IconCatalog.userPrefix + name]
    }

    /// Unpacks with the system's `ditto` into a temporary folder, then imports the images in it.
    private func importZip(_ url: URL) -> [String] {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("hyneasm-icons-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", url.path, temp.path]
        guard (try? p.run()) != nil else { return [] }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return [] }
        return importItem(temp, depth: 0)
    }

    func remove(_ id: String) {
        guard IconCatalog.isUser(id) else { return }
        let name = String(id.dropFirst(IconCatalog.userPrefix.count))
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name))
        reload()
    }

    /// File names stay readable but can't leave the folder.
    static func safeName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return cleaned.hasPrefix(".") ? "icon" + cleaned : cleaned
    }

    /// True when every visible pixel is grey (black/white/grey line icons): such icons are tinted like SF Symbols.
    static func isMonochrome(_ image: NSImage) -> Bool {
        let side = 24
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return true }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        var opaque = 0, transparent = 0
        for y in 0..<side {
            for x in 0..<side {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                if c.alphaComponent < 0.15 { transparent += 1; continue }
                opaque += 1
                let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
                if max(r, g, b) - min(r, g, b) > 0.12 { return false }
            }
        }
        // A grey photo without transparency is not a line icon: keep it as it is.
        return transparent > 0 || opaque == 0
    }
}

extension Image {
    /// A built-in icon (SF Symbol) or one the user added, `size` points high for user icons (SF Symbols follow the font).
    @MainActor static func icon(_ symbol: String, size: CGFloat = 17) -> Image {
        guard IconCatalog.isUser(symbol) else { return Image(systemName: symbol) }
        guard let image = UserIcons.shared.image(symbol, size: size) else { return Image(systemName: "questionmark.square.dashed") }
        return Image(nsImage: image).renderingMode(image.isTemplate ? .template : .original)
    }
}
