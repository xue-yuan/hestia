import Foundation

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let bundleID: String
    public var size: Int64 = 0
    public var id: String { url.path }

    public func isRunning(_ running: Set<String>) -> Bool {
        let own = bundleID.lowercased()
        return running.contains { $0.lowercased() == own || $0.lowercased().hasPrefix(own + ".") }
    }
}

public struct Leftover: Identifiable, Hashable, Sendable {
    public let url: URL
    public let note: String
    public let recommended: Bool
    public var size: Int64 = 0
    public var id: String { url.path }
}

public struct Uninstaller: Sendable {
    let home: URL
    let appFolders: [URL]
    let trash: @Sendable (URL) throws -> Void

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, appFolders: [URL]? = nil,
                trash: @escaping @Sendable (URL) throws -> Void = {
                    try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
                }) {
        self.home = home
        self.appFolders = appFolders ?? [URL(filePath: "/Applications"), home.appending(path: "Applications")]
        self.trash = trash
    }

    // MARK: Finding apps

    /// Third-party apps in the app folders and one level of subfolders.
    func findApps() -> [InstalledApp] {
        var apps: [InstalledApp] = []
        for folder in appFolders {
            for url in entries(folder) where Guard.isRealDirectory(url) {
                if url.pathExtension == "app" {
                    if let app = app(at: url) { apps.append(app) }
                } else {
                    apps += entries(url).compactMap(app(at:))
                }
            }
        }
        return apps
    }

    public func apps() async -> [InstalledApp] {
        let found = findApps()
        var pending = found.makeIterator()
        var result: [InstalledApp] = []
        await withTaskGroup(of: InstalledApp.self) { group in
            func addNext() {
                guard var app = pending.next() else { return }
                group.addTask { app.size = DiskUsage.size(of: app.url); return app }
            }
            for _ in 0..<6 { addNext() }
            while let app = await group.next() { result.append(app); addNext() }
        }
        return result.sorted { $0.size > $1.size }
    }

    func app(at url: URL) -> InstalledApp? {
        guard url.pathExtension == "app", Guard.isRealDirectory(url),
              let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let id = plist["CFBundleIdentifier"] as? String, Self.isUsable(id),
              !id.lowercased().hasPrefix("com.apple."), id != "local.hestia" else { return nil }
        return InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id)
    }

    /// Reverse-DNS IDs only, so a malformed ID can never match a shared folder.
    static func isUsable(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
    }

    // MARK: Finding leftovers

    /// Exact matches only. Returns nothing when another installed copy shares the data.
    func findLeftovers(for app: InstalledApp) -> [Leftover] {
        let others = findApps().filter { $0.url != app.url }
        let id = app.bundleID.lowercased(), name = app.name.lowercased()
        guard !others.contains(where: { $0.bundleID.lowercased() == id }) else { return [] }
        let nameIsShared = others.contains { $0.name.lowercased() == name }
        var found: [Leftover] = []

        func match(_ folder: String, _ note: String, recommended: Bool = true, _ test: (String) -> Bool) {
            for url in entries(home.appending(path: "Library/" + folder)) where test(url.lastPathComponent.lowercased()) {
                guard !Guard.isSymlink(url), !Rules.isSystemManaged(url.lastPathComponent),
                      !found.contains(where: { $0.url == url }) else { continue }
                found.append(Leftover(url: url, note: note, recommended: recommended))
            }
        }
        match("Application Support", "App data") { $0 == id }
        match("Caches", "Cache") { $0 == id || $0 == id + ".shipit" }
        match("Logs", "Logs") { $0 == id }
        match("Preferences", "Preferences") { $0 == id + ".plist" }
        match("Preferences/ByHost", "Preferences") { $0.hasPrefix(id + ".") && $0.hasSuffix(".plist")
            && !$0.dropFirst(id.count + 1).dropLast(6).contains(".") }
        match("Saved Application State", "Window state") { $0 == id + ".savedstate" }
        match("HTTPStorages", "Network data") { $0 == id || $0 == id + ".binarycookies" }
        match("Cookies", "Cookie") { $0 == id + ".binarycookies" }
        match("WebKit", "Web data") { $0 == id }
        match("LaunchAgents", "Background launch item; fully disabled after your next login") { $0 == id + ".plist" }
        match("Containers", "Sandbox data; may contain your documents", recommended: false) { $0 == id }
        match("Application Scripts", "App scripts", recommended: false) { $0 == id }
        if !nameIsShared {
            for folder in ["Application Support", "Caches", "Logs"] {
                match(folder, "Matched by name only; may contain your data, so check first", recommended: false) { $0 == name }
            }
        }
        return found
    }

    public func leftovers(for app: InstalledApp) async -> [Leftover] {
        findLeftovers(for: app).map { var x = $0; x.size = DiskUsage.size(of: x.url); return x }
            .sorted { $0.size > $1.size }
    }

    // MARK: Uninstalling

    /// Trashes the app first; if that fails, its data is left alone.
    public func uninstall(_ app: InstalledApp, leftovers: [Leftover], running: Set<String>) -> CleanResult {
        var result = CleanResult()
        func fail(_ url: URL, _ reason: String) {
            result.failed.append(.init(path: url.path, name: url.lastPathComponent, reason: reason))
        }
        guard !app.isRunning(running) else { fail(app.url, "The app is running"); return result }
        // Re-derive everything from disk rather than trusting the caller's list.
        guard let current = findApps().first(where: { $0.url == app.url }), current.bundleID == app.bundleID,
              Guard.realPath(app.url) == app.url.path else {
            fail(app.url, "The path failed the safety check"); return result
        }
        let allowed = Set(findLeftovers(for: current).map(\.url))
        guard let realHome = Guard.realPath(home) else { fail(app.url, "Home folder not found"); return result }

        do {
            try trash(app.url)
            result.moved.append(app.url)
            result.movedBytes += app.size
        } catch {
            fail(app.url, error.localizedDescription + " (Leftover files were not touched. You can delete the app in Finder instead.)")
            return result
        }
        for item in leftovers {
            guard allowed.contains(item.url),
                  Guard.realPath(item.url) == realHome + item.url.path.dropFirst(home.path.count) else {
                fail(item.url, "The path failed the safety check"); continue
            }
            do {
                try trash(item.url)
                result.moved.append(item.url)
                result.movedBytes += item.size
            } catch { fail(item.url, error.localizedDescription) }
        }
        return result
    }

    private func entries(_ dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted().map { dir.appending(path: $0) }
    }
}
