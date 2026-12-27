import Foundation

public struct Scanner: Sendable {
    public let home: URL
    public let projectRoots: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, projectRoots: [URL]) {
        self.home = home
        self.projectRoots = projectRoots
    }

    /// Finds candidates, then measures them with bounded parallelism. Read-only.
    public func scan(progress: @Sendable (Int, Int) async -> Void = { _, _ in }) async -> [JunkItem] {
        let found = candidates()
        var result: [JunkItem] = []
        var pending = found.makeIterator()
        await withTaskGroup(of: JunkItem.self) { group in
            func addNext() {
                guard !Task.isCancelled, var item = pending.next() else { return }
                group.addTask {
                    item.size = DiskUsage.size(of: item.url)
                    return item
                }
            }
            for _ in 0..<min(6, ProcessInfo.processInfo.activeProcessorCount) { addNext() }
            var done = 0
            while let item = await group.next() {
                done += 1
                if item.size >= 1_000_000 { result.append(item) }
                await progress(done, found.count)
                addNext()
            }
        }
        return result.sorted { $0.size > $1.size }
    }

    func candidates() -> [JunkItem] {
        var items: [JunkItem] = []
        for k in Rules.known {
            let url = home.appending(path: k.path)
            guard Guard.isRealDirectory(url) else { continue }
            items.append(JunkItem(url: url, category: k.category, name: k.name,
                                  note: k.note, recommended: k.recommended))
        }
        let claimed = Set(Rules.known.map { home.appending(path: $0.path).path })

        for url in children(Rules.caches) where !claimed.contains(url.path) {
            let name = url.lastPathComponent
            items.append(JunkItem(
                url: url, category: .appCaches, name: name,
                note: Rules.appCacheNotes[name] ?? "App cache; the app may need to download data again",
                recommended: Rules.recommendedAppCaches.contains(name),
                owner: Rules.owners[name] ?? (name.contains(".") ? name : nil)))
        }
        for url in children(Rules.logs) {
            items.append(JunkItem(url: url, category: .logs, name: url.lastPathComponent,
                                  note: "Logs, only useful for troubleshooting", recommended: true))
        }
        for url in children(Rules.derivedData) {
            items.append(JunkItem(url: url, category: .xcode, name: url.lastPathComponent,
                                  note: "DerivedData, regenerated on the next build", recommended: true,
                                  owner: "com.apple.dt.Xcode"))
        }
        var seen = Set<String>()
        for root in projectRoots {
            findArtifacts(in: root, depth: 0) { url, note in
                guard seen.insert(url.path).inserted else { return }
                let project = url.deletingLastPathComponent()
                items.append(JunkItem(
                    url: url, category: .projects,
                    name: "\(project.lastPathComponent)/\(url.lastPathComponent)",
                    note: note + lastTouched(project), recommended: false))
            }
        }
        return items
    }

    private func children(_ path: String) -> [URL] {
        let dir = home.appending(path: path)
        guard Guard.isRealDirectory(dir),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        return names.filter { !Rules.isSystemManaged($0) }
            .map { dir.appending(path: $0) }
            .filter { !Guard.isSymlink($0) }
    }

    private func findArtifacts(in dir: URL, depth: Int, _ found: (URL, String) -> Void) {
        guard depth <= 7, !Task.isCancelled,
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names {
            let url = dir.appending(path: name)
            guard Guard.isRealDirectory(url) else { continue }
            if Rules.artifactNames.contains(name) {
                if let note = Rules.artifactNote(url) { found(url, note); continue }
            }
            if name.hasPrefix(".") || name == "node_modules" || name == "Library" { continue }
            findArtifacts(in: url, depth: depth + 1, found)
        }
    }

    private func lastTouched(_ project: URL) -> String {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: project, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let newest = urls.filter { !Rules.artifactNames.contains($0.lastPathComponent) }
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max()
        guard let newest else { return "" }
        return " · project last changed " + newest.formatted(.iso8601.year().month().day())
    }
}
