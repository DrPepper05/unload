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
        case .xcode: DataPalette.steel
        case .packages: DataPalette.ochre
        case .builds: DataPalette.terracotta
        case .appCaches: DataPalette.sage
        case .vms: DataPalette.teal
        case .leftovers: DataPalette.sand
        case .apps: DataPalette.rose
        case .trash: DataPalette.stone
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
    /// Real progress, from the steps the scanner reports: rules first, then each top-level home folder.
    var scanFraction = 0.0
    private var rulesDone = 0
    private var foldersDone = 0
    private var homeFolders = 1

    // Motion state, each a 0…1 value driven by an animation (see `Driven`), so any frame can be rendered.
    /// First-launch intro. Plays once; "Replay Intro" in the app menu plays it again.
    var introPlaying = false
    var introProgress = 1.0
    /// Reduce Motion: a still title card that crossfades away, no movement.
    var introStill = false
    /// Results reveal: the total, then categories, then tiles.
    var revealProgress = 1.0
    /// The "done" beat: the freed space lifts out of the ring and the numbers roll.
    var celebrate = 1.0
    /// Items leave the cleaning list one by one.
    var departed: Set<Int> = []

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
        scanFraction = 0
        rulesDone = 0
        foldersDone = 0
        homeFolders = Self.countHomeFolders()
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
        if step.hasPrefix("Build folders in ~/") { foldersDone += 1 }
        else if step == "Build folders in your projects" { rulesDone = Catalog.rules.count }
        else { rulesDone += 1 }
        // Real progress: the catalog rules are quick, the project walk is most of the time.
        let real = 0.3 * Double(rulesDone) / Double(max(1, Catalog.rules.count))
            + 0.7 * Double(foldersDone) / Double(max(1, homeFolders))
        // Shown slow-to-fast (Tsinghua 2022): a convex curve of the real value. It never runs ahead of the truth.
        scanFraction = max(scanFraction, min(0.97, pow(real, 1.35)))
    }

    /// Top-level folders in your home that the project search will walk (same rules as the scanner).
    static func countHomeFolders() -> Int {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let items = (try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return max(1, items.filter { url in
            let name = url.lastPathComponent
            let dir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return dir && !name.hasPrefix(".") && name != "node_modules" && !Scanner.projectSkipNames.contains(name)
        }.count)
    }

    private func finish(_ result: ScanResult, hidden: [DoctorReport.Hidden]) {
        // A decisive settle: the bar completes, then the results arrive in stages.
        withAnimation(.smooth(duration: 0.3)) { scanFraction = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Motion.reduced ? 0 : 350))
            revealProgress = 0
            withAnimation(Motion.scene) {
                findings = result.findings
                self.hidden = hidden
                scannedAt = Date()
                phase = .ready
                focused = findings.first?.number
            }
            withAnimation(Motion.reduced ? .easeInOut(duration: 0.3) : .linear(duration: 2.4)) { revealProgress = 1 }
            refreshBlockers()
            loadFolders()
        }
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
        withAnimation(Motion.state) {
            if selected.contains(n) { selected.remove(n) } else { selected.insert(n) }
        }
    }

    func selectRecommended() {
        withAnimation(Motion.state) {
            selected.formUnion(findings.filter { $0.risk == .safe && blockers[$0.number] == nil }.map(\.number))
        }
    }

    func clearSelection() { withAnimation(Motion.state) { selected.removeAll() } }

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
        departed = []
        celebrate = 0
        withAnimation(Motion.scene) { phase = .cleaning }
        Task { @MainActor in
            let env = LiveEnvironment()
            for f in chosen {
                current = f.number
                let outcome = await Task.detached(priority: .userInitiated) {
                    Cleaner(env: env).clean([f])[0].1
                }.value
                withAnimation(Motion.state) { outcomes[f.number] = outcome }
                // What was removed leaves the list (it moves out, it doesn't vanish); skips and failures stay.
                switch outcome {
                case .deleted, .trashed, .ranCommand:
                    try? await Task.sleep(for: .milliseconds(Motion.reduced ? 0 : 260))
                    withAnimation(Motion.scene) { _ = departed.insert(f.number) }
                default: break
                }
            }
            current = nil
            capacity = env.volumeCapacity()
            withAnimation(Motion.scene) { phase = .done }
            // The celebration: one slower beat (rulebook §7, opening 5).
            withAnimation(Motion.reduced ? .easeInOut(duration: 0.3) : .smooth(duration: 1.6)) { celebrate = 1 }
        }
    }

    var freedNow: Int64 { outcomes.values.reduce(0) { $0 + $1.freedNow } }
    var movedToTrash: Int64 { outcomes.values.reduce(0) { $0 + $1.inTrash } }

    /// After cleaning: drop what's gone, keep the rest for another round.
    func finishCleaning() {
        let gone = Set(outcomes.compactMap { n, o -> Int? in
            switch o { case .deleted, .trashed, .ranCommand: n; default: nil }
        })
        withAnimation(Motion.scene) {
            findings.removeAll { gone.contains($0.number) }
            selected = []
            phase = .ready
            section = .overview
        }
        refreshBlockers()
    }

    // MARK: Intro

    static let introSeenKey = "introSeen.v1"
    static let introDuration = 9.0

    func startIntroIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.introSeenKey) else { return }
        playIntro()
    }

    /// Plays the intro: three beats over ~9 s. Marked as seen right away, so it never plays twice by accident.
    func playIntro() {
        guard phase != .scanning, phase != .cleaning else { return }
        UserDefaults.standard.set(true, forKey: Self.introSeenKey)
        section = .overview
        introStill = Motion.reduced
        introProgress = 0
        introPlaying = true
        let duration = introStill ? 3.2 : Self.introDuration
        withAnimation(.linear(duration: duration)) {
            introProgress = 1
        } completion: { [weak self] in
            guard let self, self.introPlaying else { return }
            if self.introStill { self.skipIntro() } else { self.introPlaying = false }
        }
    }

    /// Skip at any moment: a short crossfade to the real screen (no fast-forward).
    func skipIntro() {
        guard introPlaying else { return }
        withAnimation(.easeInOut(duration: 0.45)) { introPlaying = false }
    }
}
