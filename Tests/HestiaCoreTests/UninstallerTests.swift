import Foundation
import Testing
@testable import HestiaCore

private extension Sandbox {
    func app(_ path: String, id: String) throws {
        let url = home.appending(path: path + "/Contents/Info.plist")
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
            .write(to: url)
    }
    func uninstaller(trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) })
        -> Uninstaller { Uninstaller(home: home, appFolders: [home.appending(path: "Apps")], trash: trash) }
    func exists(_ p: String) -> Bool { fm.fileExists(atPath: home.appending(path: p).path) }
}

@Test func listsOnlyThirdPartyApps() throws {
    let s = try Sandbox()
    try s.app("Apps/Foo.app", id: "com.foo.app")
    try s.app("Apps/Suite/Bar.app", id: "com.bar.app")
    try s.app("Apps/Pages.app", id: "com.apple.Pages")
    try s.app("Apps/Bad.app", id: "../../Documents")
    try s.app("Apps/NoDot.app", id: "Google")
    #expect(Set(s.uninstaller().findApps().map(\.name)) == ["Foo", "Bar"])
}

@Test func leftoversMatchExactlyAndNameMatchesAreNotPreselected() throws {
    let s = try Sandbox()
    try s.app("Apps/Foo.app", id: "com.foo.app")
    for p in ["Caches/com.foo.app/x", "Caches/com.foo.app2/x", "Caches/com.foo/x", "Preferences/com.foo.app.plist",
              "Preferences/com.foo.app.pro.plist", "Application Support/foo/x", "Application Support/Foo Studio/x",
              "Containers/com.foo.app/x"] { try s.file("Library/" + p) }
    let u = s.uninstaller()
    let found = u.findLeftovers(for: try #require(u.findApps().first))
    let paths = { (r: Bool) in Set(found.filter { $0.recommended == r }.map {
        String($0.url.path.dropFirst(s.home.path.count + "/Library/".count)) }) }
    #expect(paths(true) == ["Caches/com.foo.app", "Preferences/com.foo.app.plist"])
    #expect(paths(false) == ["Application Support/foo", "Containers/com.foo.app"])
}

@Test func sharedBundleIDKeepsData() throws {
    let s = try Sandbox()
    try s.app("Apps/Foo.app", id: "com.foo.app"); try s.app("Apps/Old/Foo.app", id: "com.foo.app")
    try s.file("Library/Caches/com.foo.app/x")
    let u = s.uninstaller()
    #expect(u.findApps().count == 2)
    #expect(u.findApps().allSatisfy { u.findLeftovers(for: $0).isEmpty })
}

@Test func uninstallRemovesChosenAndRejectsInjectedPaths() throws {
    let s = try Sandbox()
    try s.app("Apps/Foo.app", id: "com.foo.app")
    try s.file("Library/Caches/com.foo.app/x"); try s.file("Library/Logs/com.foo.app/x"); try s.file("Documents/x")
    let u = s.uninstaller(), app = try #require(u.findApps().first)
    let cache = u.findLeftovers(for: app).filter { $0.url.path.contains("/Caches/") }
    let evil = Leftover(url: s.home.appending(path: "Documents"), note: "", recommended: true)
    #expect(u.uninstall(app, leftovers: cache, running: ["com.foo.app.helper"]).moved.isEmpty)
    let r = u.uninstall(app, leftovers: cache + [evil], running: [])
    #expect(r.moved.count == 2 && r.failed.map(\.name) == ["Documents"])
    #expect(!s.exists("Apps/Foo.app") && !s.exists("Library/Caches/com.foo.app"))
    #expect(s.exists("Documents/x") && s.exists("Library/Logs/com.foo.app/x"))
}

@Test func dataIsKeptWhenTheAppCannotBeTrashed() throws {
    let s = try Sandbox()
    try s.app("Apps/Foo.app", id: "com.foo.app"); try s.file("Library/Caches/com.foo.app/x")
    let u = s.uninstaller { if $0.pathExtension == "app" { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.removeItem(at: $0) }
    let app = try #require(u.findApps().first)
    let r = u.uninstall(app, leftovers: u.findLeftovers(for: app), running: [])
    #expect(r.moved.isEmpty && r.failed.count == 1)
    #expect(s.exists("Library/Caches/com.foo.app/x"))
}
