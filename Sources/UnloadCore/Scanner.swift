import Foundation

public struct ScanOptions: Sendable {
    /// Items smaller than this are left out of the list.
    public var minBytes: Int64 = 50_000_000
    /// Look for build folders (node_modules, target, ...) inside code projects.
    public var includeProjects = true
    /// Where to look for code projects.
    public var projectRoots: [String] = ["~"]
    /// How deep to look for projects.
    public var maxDepth = 8
    /// Called with a short description of each step, for progress displays. Doesn't affect results.
    public var onProgress: (@Sendable (String) -> Void)? = nil

    public init() {}
}

/// Turns rules into a numbered list of findings. It only reads: nothing here deletes or changes anything.
/// The same disk always gives the same list, in the same order.
public struct Scanner: Sendable {
    let env: any SystemEnvironment
    let rules: [Rule]
    let artifacts: [ArtifactSpec]

    public init(env: any SystemEnvironment, rules: [Rule] = Catalog.rules, artifacts: [ArtifactSpec] = Catalog.artifacts) {
        self.env = env
        self.rules = rules
        self.artifacts = artifacts
    }

    public func scan(_ options: ScanOptions = ScanOptions()) -> ScanResult {
        let running = env.runningProcessNames()
        var found: [Finding] = []
        for rule in rules {
            options.onProgress?(rule.title)
            found += findings(for: rule, running: running)
        }
        if options.includeProjects {
            options.onProgress?("Build folders in your projects")
            found += projectFindings(options)
        }
        found = found.filter { $0.bytes > 0 && $0.bytes >= options.minBytes }
        found.sort { a, b in
            if a.risk.rank != b.risk.rank { return a.risk.rank < b.risk.rank }
            if a.bytes != b.bytes { return a.bytes > b.bytes }
            return (a.paths.first ?? "") < (b.paths.first ?? "")
        }
        for i in found.indices { found[i].number = i + 1 }
        return ScanResult(version: Unload.version, createdAt: env.now, findings: found)
    }

    // MARK: - Rules

    func findings(for rule: Rule, running: Set<String>) -> [Finding] {
        let blocked = rule.quitFirst.filter { running.contains($0) }
        switch rule.locator {
        case .paths(let paths):
            return item(rule, urls: existing(paths), blocked: blocked).map { [$0] } ?? []

        case .orphan(let paths, let ownerApps):
            let ownerInstalled = ownerApps.contains { app in
                DiskUsage.exists(env.resolve("/Applications/\(app)")) || DiskUsage.exists(env.resolve("~/Applications/\(app)"))
            }
            if ownerInstalled { return [] }
            return item(rule, urls: existing(paths), blocked: blocked).map { [$0] } ?? []

        case .olderVersions(let dir, let keep):
            let versions = DiskUsage.children(of: env.resolve(dir))
                .filter { !$0.lastPathComponent.hasPrefix(".") }
                .sorted { Version.isOlder($0.lastPathComponent, than: $1.lastPathComponent) }
            let kept = keptVersions(versions.map(\.lastPathComponent), policy: keep)
            let old = versions.filter { !kept.contains($0.lastPathComponent) }
            guard !old.isEmpty else { return [] }
            let names = old.map(\.lastPathComponent).joined(separator: ", ")
            let titled = Rule(id: rule.id, title: "\(rule.title) (\(names))", detail: rule.detail, risk: rule.risk,
                              locator: rule.locator, removal: rule.removal, quitFirst: rule.quitFirst)
            return item(titled, urls: old, blocked: blocked).map { [$0] } ?? []

        case .simulatorRuntimes:
            guard let json = env.run(["xcrun", "simctl", "runtime", "list", "-j"]) else { return [] }
            return SimulatorRuntime.parse(json).map { rt in
                Finding(ruleID: rule.id, title: "\(rt.platformName) \(rt.version) Simulator",
                        detail: rule.detail, risk: rule.risk, paths: rt.path.map { [$0] } ?? [],
                        bytes: rt.sizeBytes, removal: .command(["xcrun", "simctl", "runtime", "delete", rt.identifier]),
                        blockedBy: blocked, quitFirst: rule.quitFirst)
            }

        case .unusedApps(let minIdleDays):
            return unusedApps(rule, minIdleDays: minIdleDays, running: running)
        }
    }

    private func existing(_ paths: [String]) -> [URL] {
        paths.map { env.resolve($0) }.filter { DiskUsage.exists($0) }
    }

    private func item(_ rule: Rule, urls: [URL], blocked: [String]) -> Finding? {
        guard !urls.isEmpty else { return nil }
        let bytes = urls.reduce(Int64(0)) { $0 + DiskUsage.size(of: $1) }
        return Finding(ruleID: rule.id, title: rule.title, detail: rule.detail, risk: rule.risk,
                       paths: urls.map(\.path), bytes: bytes, removal: rule.removal,
                       needsAdmin: urls.contains { DiskUsage.needsAdmin($0) }, blockedBy: blocked,
                       quitFirst: rule.quitFirst)
    }

    private func keptVersions(_ sortedOldestFirst: [String], policy: KeepPolicy) -> Set<String> {
        switch policy {
        case .newest(let n):
            return Set(sortedOldestFirst.suffix(n))
        case .nvmDefaultAndNewest:
            var keep = Set(sortedOldestFirst.suffix(1))
            let alias = (try? String(contentsOf: env.resolve("~/.nvm/alias/default"), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !alias.isEmpty {
                let wanted = alias.hasPrefix("v") ? alias : "v" + alias
                // "20" matches the newest v20.x.y; "v20.19.5" matches exactly.
                if let match = sortedOldestFirst.last(where: { $0 == wanted || $0.hasPrefix(wanted + ".") }) {
                    keep.insert(match)
                } else {
                    return Set(sortedOldestFirst)   // can't tell which one is the default: keep everything
                }
            }
            return keep
        }
    }

    private func unusedApps(_ rule: Rule, minIdleDays: Int, running: Set<String>) -> [Finding] {
        let apps = DiskUsage.children(of: env.resolve("/Applications")).filter { $0.pathExtension == "app" }
        // Apps with an active system extension (VPNs, filters) are in use even if never "opened".
        let extensions = env.run(["systemextensionsctl", "list"]) ?? ""
        return apps.compactMap { app -> Finding? in
            let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            let bundleID = info?["CFBundleIdentifier"] as? String ?? ""
            if bundleID.hasPrefix("com.apple.") { return nil }
            // Spotlight only records launches, so an app that stays open looks unused: skip running apps.
            let executable = info?["CFBundleExecutable"] as? String ?? app.deletingPathExtension().lastPathComponent
            if running.contains(executable) { return nil }
            if !bundleID.isEmpty && extensions.contains(bundleID + ".") { return nil }
            // No Spotlight date means we can't tell: leave it alone rather than guess.
            guard let lastUsed = env.lastUsedDate(of: app) else { return nil }
            let idleDays = Int(env.now.timeIntervalSince(lastUsed) / 86_400)
            guard idleDays >= minIdleDays else { return nil }
            let name = app.deletingPathExtension().lastPathComponent
            return Finding(ruleID: rule.id, title: "\(name) (last opened \(idleDays) days ago)",
                           detail: rule.detail, risk: rule.risk, paths: [app.path],
                           bytes: DiskUsage.size(of: app), removal: rule.removal,
                           needsAdmin: !FileManager.default.isWritableFile(atPath: app.path),
                           quitFirst: [executable])
        }
    }

    // MARK: - Build folders inside projects

    func projectFindings(_ options: ScanOptions) -> [Finding] {
        var out: [Finding] = []
        for root in options.projectRoots {
            walk(env.resolve(root), depth: 0, options: options, into: &out)
        }
        return out
    }

    /// Folders never searched for projects: system data, media libraries, app bundles.
    private static let skipNames: Set<String> = ["Library", "Applications", "Movies", "Music", "Pictures", ".Trash"]
    /// Top-level home folders the project search skips (read-only; lets apps estimate scan progress).
    public static var projectSkipNames: Set<String> { skipNames }
    private static let skipExtensions: Set<String> = ["app", "photoslibrary", "bundle", "framework", "xcarchive"]

    private func walk(_ dir: URL, depth: Int, options: ScanOptions, into out: inout [Finding]) {
        for child in DiskUsage.children(of: dir) where DiskUsage.isDirectory(child) {
            let name = child.lastPathComponent
            if let spec = artifacts.first(where: { $0.folderName == name }), matches(spec, folder: child) {
                out.append(artifactFinding(spec, folder: child))
                continue   // never look inside a build folder
            }
            if name.hasPrefix(".") || name == "node_modules" { continue }
            if depth == 0 && Self.skipNames.contains(name) { continue }
            if depth == 0 { options.onProgress?("Build folders in ~/\(name)") }
            if Self.skipExtensions.contains(child.pathExtension) { continue }
            if depth < options.maxDepth { walk(child, depth: depth + 1, options: options, into: &out) }
        }
    }

    private func matches(_ spec: ArtifactSpec, folder: URL) -> Bool {
        let project = folder.deletingLastPathComponent()
        let beside = spec.markersBeside.isEmpty
            || spec.markersBeside.contains { DiskUsage.exists(project.appendingPathComponent($0)) }
        let inside = spec.markersInside.isEmpty
            || spec.markersInside.contains { DiskUsage.exists(folder.appendingPathComponent($0)) }
        return beside && inside
    }

    private func artifactFinding(_ spec: ArtifactSpec, folder: URL) -> Finding {
        let project = folder.deletingLastPathComponent()
        let idle = projectIdleDays(project)
        let age = idle.map { $0 == 0 ? "changed today" : "last changed \($0) days ago" } ?? "age unknown"
        let parent = project.deletingLastPathComponent().lastPathComponent
        return Finding(ruleID: "project.\(spec.folderName)",
                       title: "\(spec.folderName) in \(parent)/\(project.lastPathComponent)",
                       detail: "Build folder; your code is not touched. Project \(age). Get it back with `\(spec.rebuild)`.",
                       risk: .safe, paths: [folder.path], bytes: DiskUsage.size(of: folder), removal: .delete,
                       needsAdmin: DiskUsage.needsAdmin(folder))
    }

    /// Days since the newest change among the project's own files (build folders excluded).
    private func projectIdleDays(_ project: URL) -> Int? {
        let buildNames = Set(artifacts.map(\.folderName))
        let dates = DiskUsage.children(of: project)
            .filter { !buildNames.contains($0.lastPathComponent) && !$0.lastPathComponent.hasPrefix(".") }
            .compactMap { DiskUsage.modificationDate($0) }
        guard let newest = dates.max() else { return nil }
        return max(0, Int(env.now.timeIntervalSince(newest) / 86_400))
    }
}

/// Compares version strings by their numbers: "2.1.10" is newer than "2.1.9", "v20.19.5" newer than "v18.20.7".
enum Version {
    static func isOlder(_ a: String, than b: String) -> Bool {
        let x = numbers(a), y = numbers(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p < q }
        }
        return a < b
    }

    private static func numbers(_ s: String) -> [Int] {
        s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    }
}

/// One entry of `xcrun simctl runtime list -j`.
struct SimulatorRuntime: Decodable, Equatable {
    let identifier: String
    let version: String
    let sizeBytes: Int64
    let platformIdentifier: String?
    let path: String?

    var platformName: String {
        switch platformIdentifier ?? "" {
        case let p where p.contains("watch"): return "watchOS"
        case let p where p.contains("appletv"): return "tvOS"
        case let p where p.contains("xr"): return "visionOS"
        default: return "iOS"
        }
    }

    static func parse(_ json: String) -> [SimulatorRuntime] {
        guard let data = json.data(using: .utf8),
              let all = try? JSONDecoder().decode([String: SimulatorRuntime].self, from: data) else { return [] }
        return all.values.sorted { $0.identifier < $1.identifier }
    }
}
