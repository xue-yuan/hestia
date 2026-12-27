import AppKit
import HestiaCore
import Observation

@MainActor @Observable
final class Model {
    enum Phase { case idle, scanning, ready, cleaning }

    var phase = Phase.idle
    var items: [JunkItem] = []
    var selected = Set<String>()
    var running = Set<String>()
    var progress = 0.0
    var result: CleanResult?
    var projectRoot: URL? {
        didSet { UserDefaults.standard.set(projectRoot?.path, forKey: "projectRoot") }
    }

    var busy: Bool { phase == .scanning || phase == .cleaning }
    var chosen: [JunkItem] { items.filter { selected.contains($0.id) && !inUse($0) } }
    var chosenBytes: Int64 { total(chosen) }
    private var roots: [URL] { projectRoot.map { [$0] } ?? [] }

    init() {
        if let path = UserDefaults.standard.string(forKey: "projectRoot") {
            projectRoot = URL(filePath: path)
        } else {
            let guess = FileManager.default.homeDirectoryForCurrentUser.appending(path: "workspace")
            if FileManager.default.fileExists(atPath: guess.path) { projectRoot = guess }
        }
    }

    func total(_ list: [JunkItem]) -> Int64 { list.reduce(0) { $0 + $1.size } }
    func items(in c: HestiaCore.Category) -> [JunkItem] { items.filter { $0.category == c } }
    func inUse(_ item: JunkItem) -> Bool { item.isInUse(running: running) }

    func refreshRunning() {
        running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    func scan() async {
        guard !busy else { return }
        phase = .scanning
        progress = 0
        refreshRunning()
        let scanner = Scanner(projectRoots: roots)
        // Scanner.scan is nonisolated, so this runs off the main thread.
        let found = await scanner.scan { done, all in
            await self.setProgress(Double(done) / Double(max(all, 1)))
        }
        items = found
        selected = Set(found.filter(\.recommended).map(\.id))
        phase = .ready
    }

    private func setProgress(_ p: Double) { progress = p }

    func clean() async {
        guard phase == .ready else { return }
        refreshRunning()
        let targets = chosen, live = running
        let cleaner = Cleaner(projectRoots: roots)
        phase = .cleaning
        let r = await Task.detached { cleaner.clean(targets, running: live) }.value
        let gone = Set(r.moved.map(\.path))
        items.removeAll { gone.contains($0.id) }
        selected.subtract(gone)
        result = r
        phase = .ready
    }

    func chooseProjectRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = projectRoot
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        projectRoot = url
        Task { await scan() }
    }

}
