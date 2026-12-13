import Foundation

/// How safe an item is to remove.
public enum Risk: String, Codable, Sendable, CaseIterable {
    /// Rebuildable: caches, build output, things tools download again on their own.
    case safe
    /// Probably unused: real data or apps. Only the user can decide.
    case review

    var rank: Int { self == .safe ? 0 : 1 }
}

/// How an item would be removed. The scan only records this; it never acts on it.
public enum Removal: Codable, Sendable, Equatable {
    /// Delete directly (caches and build output only).
    case delete
    /// Delete what's inside but keep the folder itself (e.g. emptying the Trash).
    case deleteContents
    /// Move to the Trash (anything that isn't a cache), so it can be restored.
    case trash
    /// Use the vendor's own tool, e.g. `xcrun simctl runtime delete <id>`.
    case command([String])
}

/// One numbered line of a scan: something the user can approve or skip.
public struct Finding: Codable, Sendable, Equatable {
    public var number: Int
    public let ruleID: String
    public let title: String
    public let detail: String
    public let risk: Risk
    public let paths: [String]
    public let bytes: Int64
    public let removal: Removal
    /// True if removing it needs the admin password.
    public let needsAdmin: Bool
    /// Running apps that must be quit before this can be removed safely (at scan time).
    public let blockedBy: [String]
    /// Apps that must not be running when this is removed (checked again right before removal).
    public let quitFirst: [String]

    public init(number: Int = 0, ruleID: String, title: String, detail: String, risk: Risk,
                paths: [String], bytes: Int64, removal: Removal,
                needsAdmin: Bool = false, blockedBy: [String] = [], quitFirst: [String] = []) {
        self.number = number
        self.ruleID = ruleID
        self.title = title
        self.detail = detail
        self.risk = risk
        self.paths = paths
        self.bytes = bytes
        self.removal = removal
        self.needsAdmin = needsAdmin
        self.blockedBy = blockedBy
        self.quitFirst = quitFirst
    }
}

/// A saved scan. `unload clean` will act on exactly this list, re-checking each item first.
public struct ScanResult: Codable, Sendable, Equatable {
    public let version: String
    public let createdAt: Date
    public let findings: [Finding]

    public var safeBytes: Int64 { findings.filter { $0.risk == .safe }.reduce(0) { $0 + $1.bytes } }
    public var reviewBytes: Int64 { findings.filter { $0.risk == .review }.reduce(0) { $0 + $1.bytes } }
}

public enum Unload {
    public static let version = "0.3.0"
}
