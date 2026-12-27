import Foundation
import Testing
@testable import HestiaCore

/// A throwaway home folder; nothing here touches the real one.
final class Sandbox {
    let home: URL
    let fm = FileManager.default
    var work: URL { home.appending(path: "work") }

    init() throws {
        let tmp = URL(filePath: Guard.realPath(FileManager.default.temporaryDirectory)!)
        home = tmp.appending(path: "hestia-test-\(UUID().uuidString)")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
    }
    deinit { try? fm.removeItem(at: home) }

    @discardableResult
    func file(_ path: String, bytes: Int = 10) throws -> URL {
        let url = home.appending(path: path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: url)
        return url
    }
    func allows(_ path: String) -> Bool {
        Guard.allows(home.appending(path: path), home: home, projectRoots: [work])
    }
}

@Test func guardAcceptsOnlyAllowlistedPaths() throws {
    let s = try Sandbox()
    for p in ["Library/Caches/com.foo.app/x", "Library/Caches/com.apple.Safari/x", "Library/Logs/Foo/x",
              ".cache/uv/x", ".cache/other/x", "Documents/a/x", "Library/Application Support/Foo/x",
              "Library/Developer/Xcode/DerivedData/App-abc/x"] { try s.file(p) }
    #expect(s.allows("Library/Caches/com.foo.app"))
    #expect(s.allows("Library/Logs/Foo"))
    #expect(s.allows(".cache/uv"))
    #expect(s.allows("Library/Developer/Xcode/DerivedData/App-abc"))
    for p in ["Library/Caches", "Library/Caches/com.apple.Safari", "Library/Caches/com.foo.app/x", "Library",
              ".cache", ".cache/other", "Documents", "Documents/a", "Library/Application Support/Foo",
              "Library/Caches/../../Documents", "Library/Caches/missing", ""] {
        #expect(!s.allows(p), "\(p)")
    }
}

@Test func guardRejectsSymlinks() throws {
    let s = try Sandbox()
    try s.file("Documents/uv/precious")
    try s.file("Library/Caches/keep/x")
    try s.fm.createSymbolicLink(at: s.home.appending(path: "Library/Caches/link"),
                                withDestinationURL: s.home.appending(path: "Documents"))
    try s.fm.createSymbolicLink(at: s.home.appending(path: ".cache"),
                                withDestinationURL: s.home.appending(path: "Documents"))
    #expect(!s.allows("Library/Caches/link"))
    #expect(!s.allows(".cache/uv"))
}

@Test func artifactsNeedAMarkerAndAProjectRoot() throws {
    let s = try Sandbox()
    try s.file("work/web/package.json"); try s.file("work/web/node_modules/a/x")
    try s.file("work/rs/Cargo.toml"); try s.file("work/rs/target/x")
    try s.file("work/photos/target/x")
    try s.file("elsewhere/package.json"); try s.file("elsewhere/node_modules/x")
    #expect(s.allows("work/web/node_modules"))
    #expect(s.allows("work/rs/target"))
    #expect(!s.allows("work/photos/target"))
    #expect(!s.allows("elsewhere/node_modules"))
    #expect(!s.allows("work/web"))

    let found = Scanner(home: s.home, projectRoots: [s.work]).candidates()
        .filter { $0.category == .projects }
    #expect(Set(found.map(\.name)) == ["web/node_modules", "rs/target"])
    #expect(found.allSatisfy { !$0.recommended })
}

@Test func everyCandidatePassesTheGuardAndIsListedOnce() async throws {
    let s = try Sandbox()
    try s.file("Library/Caches/Homebrew/x", bytes: 2_000_000)
    try s.file("Library/Caches/com.foo/x", bytes: 2_000_000)
    try s.file("Library/Caches/com.apple.Music/x", bytes: 2_000_000)
    try s.file("Library/Caches/tiny/x")
    let items = await Scanner(home: s.home, projectRoots: []).scan()
    #expect(Set(items.map(\.name)) == ["Homebrew", "com.foo"])
    #expect(items.count == 2)
    #expect(items.allSatisfy { Guard.allows($0.url, home: s.home, projectRoots: []) })
    #expect(items.first { $0.name == "com.foo" }?.recommended == false)
}

@Test func sizeCountsHardLinksOnceAndIgnoresSymlinkTargets() throws {
    let s = try Sandbox()
    let a = try s.file("d/a", bytes: 1_000_000)
    try s.fm.linkItem(at: a, to: s.home.appending(path: "d/b"))
    let big = try s.file("big", bytes: 5_000_000)
    try s.fm.createSymbolicLink(at: s.home.appending(path: "d/c"), withDestinationURL: big)
    let size = DiskUsage.size(of: s.home.appending(path: "d"))
    #expect(size >= 1_000_000 && size < 1_200_000)
}

@Test func cleanerSkipsRunningAndUnsafeItems() throws {
    let s = try Sandbox()
    try s.file("Library/Caches/com.foo/x"); try s.file("Library/Caches/com.bar/x"); try s.file("Documents/x")
    func item(_ p: String, _ owner: String? = nil) -> JunkItem {
        JunkItem(url: s.home.appending(path: p), category: .appCaches, name: p, note: "",
                 recommended: true, owner: owner)
    }
    let cleaner = Cleaner(home: s.home, projectRoots: []) { try FileManager.default.removeItem(at: $0) }
    let r = cleaner.clean([item("Library/Caches/com.foo", "com.foo"), item("Library/Caches/com.bar", "com.bar"),
                           item("Documents")], running: ["com.foo.helper"])
    #expect(r.moved.map(\.lastPathComponent) == ["com.bar"])
    #expect(r.failed.count == 2)
    #expect(s.fm.fileExists(atPath: s.home.appending(path: "Documents/x").path))
    #expect(s.fm.fileExists(atPath: s.home.appending(path: "Library/Caches/com.foo/x").path))
}

@Test func readOnlyGoModulesReachTheRealTrash() throws {
    let s = try Sandbox()
    try s.file("go/pkg/mod/m@v1/x")
    let ro = s.home.appending(path: "go/pkg/mod/m@v1")
    try s.fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: ro.path)
    let mod = s.home.appending(path: "go/pkg/mod")
    // Real trashItem, then remove only the fixture it just created.
    let cleaner = Cleaner(home: s.home, projectRoots: []) { url in
        var out: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &out)
        if let out { try FileManager.default.removeItem(at: out as URL) }
    }
    let r = cleaner.clean([JunkItem(url: mod, category: .devCaches, name: "go", note: "", recommended: true)],
                          running: [])
    #expect(r.failed.isEmpty, "\(r.failed.map(\.reason))")
    #expect(!s.fm.fileExists(atPath: mod.path))
}
