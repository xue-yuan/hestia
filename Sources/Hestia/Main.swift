import AppKit
import HestiaCore
import SwiftUI

@main
enum Main {
    // Synchronous on purpose: running NSApplication inside an async main would
    // block the main queue and stall every MainActor task.
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.contains("--apps") {
            let done = DispatchSemaphore(value: 0)
            Task.detached { await reportApps(); done.signal() }
            return done.wait()
        }
        guard let i = args.firstIndex(of: "--scan") else { return HestiaApp.main() }
        let roots = args[(i + 1)...].map { URL(filePath: $0) }
        let done = DispatchSemaphore(value: 0)
        Task.detached { await report(roots); done.signal() }
        done.wait()
    }

    /// `Hestia --apps` lists apps and their leftovers, read-only.
    nonisolated static func reportApps() async {
        let u = Uninstaller()
        for app in await u.apps() {
            print("\(bytes(app.size))\t\(app.name)\t\(app.bundleID)")
            for x in await u.leftovers(for: app) {
                print("    [\(x.recommended ? "x" : " ")] \(bytes(x.size))\t\(x.url.path)")
            }
        }
    }

    /// `Hestia --scan [project folder...]` prints a read-only report.
    nonisolated static func report(_ roots: [URL]) async {
        let items = await Scanner(projectRoots: roots).scan()
        for c in Category.allCases {
            let group = items.filter { $0.category == c }
            print("\n\(c.title)  \(bytes(group.reduce(0) { $0 + $1.size }))")
            for x in group {
                print("  [\(x.recommended ? "x" : " ")] \(bytes(x.size))\t\(x.url.path)")
            }
        }
        print("\nTotal \(bytes(items.reduce(0) { $0 + $1.size })), selected by default "
              + bytes(items.filter(\.recommended).reduce(0) { $0 + $1.size }))
    }
}

func bytes(_ n: Int64) -> String { n.formatted(.byteCount(style: .file, spellsOutZero: false)) }
func itemCount(_ n: Int) -> String { n == 1 ? "1 item" : "\(n) items" }

struct HestiaApp: App {
    @State private var model = Model()
    var body: some Scene {
        Window("Hestia", id: "main") {
            ContentView(model: model).frame(minWidth: 780, minHeight: 480)
        }
        .defaultSize(width: 960, height: 640)
    }
}
