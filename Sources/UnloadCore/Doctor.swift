import Foundation

/// The read-only health check: how full the disk is, what macOS hides in "System Data",
/// which folders are biggest, and how much a scan could free.
public struct DoctorReport: Codable, Sendable {
    public enum Level: String, Codable, Sendable { case ok, low, critical }

    public struct Hidden: Codable, Sendable {
        public let title: String
        public let bytes: Int64?
        public let explanation: String

        public init(title: String, bytes: Int64?, explanation: String) {
            self.title = title
            self.bytes = bytes
            self.explanation = explanation
        }
    }

    public struct Folder: Codable, Sendable {
        public let path: String
        public let bytes: Int64

        public init(path: String, bytes: Int64) {
            self.path = path
            self.bytes = bytes
        }
    }

    public let totalBytes: Int64?
    public let availableBytes: Int64?
    public let level: Level
    public let hidden: [Hidden]
    public let biggestFolders: [Folder]
    public let scan: ScanResult
}

public struct Doctor: Sendable {
    let env: any SystemEnvironment

    public init(env: any SystemEnvironment) { self.env = env }

    public func examine(options: ScanOptions = ScanOptions()) -> DoctorReport {
        let capacity = env.volumeCapacity()
        let scan = Scanner(env: env).scan(options)
        return DoctorReport(totalBytes: capacity?.total, availableBytes: capacity?.available,
                            level: level(capacity), hidden: hiddenItems(scan),
                            biggestFolders: biggestFolders(), scan: scan)
    }

    /// Under 10 GB (or 5%) free is critical; under 20 GB (or 10%) is low.
    func level(_ c: (total: Int64, available: Int64)?) -> DoctorReport.Level { Self.level(c) }

    public static func level(_ c: (total: Int64, available: Int64)?) -> DoctorReport.Level {
        guard let c, c.total > 0 else { return .ok }
        let share = Double(c.available) / Double(c.total)
        if c.available < 10_000_000_000 || share < 0.05 { return .critical }
        if c.available < 20_000_000_000 || share < 0.10 { return .low }
        return .ok
    }

    /// Things macOS lumps into "System Data" that people can't see in Finder.
    public func hiddenItems(_ scan: ScanResult) -> [DoctorReport.Hidden] {
        var out: [DoctorReport.Hidden] = []
        let sims = scan.findings.filter { $0.ruleID == "xcode.simulators" }
        if !sims.isEmpty {
            out.append(.init(title: "Xcode simulators (\(sims.count))", bytes: sims.reduce(0) { $0 + $1.bytes },
                             explanation: "Stored outside your home folder, so Finder never shows them."))
        }
        if let snaps = env.run(["tmutil", "listlocalsnapshots", "/"]) {
            let count = snaps.split(separator: "\n").filter { $0.contains("com.apple.TimeMachine") }.count
            if count > 0 {
                out.append(.init(title: "Local Time Machine snapshots (\(count))", bytes: nil,
                                 explanation: "macOS removes these by itself when space runs low."))
            }
        }
        if let swap = env.run(["sysctl", "-n", "vm.swapusage"]), let used = Self.swapUsedBytes(swap), used > 0 {
            out.append(.init(title: "Swap (memory moved to disk)", bytes: used,
                             explanation: "Shrinks after a restart, or when you close memory-heavy apps."))
        }
        return out
    }

    /// Parses "total = 1024.00M  used = 273.25M  free = 750.75M" (units K, M, G).
    static func swapUsedBytes(_ s: String) -> Int64? {
        guard let range = s.range(of: #"used = ([0-9.]+)([KMG])"#, options: .regularExpression) else { return nil }
        let token = s[range].replacingOccurrences(of: "used = ", with: "")
        guard let unit = token.last, let value = Double(token.dropLast()) else { return nil }
        let mult: Double = unit == "G" ? 1_073_741_824 : unit == "M" ? 1_048_576 : 1024
        return Int64(value * mult)
    }

    /// The 10 biggest folders directly inside home (hidden ones included).
    public func biggestFolders() -> [DoctorReport.Folder] {
        DiskUsage.children(of: env.home)
            .filter { DiskUsage.isDirectory($0) }
            .map { DoctorReport.Folder(path: $0.path, bytes: DiskUsage.size(of: $0)) }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.path < $1.path }
            .prefix(10)
            .map { $0 }
    }
}
