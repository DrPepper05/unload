import Foundation
import Testing
@testable import UnloadCore

@Suite struct CleanerTests {
    func scanAll(_ env: FakeEnvironment) -> [Finding] { Scanner(env: env).scan(everything()).findings }
    func first(_ id: String, _ env: FakeEnvironment) throws -> Finding {
        try #require(scanAll(env).first { $0.ruleID == id })
    }

    @Test func deletesCacheAndReportsFreedSpace() throws {
        let box = try Sandbox()
        let file = try box.file("~/.npm/_cacache/a", bytes: 300_000)
        let item = try first("npm.cache", box.env)

        let outcome = Cleaner(env: box.env).clean([item])[0].1
        #expect(outcome.freedNow >= 300_000)
        #expect(!DiskUsage.exists(file.deletingLastPathComponent()))
    }

    @Test func reviewItemsGoToTheTrash() throws {
        let box = try Sandbox()
        try box.file("~/VirtualBox VMs/win/disk.vdi", bytes: 400_000)
        let item = try first("virtualbox.vms", box.env)

        let outcome = Cleaner(env: box.env).clean([item])[0].1
        #expect(outcome.inTrash >= 400_000)
        #expect(!DiskUsage.exists(box.env.resolve("~/VirtualBox VMs")))
        #expect(DiskUsage.exists(box.env.resolve("~/.Trash/VirtualBox VMs/win/disk.vdi")))
    }

    @Test func emptyingTheTrashKeepsTheFolder() throws {
        let box = try Sandbox()
        try box.file("~/.Trash/old.zip", bytes: 300_000)
        let item = try first("trash", box.env)

        _ = Cleaner(env: box.env).clean([item])
        #expect(DiskUsage.exists(box.env.resolve("~/.Trash")))
        #expect(DiskUsage.children(of: box.env.resolve("~/.Trash")).isEmpty)
    }

    @Test func skipsWhenTheAppIsRunningNow() throws {
        let box = try Sandbox()
        let file = try box.file("~/Library/Caches/Google/Chrome/data", bytes: 300_000)
        let item = try first("chrome.cache", box.env)     // scanned while Chrome was closed
        var env = box.env
        env.running = ["Google Chrome"]                    // ...then Chrome was opened

        #expect(Cleaner(env: env).clean([item])[0].1 == .skipped("quit Google Chrome first"))
        #expect(DiskUsage.exists(file))
    }

    @Test func skipsWhenItChangedSinceTheScan() throws {
        let box = try Sandbox()
        try box.file("~/.gradle/caches/a", bytes: 300_000)
        let item = try first("gradle.cache", box.env)
        try box.file("~/.gradle/caches/new-big-download", bytes: 25_000_000)

        let outcome = Cleaner(env: box.env).clean([item])[0].1
        guard case .skipped(let why) = outcome else { Issue.record("expected skip, got \(outcome)"); return }
        #expect(why.hasPrefix("changed since the scan"))
        #expect(DiskUsage.exists(box.env.resolve("~/.gradle/caches/a")))
    }

    @Test func refusesPathsOutsideAllowedFolders() throws {
        let box = try Sandbox()
        let outside = try box.file("/private/etc/important.conf")
        let home = box.env.home.path
        let cleaner = Cleaner(env: box.env)
        let bad = [
            Finding(ruleID: "x", title: "outside", detail: "", risk: .safe, paths: [outside.path], bytes: 100_000, removal: .delete),
            Finding(ruleID: "x", title: "home", detail: "", risk: .safe, paths: [home], bytes: 100_000, removal: .delete),
            Finding(ruleID: "x", title: "desktop", detail: "", risk: .safe, paths: [home + "/Desktop"], bytes: 100_000, removal: .delete),
            Finding(ruleID: "x", title: "sneaky", detail: "", risk: .safe, paths: [home + "/../../private/etc"], bytes: 100_000, removal: .delete),
        ]
        for (f, outcome) in cleaner.clean(bad) {
            guard case .skipped = outcome else { Issue.record("\(f.title) was not refused: \(outcome)"); continue }
        }
        #expect(DiskUsage.exists(outside))
    }

    @Test func neverFollowsLinks() throws {
        let box = try Sandbox()
        let precious = try box.file("~/Documents/thesis.pdf", bytes: 300_000)
        let link = box.env.resolve("~/.npm/_cacache")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: precious.deletingLastPathComponent())
        let f = Finding(ruleID: "npm.cache", title: "npm cache", detail: "", risk: .safe,
                        paths: [link.path], bytes: 300_000, removal: .delete)

        guard case .skipped(let why) = Cleaner(env: box.env).clean([f])[0].1 else { Issue.record("link was not refused"); return }
        #expect(why.contains("link"))
        #expect(DiskUsage.exists(precious))
    }

    @Test func dryRunChangesNothing() throws {
        let box = try Sandbox()
        let file = try box.file("~/.npm/_cacache/a", bytes: 300_000)
        let item = try first("npm.cache", box.env)

        #expect(Cleaner(env: box.env).clean([item], dryRun: true)[0].1 == .wouldRemove("delete (rebuildable)"))
        #expect(DiskUsage.exists(file))
    }

    @Test func adminItemsAreNotTouched() throws {
        let box = try Sandbox()
        let f = Finding(ruleID: "x", title: "root app", detail: "", risk: .review,
                        paths: [box.env.resolve("/Applications/Root.app").path], bytes: 1, removal: .trash, needsAdmin: true)
        #expect(Cleaner(env: box.env).clean([f])[0].1 == .skipped("needs your admin password (not supported yet)"))
    }

    @Test func simulatorsUseXcodesTool() throws {
        let box = try Sandbox()
        let f = Finding(ruleID: "xcode.simulators", title: "iOS 18.0 Simulator", detail: "", risk: .safe,
                        paths: [], bytes: 27_000_000_000, removal: .command(["xcrun", "simctl", "runtime", "delete", "AAA"]))
        var env = box.env
        #expect(Cleaner(env: env).clean([f])[0].1 == .failed("`xcrun simctl runtime delete AAA` did not succeed"))
        env.commands["xcrun simctl runtime delete AAA"] = ""
        #expect(Cleaner(env: env).clean([f])[0].1 == .ranCommand(27_000_000_000))
    }
}
