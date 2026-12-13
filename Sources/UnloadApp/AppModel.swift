import AppKit
import SwiftUI
import UnloadCore

/// What kind of thing a finding is, for colors and the breakdown.
enum Kind: String, CaseIterable, Identifiable {
    case xcode, packages, builds, appCaches, vms, leftovers, apps, trash

    var id: String { rawValue }

    init(ruleID: String) {
        let prefix = ruleID.split(separator: ".").first.map(String.init) ?? ruleID
        switch prefix {
        case "xcode": self = .xcode
        case "project": self = .builds
        case "orphan": self = .leftovers
        case "apps": self = .apps
        case "trash": self = .trash
        case "android", "virtualbox", "expo": self = .vms
        case "vscode", "cursor", "chrome", "spotify", "discord", "slack": self = .appCaches
        default: self = .packages
        }
    }

    var name: String {
        switch self {
        case .xcode: "Xcode"
        case .packages: "Package caches"
        case .builds: "Build folders"
        case .appCaches: "App caches"
        case .vms: "VMs & SDKs"
        case .leftovers: "Leftovers"
        case .apps: "Unused apps"
        case .trash: "Trash"
        }
    }

    var color: Color {
        switch self {
        case .xcode: Palette.sky
        case .packages: Palette.gold
        case .builds: Palette.copper
        case .appCaches: Palette.amber
        case .vms: Palette.teal
        case .leftovers: Palette.sand
        case .apps: Palette.lilac
        case .trash: Palette.bone.opacity(0.7)
        }
    }

    var symbol: String {
        switch self {
        case .xcode: "hammer"
        case .packages: "shippingbox"
        case .builds: "folder"
        case .appCaches: "app.dashed"
        case .vms: "cpu"
        case .leftovers: "puzzlepiece.extension"
        case .apps: "app.badge"
        case .trash: "trash"
        }
    }
}

extension Finding: Identifiable {
    public var id: Int { number }
    var kind: Kind { Kind(ruleID: ruleID) }
}

enum Section: String, CaseIterable, Identifiable {
    case overview, cleanup, insights
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Overview"
        case .cleanup: "Cleanup"
        case .insights: "Space explained"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "circle.dashed.inset.filled"
        case .cleanup: "square.grid.2x2"
        case .insights: "text.magnifyingglass"
        }
    }
}

typealias Capacity = (total: Int64, available: Int64)

@MainActor @Observable
final class AppModel {
    enum Phase { case idle, scanning, ready, cleaning, done }

    var phase = Phase.idle
    var section = Section.overview
    var capacity: Capacity?
    var capacityBefore: Capacity?

    // Scanning
    var steps: [String] = []
    var checks = 0
    var scanStarted = Date()

    // Results
    var findings: [Finding] = []
    var blockers: [Int: String] = [:]
    var selected: Set<Int> = []
    var focused: Int?
    var hidden: [DoctorReport.Hidden] = []
    var folders: [DoctorReport.Folder] = []
    var foldersLoading = false
    var scannedAt: Date?
    var showReview = false

    // Cleaning
    var order: [Int] = []
    var outcomes: [Int: CleanOutcome] = [:]
    var current: Int?

    init() {
        capacity = LiveEnvironment().volumeCapacity()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBlockers() }
        }
    }

    // MARK: Derived

    func finding(_ n: Int) -> Finding? { findings.first { $0.number == n } }
    var safeBytes: Int64 { findings.filter { $0.risk == .safe }.reduce(0) { $0 + $1.bytes } }
    var reviewBytes: Int64 { findings.filter { $0.risk == .review }.reduce(0) { $0 + $1.bytes } }
    var hiddenBytes: Int64 { hidden.compactMap(\.bytes).reduce(0, +) }
    var selectedFindings: [Finding] { findings.filter { selected.contains($0.number) } }
    var selectedBytes: Int64 { selectedFindings.reduce(0) { $0 + $1.bytes } }
    /// Space that comes back right away (Trash items only count once the Trash is emptied).
    var selectedFreedNow: Int64 { selectedFindings.filter { $0.removal != .trash }.reduce(0) { $0 + $1.bytes } }
    var selectedToTrash: Int64 { selectedFindings.filter { $0.removal == .trash }.reduce(0) { $0 + $1.bytes } }

    func bytes(of kind: Kind) -> Int64 { findings.filter { $0.kind == kind }.reduce(0) { $0 + $1.bytes } }
    var kindsPresent: [Kind] { Kind.allCases.filter { bytes(of: $0) > 0 }.sorted { bytes(of: $0) > bytes(of: $1) } }

    var level: DoctorReport.Level { Doctor.level(capacity) }

    // MARK: Actions

    func scan() {
        guard phase != .scanning else { return }
        phase = .scanning
        section = .overview
        steps = []
        checks = 0
        scanStarted = Date()
        selected = []
        focused = nil
        outcomes = [:]
        let env = LiveEnvironment()
        capacity = env.volumeCapacity()
        var options = ScanOptions()
        options.onProgress = { [weak self] step in
            Task { @MainActor in self?.progress(step) }
        }
        let fixed = options
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Scanner(env: env).scan(fixed)
            let hidden = Doctor(env: env).hiddenItems(result)
            await self?.finish(result, hidden: hidden)
        }
    }

    private func progress(_ step: String) {
        checks += 1
        steps.append(step)
        if steps.count > 6 { steps.removeFirst(steps.count - 6) }
    }

    private func finish(_ result: ScanResult, hidden: [DoctorReport.Hidden]) {
        withAnimation(.smooth(duration: 0.6)) {
            findings = result.findings
            self.hidden = hidden
            scannedAt = Date()
            phase = .ready
            focused = findings.first?.number
        }
        refreshBlockers()
        loadFolders()
    }

    func loadFolders() {
        foldersLoading = true
        Task.detached(priority: .utility) { [weak self] in
            let folders = Doctor(env: LiveEnvironment()).biggestFolders()
            await MainActor.run { [weak self] in
                withAnimation(.smooth) {
                    self?.folders = folders
                    self?.foldersLoading = false
                }
            }
        }
    }

    func refreshBlockers() {
        guard !findings.isEmpty, phase == .ready else { return }
        let env = LiveEnvironment()
        let running = env.runningProcessNames()
        let cleaner = Cleaner(env: env)
        var b: [Int: String] = [:]
        for f in findings { if let why = cleaner.blocker(for: f, running: running) { b[f.number] = why } }
        blockers = b
        selected.subtract(b.keys)
    }

    func toggle(_ n: Int) {
        focused = n
        guard blockers[n] == nil else { return }
        withAnimation(.snappy(duration: 0.25)) {
            if selected.contains(n) { selected.remove(n) } else { selected.insert(n) }
        }
    }

    func selectRecommended() {
        withAnimation(.snappy) {
            selected.formUnion(findings.filter { $0.risk == .safe && blockers[$0.number] == nil }.map(\.number))
        }
    }

    func clearSelection() { withAnimation(.snappy) { selected.removeAll() } }

    /// Asks the apps to quit normally (they can still ask to save), then checks again.
    func quitApps(for f: Finding) {
        let names = Set(f.quitFirst + f.blockedBy)
        for app in NSWorkspace.shared.runningApplications {
            let exe = app.executableURL?.lastPathComponent ?? ""
            if names.contains(exe) || names.contains(app.localizedName ?? "") { app.terminate() }
        }
        Task { @MainActor in
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(700))
                refreshBlockers()
                if blockers[f.number] == nil { break }
            }
        }
    }

    func reveal(_ f: Finding) {
        let urls = f.paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func clean() {
        showReview = false
        let chosen = selectedFindings.sorted { $0.bytes > $1.bytes }
        guard !chosen.isEmpty else { return }
        capacityBefore = capacity
        order = chosen.map(\.number)
        outcomes = [:]
        withAnimation(.smooth) { phase = .cleaning }
        Task { @MainActor in
            let env = LiveEnvironment()
            for f in chosen {
                current = f.number
                let outcome = await Task.detached(priority: .userInitiated) {
                    Cleaner(env: env).clean([f])[0].1
                }.value
                withAnimation(.snappy) { outcomes[f.number] = outcome }
            }
            current = nil
            capacity = env.volumeCapacity()
            withAnimation(.smooth(duration: 0.6)) { phase = .done }
        }
    }

    var freedNow: Int64 { outcomes.values.reduce(0) { $0 + $1.freedNow } }
    var movedToTrash: Int64 { outcomes.values.reduce(0) { $0 + $1.inTrash } }

    /// After cleaning: drop what's gone, keep the rest for another round.
    func finishCleaning() {
        let gone = Set(outcomes.compactMap { n, o -> Int? in
            switch o { case .deleted, .trashed, .ranCommand: n; default: nil }
        })
        withAnimation(.smooth) {
            findings.removeAll { gone.contains($0.number) }
            selected = []
            phase = .ready
            section = .overview
        }
        refreshBlockers()
    }
}
