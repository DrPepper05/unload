import Foundation
import Testing
@testable import UnloadCore

/// A fake Mac inside a temporary folder: fixed clock, chosen running apps, canned command output.
struct FakeEnvironment: SystemEnvironment {
    let root: URL
    var home: URL { root.appendingPathComponent("Users/test") }
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var running: Set<String> = []
    var commands: [String: String] = [:]
    var lastUsed: [String: Date] = [:]

    func runningProcessNames() -> Set<String> { running }
    func run(_ argv: [String]) -> String? { commands[argv.joined(separator: " ")] }
    func lastUsedDate(of url: URL) -> Date? { lastUsed[url.lastPathComponent] }
    func volumeCapacity() -> (total: Int64, available: Int64)? { (245_000_000_000, 4_900_000_000) }

    /// The fake Trash is a folder inside the fake home, so tests never touch the real Trash.
    func moveToTrash(_ url: URL) throws {
        let trash = home.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
    }
}

/// Builds the fake disk and removes it afterwards.
final class Sandbox {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("unload-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Users/test"), withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var env: FakeEnvironment { FakeEnvironment(root: root) }

    /// Creates a file of `bytes` bytes at a home-relative ("~/...") or root-relative ("/...") path.
    @discardableResult
    func file(_ path: String, bytes: Int = 100_000, modified: Date? = nil) throws -> URL {
        let url = env.resolve(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
        return url
    }

    func app(_ name: String, bundleID: String, bytes: Int = 300_000) throws {
        let plist: NSDictionary = ["CFBundleIdentifier": bundleID, "CFBundleExecutable": name]
        let contents = env.resolve("/Applications/\(name).app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        try file("/Applications/\(name).app/Contents/MacOS/\(name)", bytes: bytes)
    }
}

func everything() -> ScanOptions {
    var o = ScanOptions()
    o.minBytes = 0
    return o
}

@Suite struct ScannerTests {
    @Test func findsCachesAndSortsSafeBeforeReview() throws {
        let box = try Sandbox()
        try box.file("~/.npm/_cacache/a", bytes: 400_000)
        try box.file("~/.gradle/caches/b", bytes: 900_000)
        try box.file("~/.Trash/old.zip", bytes: 2_000_000)

        let result = Scanner(env: box.env).scan(everything())

        #expect(result.findings.map(\.ruleID) == ["gradle.cache", "npm.cache", "trash"])
        #expect(result.findings.map(\.number) == [1, 2, 3])
        #expect(result.findings[0].risk == .safe)
        #expect(result.findings[2].risk == .review)
        #expect(result.findings[0].bytes >= 900_000)
    }

    @Test func sameDiskGivesSameList() throws {
        let box = try Sandbox()
        try box.file("~/.npm/_cacache/a", bytes: 300_000)
        try box.file("~/code/web/package.json")
        try box.file("~/code/web/node_modules/x/index.js", bytes: 500_000)

        let first = Scanner(env: box.env).scan(everything())
        let second = Scanner(env: box.env).scan(everything())
        #expect(first == second)
    }

    @Test func buildFolderNeedsItsMarkerFile() throws {
        let box = try Sandbox()
        try box.file("~/code/real/package.json")
        try box.file("~/code/real/node_modules/lib/a.js", bytes: 200_000)
        try box.file("~/code/real/node_modules/lib/node_modules/nested/b.js", bytes: 200_000)
        try box.file("~/code/fake/node_modules/c.js", bytes: 200_000)       // no package.json: not a project
        try box.file("~/code/rusty/Cargo.toml")
        try box.file("~/code/rusty/target/debug/app", bytes: 300_000)
        try box.file("~/code/notrust/target/thing", bytes: 300_000)          // no Cargo.toml

        let paths = Scanner(env: box.env).scan(everything()).findings.flatMap(\.paths)

        #expect(paths.contains { $0.hasSuffix("code/real/node_modules") })
        #expect(paths.contains { $0.hasSuffix("code/rusty/target") })
        #expect(!paths.contains { $0.contains("code/fake") })
        #expect(!paths.contains { $0.contains("code/notrust") })
        #expect(!paths.contains { $0.contains("lib/node_modules") })        // counted once, inside its parent
    }

    @Test func pythonEnvironmentNeedsPyvenvCfg() throws {
        let box = try Sandbox()
        try box.file("~/uni/proj/.venv/pyvenv.cfg")
        try box.file("~/uni/proj/.venv/lib/big.so", bytes: 300_000)
        try box.file("~/uni/other/.venv/notes.txt")                         // not a Python environment

        let paths = Scanner(env: box.env).scan(everything()).findings.flatMap(\.paths)
        #expect(paths.contains { $0.hasSuffix("uni/proj/.venv") })
        #expect(!paths.contains { $0.contains("uni/other") })
    }

    @Test func runningAppIsReportedNotIgnored() throws {
        let box = try Sandbox()
        try box.file("~/Library/Caches/Google/Chrome/data", bytes: 300_000)
        var env = box.env
        env.running = ["Google Chrome"]

        let chrome = try #require(Scanner(env: env).scan(everything()).findings.first { $0.ruleID == "chrome.cache" })
        #expect(chrome.blockedBy == ["Google Chrome"])
    }

    @Test func keepsNewestClaudeVersionComparingNumbers() throws {
        let box = try Sandbox()
        for v in ["2.1.9", "2.1.10", "2.1.341"] { try box.file("~/.local/share/claude/versions/\(v)", bytes: 200_000) }

        let old = try #require(Scanner(env: box.env).scan(everything()).findings.first { $0.ruleID == "claude.oldversions" })
        #expect(old.paths.map { URL(fileURLWithPath: $0).lastPathComponent } == ["2.1.9", "2.1.10"])
        #expect(old.title.contains("2.1.9, 2.1.10"))
    }

    @Test func keepsNvmDefaultAndNewest() throws {
        let box = try Sandbox()
        for v in ["v18.20.7", "v20.11.0", "v20.19.5", "v24.1.0"] { try box.file("~/.nvm/versions/node/\(v)/bin/node", bytes: 200_000) }
        try box.file("~/.nvm/alias/default")
        try "20".write(to: box.env.resolve("~/.nvm/alias/default"), atomically: true, encoding: .utf8)

        let old = try #require(Scanner(env: box.env).scan(everything()).findings.first { $0.ruleID == "nvm.oldversions" })
        #expect(old.paths.map { URL(fileURLWithPath: $0).lastPathComponent } == ["v18.20.7", "v20.11.0"])
    }

    @Test func orphanOnlyWhenOwnerAppIsMissing() throws {
        let box = try Sandbox()
        try box.file("~/.cursor/extensions/big", bytes: 300_000)
        #expect(Scanner(env: box.env).scan(everything()).findings.contains { $0.ruleID == "orphan.cursor" })

        try box.app("Cursor", bundleID: "com.todesktop.cursor")
        #expect(!Scanner(env: box.env).scan(everything()).findings.contains { $0.ruleID == "orphan.cursor" })
    }

    @Test func simulatorsUseXcodesOwnDeleteCommand() throws {
        let box = try Sandbox()
        var env = box.env
        env.commands["xcrun simctl runtime list -j"] = """
        {"AAA": {"identifier": "AAA", "version": "18.0", "sizeBytes": 27000000000,
                 "platformIdentifier": "com.apple.platform.iphonesimulator", "path": "/Library/Developer/CoreSimulator/Volumes/iOS_22A3351"},
         "BBB": {"identifier": "BBB", "version": "11.0", "sizeBytes": 5000000000,
                 "platformIdentifier": "com.apple.platform.watchsimulator"}}
        """
        let sims = Scanner(env: env).scan(everything()).findings.filter { $0.ruleID == "xcode.simulators" }
        #expect(sims.map(\.title) == ["iOS 18.0 Simulator", "watchOS 11.0 Simulator"])
        #expect(sims[0].removal == .command(["xcrun", "simctl", "runtime", "delete", "AAA"]))
    }

    @Test func unusedAppsSkipAppleAndRecentAndUnknown() throws {
        let box = try Sandbox()
        try box.app("OldTool", bundleID: "com.example.old")
        try box.app("FreshTool", bundleID: "com.example.fresh")
        try box.app("NoDate", bundleID: "com.example.nodate")
        try box.app("Keynote", bundleID: "com.apple.iWork.Keynote")
        var env = box.env
        let day: TimeInterval = 86_400
        env.lastUsed = ["OldTool.app": env.now - 400 * day, "FreshTool.app": env.now - 10 * day,
                        "Keynote.app": env.now - 900 * day]

        let apps = Scanner(env: env).scan(everything()).findings.filter { $0.ruleID == "apps.unused" }
        #expect(apps.map(\.title) == ["OldTool (last opened 400 days ago)"])
        #expect(apps[0].removal == .trash)
    }

    /// Regression: Chrome was open but Spotlight said "last opened 298 days ago".
    @Test func runningAppIsNeverUnused() throws {
        let box = try Sandbox()
        try box.app("Google Chrome", bundleID: "com.google.Chrome")
        var env = box.env
        env.lastUsed = ["Google Chrome.app": env.now - 298 * 86_400]
        env.running = ["Google Chrome"]
        #expect(!Scanner(env: env).scan(everything()).findings.contains { $0.ruleID == "apps.unused" })
    }

    /// Regression: Tailscale's network extension was active, yet the app was offered for the Trash.
    @Test func appWithActiveSystemExtensionIsNeverUnused() throws {
        let box = try Sandbox()
        try box.app("Tailscale", bundleID: "io.tailscale.ipn.macsys")
        var env = box.env
        env.lastUsed = ["Tailscale.app": env.now - 297 * 86_400]
        env.commands["systemextensionsctl list"] =
            "*\t*\tW5364U7YZB\tio.tailscale.ipn.macsys.network-extension (1.94.2/101.94.2)\tTailscale Network Extension\t[activated enabled]"
        #expect(!Scanner(env: env).scan(everything()).findings.contains { $0.ruleID == "apps.unused" })
    }

    @Test func projectTitleShowsParentFolder() throws {
        let box = try Sandbox()
        try box.file("~/AndroidStudioProjects/PMD_App/app/build.gradle")
        try box.file("~/AndroidStudioProjects/PMD_App/app/build/out.apk", bytes: 200_000)
        let titles = Scanner(env: box.env).scan(everything()).findings.map(\.title)
        #expect(titles.contains("build in PMD_App/app"))
    }

    @Test func smallItemsAreHiddenByDefault() throws {
        let box = try Sandbox()
        try box.file("~/.npm/_cacache/a", bytes: 100_000)
        #expect(Scanner(env: box.env).scan().findings.isEmpty)   // default minimum is 50 MB
    }
}

@Suite struct DoctorTests {
    @Test func levels() {
        let d = Doctor(env: FakeEnvironment(root: URL(fileURLWithPath: "/nonexistent")))
        #expect(d.level((245_000_000_000, 4_900_000_000)) == .critical)
        #expect(d.level((245_000_000_000, 15_000_000_000)) == .low)
        #expect(d.level((245_000_000_000, 80_000_000_000)) == .ok)
    }

    @Test func parsesSwap() {
        #expect(Doctor.swapUsedBytes("total = 1024.00M  used = 273.25M  free = 750.75M  (encrypted)") == 286_523_392)
        #expect(Doctor.swapUsedBytes("total = 0.00M  used = 0.00M  free = 0.00M") == 0)
    }
}

@Suite struct FormatTests {
    @Test func bytes() {
        #expect(ByteFormat.string(27_000_000_000) == "27.0 GB")
        #expect(ByteFormat.string(874_000_000) == "874 MB")
        #expect(ByteFormat.string(52_000) == "52 KB")
    }

    @Test func versionOrder() {
        #expect(Version.isOlder("2.1.9", than: "2.1.10"))
        #expect(Version.isOlder("v18.20.7", than: "v20.19.5"))
        #expect(!Version.isOlder("2.1.346", than: "2.1.345"))
    }
}
