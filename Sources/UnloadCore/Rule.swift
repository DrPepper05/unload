import Foundation

/// Which versions to keep when a folder holds several versions of a tool.
public enum KeepPolicy: Sendable {
    /// Keep the N newest versions.
    case newest(Int)
    /// Keep nvm's default Node version plus the newest one.
    case nvmDefaultAndNewest
}

/// How a rule finds its items. Every locator only reads.
public enum Locator: Sendable {
    /// Fixed locations; "~/..." is inside home. All existing paths form one item.
    case paths([String])
    /// iOS/watchOS/tvOS simulator images, read from `xcrun simctl runtime list -j`.
    case simulatorRuntimes
    /// A folder of versioned subfolders; everything except the kept versions is one item.
    case olderVersions(dir: String, keep: KeepPolicy)
    /// Leftover data from an app that is no longer installed.
    case orphan(paths: [String], ownerApps: [String])
    /// Apps in /Applications not opened for at least this many days (Apple's apps excluded).
    case unusedApps(minIdleDays: Int)
}

public struct Rule: Sendable {
    public let id: String
    public let title: String
    /// Plain-words explanation shown to the user.
    public let detail: String
    public let risk: Risk
    public let locator: Locator
    public let removal: Removal
    /// Process names that must not be running when this is removed.
    public let quitFirst: [String]

    public init(id: String, title: String, detail: String, risk: Risk, locator: Locator,
                removal: Removal = .delete, quitFirst: [String] = []) {
        self.id = id
        self.title = title
        self.detail = detail
        self.risk = risk
        self.locator = locator
        self.removal = removal
        self.quitFirst = quitFirst
    }
}

/// A rebuildable folder inside a code project, e.g. `node_modules` next to `package.json`.
/// It only counts when the marker file proves what it is.
public struct ArtifactSpec: Sendable {
    public let folderName: String
    /// At least one of these must exist next to the folder (in the project).
    public let markersBeside: [String]
    /// At least one of these must exist inside the folder.
    public let markersInside: [String]
    /// How to get it back, e.g. "npm install".
    public let rebuild: String

    public init(_ folderName: String, beside: [String] = [], inside: [String] = [], rebuild: String) {
        self.folderName = folderName
        self.markersBeside = beside
        self.markersInside = inside
        self.rebuild = rebuild
    }
}
