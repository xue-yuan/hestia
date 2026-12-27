import Foundation

public enum Guard {
    static func isSymlink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    static func isRealDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return !isSymlink(url)
            && FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func realPath(_ url: URL) -> String? {
        guard let p = realpath(url.path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    /// Independent of how the item was found: may this path be moved to the Trash?
    /// Rejects anything outside the allowlist and anything reached through a symlink.
    public static func allows(_ url: URL, home: URL, projectRoots: [URL]) -> Bool {
        guard !url.pathComponents.contains(".."), !isSymlink(url),
              let real = realPath(url), let realHome = realPath(home) else { return false }

        let name = url.lastPathComponent
        if Rules.artifactNames.contains(name) {
            return projectRoots.contains { root in
                guard let r = realPath(root), url.path.hasPrefix(root.path + "/") else { return false }
                return real == r + url.path.dropFirst(root.path.count)
            } && Rules.artifactNote(url) != nil
        }

        guard url.path.hasPrefix(home.path + "/") else { return false }
        let relative = String(url.path.dropFirst(home.path.count + 1))
        guard real == realHome + "/" + relative else { return false }
        if Rules.known.contains(where: { $0.path == relative }) { return true }
        let parent = (relative as NSString).deletingLastPathComponent
        return [Rules.caches, Rules.logs, Rules.derivedData].contains(parent)
            && !Rules.isSystemManaged(name)
    }
}

public struct CleanResult: Sendable {
    public struct Failure: Identifiable, Sendable {
        public let path: String
        public let name: String
        public let reason: String
        public var id: String { path }
    }
    public var moved: [URL] = []
    public var movedBytes: Int64 = 0
    public var failed: [Failure] = []
}

/// Moves items to the Trash. There is deliberately no permanent-delete path.
public struct Cleaner: Sendable {
    let home: URL
    let projectRoots: [URL]
    let trash: @Sendable (URL) throws -> Void

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, projectRoots: [URL],
                trash: @escaping @Sendable (URL) throws -> Void = {
                    try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
                }) {
        self.home = home
        self.projectRoots = projectRoots
        self.trash = trash
    }

    public func clean(_ items: [JunkItem], running: Set<String>) -> CleanResult {
        var result = CleanResult()
        func fail(_ item: JunkItem, _ reason: String) {
            result.failed.append(.init(path: item.url.path, name: item.name, reason: reason))
        }
        for item in items {
            if item.isInUse(running: running) {
                fail(item, "The app is running")
            } else if !Guard.allows(item.url, home: home, projectRoots: projectRoots) {
                fail(item, "The path failed the safety check")
            } else {
                do {
                    if item.url.path == home.appending(path: "go/pkg/mod").path {
                        DiskUsage.makeDirectoriesWritable(item.url)
                    }
                    try trash(item.url)
                    result.moved.append(item.url)
                    result.movedBytes += item.size
                } catch {
                    fail(item, error.localizedDescription)
                }
            }
        }
        return result
    }
}
