import AppKit
import HestiaCore
import SwiftUI

@MainActor @Observable
final class UninstallModel {
    var apps: [InstalledApp] = []
    var loading = false
    var loaded = false
    var target: InstalledApp?
    var leftovers: [Leftover]?
    var selected = Set<String>()
    var working = false
    var result: CleanResult?
    var running = Set<String>()

    var chosen: [Leftover] { (leftovers ?? []).filter { selected.contains($0.id) } }

    func refreshRunning() {
        running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    func load() async {
        guard !loading else { return }
        loading = true
        refreshRunning()
        apps = await Uninstaller().apps()
        loading = false
        loaded = true
    }

    func inspect(_ app: InstalledApp) async {
        refreshRunning()
        leftovers = nil
        selected = []
        target = app
        let found = await Uninstaller().leftovers(for: app)
        guard target == app else { return }
        selected = Set(found.filter(\.recommended).map(\.id))
        leftovers = found
    }

    func uninstall() async {
        guard let app = target, !working else { return }
        working = true
        refreshRunning()
        let items = chosen, live = running
        let r = await Task.detached { Uninstaller().uninstall(app, leftovers: items, running: live) }.value
        if r.moved.contains(app.url) { apps.removeAll { $0 == app } }
        working = false
        target = nil
        result = r
    }
}

struct UninstallView: View {
    @Bindable var model: UninstallModel
    @State private var search = ""

    private var shown: [InstalledApp] {
        search.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        Group {
            if model.loading {
                ProgressView("Loading apps…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let largest = model.apps.map(\.size).max() ?? 0
                List(shown) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: AppIcons.icon(path: app.url.path))
                            .resizable().frame(width: 36, height: 36).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).fontWeight(.medium)
                            Text(app.isRunning(model.running) ? "Running; quit it to uninstall" : app.bundleID)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 16)
                        SizeMeter(size: app.size, largest: largest)
                        Button("Uninstall…") { Task { await model.inspect(app) } }
                            .disabled(app.isRunning(model.running) || model.working)
                            .padding(.leading, 8)
                    }
                    .padding(.vertical, 5)
                    .help(app.url.path)
                }
                .overlay { if shown.isEmpty && !search.isEmpty { ContentUnavailableView.search(text: search) } }
                .searchable(text: $search, prompt: "Search apps")
            }
        }
        .toolbar {
            Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.load() } }
                .disabled(model.loading || model.working)
        }
        .task { if !model.loaded { await model.load() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshRunning()
        }
        .sheet(item: $model.target) { UninstallSheet(app: $0, model: model) }
    }
}

struct UninstallSheet: View {
    let app: InstalledApp
    @Bindable var model: UninstallModel

    private var total: Int64 { model.chosen.reduce(app.size) { $0 + $1.size } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(nsImage: AppIcons.icon(path: app.url.path))
                    .resizable().frame(width: 52, height: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Uninstall \(app.name)").font(.title2.bold())
                    Text("The app (\(bytes(app.size))) and the selected files will be moved to the Trash.").foregroundStyle(.secondary)
                }
            }
            if let leftovers = model.leftovers {
                if leftovers.isEmpty {
                    ContentUnavailableView("No Leftover Files", systemImage: "checkmark.circle",
                                           description: Text("No files could be confirmed as belonging to this app."))
                } else {
                    List(leftovers) { row($0) }
                }
            } else {
                ProgressView("Looking for related files…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Text("Total \(bytes(total))").font(.headline).monospacedDigit()
                Spacer()
                if model.working { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel) { model.target = nil }.keyboardShortcut(.cancelAction)
                Button("Move to Trash") { Task { await model.uninstall() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.leftovers == nil)
            }
            .disabled(model.working)
        }
        .padding(20)
        .frame(width: 580, height: 460)
        .tint(.ember)
        .interactiveDismissDisabled(model.working)
    }

    private func row(_ item: Leftover) -> some View {
        Toggle(isOn: Binding(
            get: { model.selected.contains(item.id) },
            set: { on in if on { model.selected.insert(item.id) } else { model.selected.remove(item.id) } }
        )) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text((item.url.path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle)
                    Text(item.note).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(bytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .help(item.url.path)
        .disabled(model.working)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }
}
