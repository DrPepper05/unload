import AppKit
import SwiftUI
import UnloadCore

/// `UnloadApp --snapshot <dir>` renders every screen with sample data to PNGs (for design review and the website).
/// `UnloadApp --icon <file.png>` renders the 1024 px app icon.
@MainActor
enum Snapshots {
    static let size = CGSize(width: 1240, height: 800)

    static func sample() -> [Finding] {
        let gb: Int64 = 1_000_000_000, mb: Int64 = 1_000_000
        let h = "/Users/you"
        var list: [Finding] = [
            Finding(ruleID: "xcode.simulators", title: "iOS 17.5 simulator", detail: "A simulator runtime for testing iOS apps. Xcode downloads it again if you need it.", risk: .safe, paths: [], bytes: 7_400 * mb, removal: .command(["xcrun"])),
            Finding(ruleID: "xcode.deriveddata", title: "Xcode build data", detail: "Intermediate build files from every project you built. Xcode recreates them on the next build.", risk: .safe, paths: ["\(h)/Library/Developer/Xcode/DerivedData"], bytes: 3_100 * mb, removal: .delete),
            Finding(ruleID: "project.node_modules", title: "node_modules in Projects/maquette-site", detail: "Installed JavaScript packages. `npm install` brings them back. Project last changed 94 days ago.", risk: .safe, paths: ["\(h)/Projects/maquette-site/node_modules"], bytes: 1_240 * mb, removal: .delete),
            Finding(ruleID: "discord.cache", title: "Discord cache", detail: "Images and files Discord saved to load faster. Discord downloads them again when needed.", risk: .safe, paths: ["\(h)/Library/Application Support/discord/Cache"], bytes: 738 * mb, removal: .delete, blockedBy: ["Discord"], quitFirst: ["Discord"]),
            Finding(ruleID: "project.target", title: "target in code/ray-tracer", detail: "Rust build output. `cargo build` recreates it. Project last changed 210 days ago.", risk: .safe, paths: ["\(h)/code/ray-tracer/target"], bytes: 1_900 * mb, removal: .delete),
            Finding(ruleID: "maven.repo", title: "Maven repository", detail: "Downloaded Java libraries. Maven downloads them again when needed.", risk: .safe, paths: ["\(h)/.m2/repository"], bytes: 382 * mb, removal: .delete),
            Finding(ruleID: "npm.cache", title: "npm cache", detail: "Downloaded JavaScript packages. npm downloads them again when needed.", risk: .safe, paths: ["\(h)/.npm/_cacache"], bytes: 308 * mb, removal: .delete),
            Finding(ruleID: "homebrew.cache", title: "Homebrew downloads", detail: "Installers Homebrew already used. Safe to remove; it downloads them again if needed.", risk: .safe, paths: ["\(h)/Library/Caches/Homebrew"], bytes: 640 * mb, removal: .delete),
            Finding(ruleID: "chrome.cache", title: "Chrome cache", detail: "Web pages Chrome saved to load faster.", risk: .safe, paths: ["\(h)/Library/Caches/Google/Chrome"], bytes: 156 * mb, removal: .delete, blockedBy: ["Google Chrome"], quitFirst: ["Google Chrome"]),
            Finding(ruleID: "virtualbox.vms", title: "VirtualBox virtual machines", detail: "Full computers saved as files. Only remove them if you don't need what's inside.", risk: .review, paths: ["\(h)/VirtualBox VMs"], bytes: 10_900 * mb, removal: .trash),
            Finding(ruleID: "orphan.vscode", title: "Leftovers from VS Code (not installed)", detail: "Settings and caches left behind by an app that is no longer on this Mac.", risk: .review, paths: ["\(h)/Library/Application Support/Code"], bytes: 1_400 * mb, removal: .trash),
            Finding(ruleID: "apps.unused", title: "Upwork (last opened 440 days ago)", detail: "You haven't opened this app in over a year. It goes to the Trash, so you can put it back.", risk: .review, paths: ["/Applications/Upwork.app"], bytes: 474 * mb, removal: .trash),
            Finding(ruleID: "orphan.cursor", title: "Leftovers from Cursor (not installed)", detail: "Settings and caches left behind by an app that is no longer on this Mac.", risk: .review, paths: ["\(h)/Library/Application Support/Cursor"], bytes: 552 * mb, removal: .trash),
            Finding(ruleID: "apps.unused", title: "Eclipse Installer (last opened 284 days ago)", detail: "You haven't opened this app in months.", risk: .review, paths: ["/Applications/Eclipse Installer.app"], bytes: 174 * mb, removal: .trash),
            Finding(ruleID: "android.emulators", title: "Android emulators", detail: "Virtual Android phones. Android Studio can create them again.", risk: .review, paths: ["\(h)/.android/avd"], bytes: 2 * gb + 300 * mb, removal: .trash),
            Finding(ruleID: "apps.unused", title: "Dashlane (last opened 358 days ago)", detail: "Installed by an administrator.", risk: .review, paths: ["/Applications/Dashlane.app"], bytes: 139 * mb, removal: .trash, needsAdmin: true),
            Finding(ruleID: "trash", title: "Trash", detail: "Files you already threw away.", risk: .review, paths: ["\(h)/.Trash"], bytes: 820 * mb, removal: .deleteContents),
        ]
        list.sort { a, b in
            if a.risk != b.risk { return a.risk == .safe }
            return a.bytes > b.bytes
        }
        for i in list.indices { list[i].number = i + 1 }
        return list
    }

    static func model(_ phase: AppModel.Phase) -> AppModel {
        let m = AppModel()
        m.capacity = (245_100_000_000, 31_200_000_000)
        m.phase = phase
        m.findings = sample()
        m.scannedAt = Date()
        m.hidden = [
            .init(title: "iOS simulators", bytes: 7_400_000_000, explanation: "Xcode keeps a full copy of iOS for every version you tested on. macOS counts them as System Data."),
            .init(title: "Time Machine local snapshots", bytes: nil, explanation: "Hourly backups kept on your disk until space is needed. macOS removes them on its own."),
            .init(title: "Swap", bytes: 2_100_000_000, explanation: "Memory written to disk when apps need more RAM than you have. Restarting clears it."),
        ]
        m.folders = [("~/Library", 61), ("~/Projects", 24), ("~/VirtualBox VMs", 11), ("~/Downloads", 8), ("~/Desktop", 5), ("~/.android", 3)]
            .map { .init(path: $0.0.replacingOccurrences(of: "~", with: FileManager.default.homeDirectoryForCurrentUser.path), bytes: Int64($0.1) * 1_000_000_000) }
        for f in m.findings where !f.blockedBy.isEmpty || f.needsAdmin {
            m.blockers[f.number] = f.needsAdmin ? "needs your admin password" : "quit \(f.blockedBy[0]) first"
        }
        m.focused = m.findings.first(where: { $0.ruleID == "xcode.deriveddata" })?.number
        return m
    }

    static func render(to dir: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        func fresh() -> AppModel {
            let m = model(.idle); m.findings = []; m.scannedAt = nil; m.capacity = (245_100_000_000, 87_500_000_000)
            return m
        }
        save(RootView(model: fresh()), "1-welcome", dir)

        // The intro as stills: one frame per moment that matters (seconds into the 9 s timeline).
        for (i, s) in [1.0, 2.6, 4.5, 6.2, 7.45, 8.3].enumerated() {
            let m = fresh(); m.introPlaying = true; m.introProgress = s / AppModel.introDuration
            save(RootView(model: m), "0-intro-\(i + 1)-\(String(format: "%.1f", s))s", dir)
        }
        let still = fresh(); still.introPlaying = true; still.introStill = true; still.introProgress = 0.5
        save(RootView(model: still), "0-intro-reduce-motion", dir)

        let scanning = model(.scanning); scanning.findings = []
        scanning.steps = ["Xcode build data", "npm cache", "Maven repository", "Homebrew downloads", "Leftovers from apps you removed", "Build folders in ~/Projects"]
        scanning.checks = 41
        scanning.scanFraction = 0.46
        save(RootView(model: scanning), "2-scanning", dir)

        // The results reveal, mid-way: total landed, categories arriving; then tiles arriving.
        for (name, t) in [("3a-results-reveal-1.0s", 1.0 / 2.4), ("3b-results-reveal-1.8s", 1.8 / 2.4)] {
            let m = model(.ready); m.revealProgress = t
            save(RootView(model: m), name, dir)
        }
        save(RootView(model: model(.ready)), "3-results", dir)

        let cleanup = model(.ready); cleanup.section = .cleanup
        cleanup.selected = Set(cleanup.findings.filter { $0.risk == .safe && cleanup.blockers[$0.number] == nil }.map(\.number))
        save(RootView(model: cleanup), "4-cleanup", dir)

        let blocked = model(.ready); blocked.section = .cleanup
        blocked.focused = blocked.findings.first { $0.ruleID == "discord.cache" }?.number
        blocked.selected = [blocked.findings.first { $0.ruleID == "virtualbox.vms" }!.number]
        save(RootView(model: blocked), "5-cleanup-blocked", dir)

        save(ReviewView(model: cleanup).frame(maxHeight: .infinity, alignment: .top).background(Palette.panel), "6-review", dir, size: CGSize(width: 540, height: 660))

        let cleaning = model(.cleaning)
        cleaning.selected = cleanup.selected
        cleaning.order = cleaning.selectedFindings.sorted { $0.bytes > $1.bytes }.map(\.number)
        cleaning.capacityBefore = cleaning.capacity
        for (i, n) in cleaning.order.prefix(3).enumerated() {
            let b = cleaning.finding(n)!.bytes
            cleaning.outcomes[n] = i == 2 ? .skipped("changed since the scan") : .deleted(b)
            if i < 2 { cleaning.departed.insert(n) }
        }
        cleaning.current = cleaning.order[3]
        save(RootView(model: cleaning), "7-cleaning", dir)

        func doneModel(_ c: Double) -> AppModel {
            let done = model(.done)
            done.order = cleaning.order + [done.findings.first { $0.ruleID == "orphan.vscode" }!.number]
            for n in done.order { let f = done.finding(n)!; done.outcomes[n] = f.removal == .trash ? .trashed(f.bytes) : .deleted(f.bytes) }
            done.outcomes[cleaning.order[2]] = .skipped("changed since the scan")
            done.departed = Set(done.order.filter { if case .skipped = done.outcomes[$0]! { false } else { true } })
            done.capacityBefore = done.capacity
            done.capacity = (245_100_000_000, 31_200_000_000 + done.freedNow)
            done.celebrate = c
            return done
        }
        save(RootView(model: doneModel(0.3)), "8a-done-celebrating", dir)
        save(RootView(model: doneModel(1)), "8-done", dir)

        let insights = model(.ready); insights.section = .insights
        save(RootView(model: insights), "9-space-explained", dir)
        print("Rendered to \(dir.path)")
    }

    static func save<V: View>(_ view: V, _ name: String, _ dir: URL, size: CGSize = size) {
        let content = view
            .frame(width: size.width, height: size.height)
            .environment(\.snapshotMode, true)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("Could not render \(name)"); return
        }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }

    static func icon(to file: URL) {
        _ = NSApplication.shared
        let renderer = ImageRenderer(content: AppIcon().frame(width: 1024, height: 1024))
        renderer.scale = 1
        guard let tiff = renderer.nsImage?.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: file)
    }
}

/// The app icon: a warm squircle with the disk ring, its freed part lifting out as a gold dot (the mark).
struct AppIcon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x26211E), Color(hex: 0x0D0C0E)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 4))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.45), radius: 28, y: 16)
            LogoMark(size: 540)
        }
        .frame(width: 1024, height: 1024)
    }
}
