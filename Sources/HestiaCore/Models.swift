import Foundation

public enum Category: String, CaseIterable, Identifiable, Sendable {
    case appCaches, devCaches, xcode, logs, projects
    public var id: Self { self }

    public var title: String {
        switch self {
        case .appCaches: "App Caches"
        case .devCaches: "Developer Caches"
        case .xcode: "Xcode"
        case .logs: "Logs"
        case .projects: "Project Artifacts"
        }
    }

    public var symbol: String {
        switch self {
        case .appCaches: "app.dashed"
        case .devCaches: "terminal"
        case .xcode: "hammer"
        case .logs: "doc.text"
        case .projects: "folder.badge.gearshape"
        }
    }
}

public struct JunkItem: Identifiable, Hashable, Sendable {
    public let url: URL
    public let category: Category
    public let name: String
    public let note: String
    /// Preselected in the UI. Anything uncertain or costly to rebuild is false.
    public let recommended: Bool
    /// Bundle ID prefix of the app that owns this data, if known.
    public let owner: String?
    public var size: Int64 = 0

    public var id: String { url.path }

    public init(url: URL, category: Category, name: String, note: String,
                recommended: Bool, owner: String? = nil, size: Int64 = 0) {
        self.url = url
        self.category = category
        self.name = name
        self.note = note
        self.recommended = recommended
        self.owner = owner
        self.size = size
    }

    public func isInUse(running: Set<String>) -> Bool {
        guard let owner = owner?.lowercased() else { return false }
        return running.contains {
            let id = $0.lowercased()
            return id == owner || id.hasPrefix(owner + ".")
        }
    }
}
