import CoreServices
import Foundation

/// Everything the engine needs from the outside world. The real Mac uses
/// `LiveEnvironment`; tests use a fake one, which keeps every scan reproducible.
public protocol SystemEnvironment: Sendable {
    /// The user's home folder.
    var home: URL { get }
    /// The disk root. "/" on a real Mac, a temporary folder in tests.
    var root: URL { get }
    /// The current time (used for "not opened in N days" rules).
    var now: Date { get }
    /// Names of running processes, as `ps -c` shows them (e.g. "Google Chrome").
    func runningProcessNames() -> Set<String>
    /// Runs a command and returns its standard output, or nil if it failed.
    func run(_ argv: [String]) -> String?
    /// When an app or file was last opened, according to Spotlight.
    func lastUsedDate(of url: URL) -> Date?
    /// Total and available bytes of the startup disk.
    func volumeCapacity() -> (total: Int64, available: Int64)?
    /// Moves an item to the user's Trash.
    func moveToTrash(_ url: URL) throws
}

extension SystemEnvironment {
    /// "~/x" → inside home; "/x" → inside root.
    public func resolve(_ path: String) -> URL {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home.appendingPathComponent(String(path.dropFirst(2))) }
        return root.appendingPathComponent(String(path.drop(while: { $0 == "/" })))
    }
}

public struct LiveEnvironment: SystemEnvironment {
    public let home: URL
    public let root: URL
    public let now: Date

    public init(now: Date = Date()) {
        self.home = FileManager.default.homeDirectoryForCurrentUser
        self.root = URL(fileURLWithPath: "/")
        self.now = now
    }

    public func runningProcessNames() -> Set<String> {
        guard let out = run(["ps", "-axco", "comm="]) else { return [] }
        return Set(out.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
    }

    public func run(_ argv: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = argv
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func lastUsedDate(of url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, "kMDItemLastUsedDate" as CFString) as? Date
    }

    public func moveToTrash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    public func volumeCapacity() -> (total: Int64, available: Int64)? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? root.resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity,
              let available = v.volumeAvailableCapacityForImportantUsage else { return nil }
        return (Int64(total), available)
    }
}
