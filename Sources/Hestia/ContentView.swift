import AppKit
import HestiaCore
import SwiftUI

enum Page: Hashable {
    case junk(HestiaCore.Category)
    case uninstall
}

struct ContentView: View {
    @Bindable var model: Model
    @State private var page: Page? = .junk(.appCaches)
    @State private var uninstaller = UninstallModel()
    @State private var confirming = false

    private var category: HestiaCore.Category? {
        if case .junk(let c) = page { c } else { nil }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Section("Clean Up") {
                    ForEach(HestiaCore.Category.allCases) { c in
                        Label { Text(c.title) } icon: { IconTile(symbol: c.symbol, color: c.color) }
                            .padding(.vertical, 3)
                            .badge(model.items.isEmpty ? nil : Text(bytes(model.total(model.items(in: c)))))
                            .tag(Page.junk(c))
                    }
                }
                Section("Apps") {
                    Label { Text("Uninstall") } icon: { IconTile(symbol: "trash", color: .red) }
                        .padding(.vertical, 3)
                        .tag(Page.uninstall)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { summary }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            if page == .uninstall {
                UninstallView(model: uninstaller).navigationTitle("Uninstall")
            } else {
                junk
            }
        }
        .tint(.ember)
        .task { if model.phase == .idle { await model.scan() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshRunning()
        }
        .confirmationDialog("Move \(itemCount(model.chosen.count)) to the Trash?", isPresented: $confirming) {
            Button("Move to Trash") { Task { await model.clean() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Total \(bytes(model.chosenBytes)). Space is only freed once you empty the Trash.")
        }
        .sheet(isPresented: Binding(get: { model.result != nil }, set: { if !$0 { model.result = nil } })) {
            if let r = model.result { ResultView(result: r) }
        }
        .sheet(isPresented: Binding(get: { uninstaller.result != nil }, set: { if !$0 { uninstaller.result = nil } })) {
            if let r = uninstaller.result { ResultView(result: r) }
        }
    }

    @ViewBuilder private var summary: some View {
        if !model.items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Found").font(.caption).foregroundStyle(.secondary)
                Text(bytes(model.total(model.items)))
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                ShareBar(parts: HestiaCore.Category.allCases.map { ($0.color, model.total(model.items(in: $0))) })
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .accessibilityElement(children: .combine)
        }
    }

    private var junk: some View {
        detail
            .navigationTitle(category?.title ?? "Hestia")
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .toolbar {
                if category == .projects {
                    Button("Project Folder…", systemImage: "folder") { model.chooseProjectRoot() }
                        .disabled(model.busy)
                }
                Button("Rescan", systemImage: "arrow.clockwise") { Task { await model.scan() } }
                    .disabled(model.busy)
            }
    }

    @ViewBuilder private var detail: some View {
        if model.phase == .scanning {
            VStack(spacing: 16) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.ember.gradient)
                    .accessibilityHidden(true)
                Text("Scanning").font(.title2.weight(.semibold))
                ProgressView(value: model.progress).frame(width: 240)
                Text("No files will be changed").font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let category {
            let list = model.items(in: category)
            if list.isEmpty {
                ContentUnavailableView("Nothing to Clean Up", systemImage: "checkmark.circle")
            } else {
                let largest = list.map(\.size).max() ?? 0
                List {
                    header(category, list).listRowSeparator(.hidden)
                    ForEach(list) { row($0, largest: largest) }
                }
            }
        }
    }

    private func header(_ c: HestiaCore.Category, _ list: [JunkItem]) -> some View {
        let picked = list.filter { model.selected.contains($0.id) && !model.inUse($0) }
        return HStack(spacing: 14) {
            IconTile(symbol: c.symbol, color: c.color, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(bytes(model.total(list)))
                    .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                Text(c.blurb).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(picked.count) of \(list.count) selected")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private func row(_ item: JunkItem, largest: Int64) -> some View {
        let inUse = model.inUse(item)
        return Toggle(isOn: Binding(
            get: { model.selected.contains(item.id) && !inUse },
            set: { on in if on { model.selected.insert(item.id) } else { model.selected.remove(item.id) } }
        )) {
            HStack(spacing: 10) {
                ItemIcon(item: item)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(inUse ? "The app is running; quit it to clean this" : item.note)
                        .font(.caption)
                        .foregroundStyle(inUse ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
                Spacer(minLength: 16)
                SizeMeter(size: item.size, largest: largest, color: item.category.color)
            }
            .padding(.leading, 6)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .disabled(inUse || model.busy)
        .help(item.url.path)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }

    private var footer: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(bytes(model.chosenBytes)) selected")
                    .font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                Text("\(itemCount(model.chosen.count)) across all categories").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if model.phase == .cleaning { ProgressView().controlSize(.small) }
            Button("Move to Trash…") { model.refreshRunning(); confirming = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.phase != .ready || model.chosen.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct ResultView: View {
    let result: CleanResult
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: result.moved.isEmpty ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(result.moved.isEmpty ? Color.orange : Color.green)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Moved \(bytes(result.movedBytes)) to the Trash").font(.title2.bold())
                    Text("Check that everything still works, then empty the Trash to free the space.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !result.failed.isEmpty {
                Text("\(itemCount(result.failed.count)) not moved").font(.headline)
                List(result.failed, id: \.id) { f in
                    VStack(alignment: .leading) {
                        Text(f.name)
                        Text(f.reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(height: 160)
            }
            HStack {
                Spacer()
                Button("Open Trash") {
                    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appending(path: ".Trash"))
                    dismiss()
                }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .tint(.ember)
    }
}
