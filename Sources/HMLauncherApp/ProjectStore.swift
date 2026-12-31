import Combine
import Foundation
import HMLauncherCore

/// The sets in the user's project folders: read in the background, the last list is kept on disk so it is there at once.
@MainActor
final class ProjectStore: ObservableObject {
    @Published private(set) var index = ProjectIndex()
    /// Folders that couldn't be read last time (drive not connected).
    @Published private(set) var unreachable: [String] = []
    @Published private(set) var isReading = false

    private struct Stored: Codable {
        let folders: [String]
        let sets: [LiveSet]
    }

    private let url: URL
    private var folders: [String] = []
    /// Counts the readings; only the newest one may change the list.
    private var reading = 0

    init(url: URL = ConfigStore.defaultURL.deletingLastPathComponent().appendingPathComponent("projects-cache.json")) {
        self.url = url
    }

    func use(folders: [String]) {
        guard folders != self.folders else { return }
        self.folders = folders
        read()
    }

    /// Reads the folders again, unless that is happening already.
    func refresh() {
        if !isReading { read() }
    }

    private func read() {
        reading += 1
        let mine = reading, folders = folders, url = url
        let isFirst = index.sets.isEmpty
        guard !folders.isEmpty else {
            index = ProjectIndex(); unreachable = []; isReading = false
            try? FileManager.default.removeItem(at: url)
            return
        }
        isReading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            if isFirst, let data = try? Data(contentsOf: url), let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.folders == folders {
                let last = ProjectIndex(stored.sets)
                await self?.show(last, unreachable: nil, reading: mine)
            }
            let found = Projects.scan(folders)
            let index = ProjectIndex(found.sets)
            guard await self?.show(index, unreachable: found.unreachable, reading: mine) == true else { return }
            try? JSONEncoder().encode(Stored(folders: folders, sets: index.sets)).write(to: url, options: .atomic)
        }
    }

    /// `unreachable` nil: the list from the disk, the folders are still being read.
    @discardableResult
    private func show(_ index: ProjectIndex, unreachable: [String]?, reading: Int) -> Bool {
        guard reading == self.reading else { return false }
        if index.sets != self.index.sets { self.index = index }
        if let unreachable { self.unreachable = unreachable; isReading = false }
        return true
    }
}
