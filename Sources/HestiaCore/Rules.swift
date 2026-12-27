import Foundation

/// Every location Hestia knows about. Paths are relative to the home folder.
enum Rules {
    struct Known {
        let path: String
        let category: Category
        let name: String
        let note: String
        let recommended: Bool

        init(_ path: String, _ category: Category, _ name: String, _ note: String, _ recommended: Bool) {
            self.path = path
            self.category = category
            self.name = name
            self.note = note
            self.recommended = recommended
        }
    }

    static let known: [Known] = [
        .init(".cache/uv", .devCaches, "uv", "Python package cache; downloaded again when needed", true),
        .init(".npm/_cacache", .devCaches, "npm", "Package download cache", true),
        .init(".npm/_npx", .devCaches, "npx", "Packages cached by npx", true),
        .init(".cargo/registry/cache", .devCaches, "Cargo downloads", "Crate archives; downloaded again when needed", true),
        .init(".cargo/registry/src", .devCaches, "Cargo sources", "Unpacked crates; recreated when needed", true),
        .init(".gradle/caches", .devCaches, "Gradle", "The next build will be slower", true),
        .init("go/pkg/mod", .devCaches, "Go modules", "Downloaded again when needed; private modules require access", true),
        .init("Library/Caches/go-build", .devCaches, "Go build cache", "The next build will be slower", true),
        .init("Library/Caches/goimports", .devCaches, "goimports", "Index; rebuilt automatically", true),
        .init("Library/Caches/gopls", .devCaches, "gopls", "Index; rebuilt automatically", true),
        .init("Library/Caches/Homebrew", .devCaches, "Homebrew", "Downloaded installers", true),
        .init("Library/Caches/pip", .devCaches, "pip", "Package download cache", true),
        .init("Library/Caches/pnpm", .devCaches, "pnpm cache", "Metadata and dlx cache", true),
        .init("Library/Caches/Yarn", .devCaches, "Yarn", "Package download cache", true),
        .init("Library/Caches/CocoaPods", .devCaches, "CocoaPods", "Package download cache", true),
        .init("Library/Caches/node-gyp", .devCaches, "node-gyp", "Node headers", true),
        .init("Library/Caches/org.swift.swiftpm", .devCaches, "SwiftPM", "Package download cache", true),
        .init("Library/pnpm/store", .devCaches, "pnpm store",
              "Projects or global packages may link here, so you may need to rerun pnpm install; files shared with projects free no space", false),
        .init("Library/Caches/ms-playwright", .devCaches, "Playwright browsers", "Requires rerunning playwright install", false),
        .init("Library/Caches/ms-playwright-go", .devCaches, "Playwright (Go)", "Must be reinstalled after removal", false),
        .init(".cache/huggingface", .devCaches, "Hugging Face", "Model files; may also contain a login token", false),
        .init(".cache/whisper", .devCaches, "Whisper models", "Must be downloaded again after removal", false),
        .init(".cache/torch", .devCaches, "PyTorch models", "Must be downloaded again after removal", false),
        .init(".cache/prisma", .devCaches, "Prisma engines", "Downloaded again when needed", false),
    ]

    static let derivedData = "Library/Developer/Xcode/DerivedData"
    static let caches = "Library/Caches"
    static let logs = "Library/Logs"

    /// Cache folders whose name is not the owning app's bundle ID.
    static let owners: [String: String] = [
        "Google": "com.google.Chrome",
        "Firefox": "org.mozilla.firefox",
        "Mozilla": "org.mozilla.firefox",
        "Steam": "com.valvesoftware.steam",
        "JetBrains": "com.jetbrains",
        "BraveSoftware": "com.brave.Browser",
    ]

    /// Browser caches: the only third-party app caches preselected.
    static let recommendedAppCaches: Set<String> = ["Google", "Firefox", "BraveSoftware"]

    static let appCacheNotes: [String: String] = [
        "JetBrains": "Contains Local History, which cannot be recovered once deleted",
        "com.spotify.client": "May contain songs downloaded for offline use",
        "ru.keepcoder.Telegram": "Media cache",
    ]

    /// System-managed folders: never listed and never accepted by the guard.
    static func isSystemManaged(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("com.apple.") || n.hasPrefix("apple") || n.hasPrefix(".")
            || ["cloudkit", "familycircle", "familycircled", "animoji", "phtphenotype", "geoservices", "passkit", "siritts", "sirittsservice",
                "icloudmailagent", "crashreporter", "diagnosticreports", "coresimulator", "discrecording.log", "baseband", "assistant"].contains(n)
    }

    /// Folder name -> does it really look like a generated artifact?
    static func artifactNote(_ url: URL) -> String? {
        let fm = FileManager.default
        let parent = url.deletingLastPathComponent()
        func sibling(_ n: String) -> Bool { fm.fileExists(atPath: parent.appending(path: n).path) }
        func child(_ n: String) -> Bool { fm.fileExists(atPath: url.appending(path: n).path) }
        switch url.lastPathComponent {
        case "node_modules": return sibling("package.json") ? "Restored by reinstalling dependencies" : nil
        case ".next": return sibling("package.json") ? "Next.js build output" : nil
        case "target": return sibling("Cargo.toml") ? "Rust build output" : nil
        case ".build": return sibling("Package.swift") ? "SwiftPM build output" : nil
        case ".venv": return child("pyvenv.cfg") ? "Python virtual environment; manually installed packages must be reinstalled" : nil
        default: return nil
        }
    }

    static let artifactNames: Set<String> = ["node_modules", ".next", "target", ".build", ".venv"]
}
