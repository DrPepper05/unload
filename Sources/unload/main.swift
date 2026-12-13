import Foundation
import UnloadCore

// unload: every gigabyte explained, nothing deleted without your yes.

let usage = """
unload \(Unload.version): every gigabyte explained, nothing deleted without your yes.

Usage:
  unload                   Full-screen app: see what can go, pick, review, confirm
  unload doctor            Disk health and what's using space (read-only)
  unload scan              Numbered list of what can go (read-only, saved for `clean`)
  unload clean 1 3 5       Remove those items from the last scan, after confirming
  unload uninstall         Remove Unload from this Mac
  unload rules             The built-in rules

Options:
  --dry-run                Show what would happen; change nothing
  --yes                    Skip the "type yes" question (for `clean` in scripts)
  --json                   Machine-readable output (doctor, scan)
  --min <MB>               Hide items smaller than this (default 50)
  --no-projects            Skip build folders inside code projects
  --version, -h/--help

Free and open source, made by Maquette · https://maquette.ro
Source and issues: https://github.com/DrPepper05/unload

"""

var args = Array(CommandLine.arguments.dropFirst())
@MainActor func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}
@MainActor func value(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

if flag("--version") { print(Unload.version); exit(0) }
if flag("-h") || flag("--help") { print(usage); exit(0) }

let json = flag("--json")
let dryRun = flag("--dry-run")
let assumeYes = flag("--yes")
var options = ScanOptions()
if flag("--no-projects") { options.includeProjects = false }
if let mb = value("--min") {
    guard let n = Int64(mb), n >= 0 else { fail("--min needs a number of MB") }
    options.minBytes = n * 1_000_000
}

let env = LiveEnvironment()
let home = env.home.path
let stateFile = env.home.appendingPathComponent("Library/Application Support/Unload/last-scan.json")

@MainActor func progress(_ text: String) {
    if !json { FileHandle.standardError.write(Data((text + "\n").utf8)) }
}

func encoder() -> JSONEncoder {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys]
    e.dateEncodingStrategy = .iso8601
    return e
}

func emitJSON<T: Encodable>(_ value: T) {
    print(String(decoding: try! encoder().encode(value), as: UTF8.self))
}

/// Saves the scan so `unload clean` can act on exactly these numbers later.
@MainActor func save(_ result: ScanResult) {
    try? FileManager.default.createDirectory(at: stateFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? encoder().encode(result).write(to: stateFile)
}

@MainActor func loadLastScan() -> ScanResult {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let data = try? Data(contentsOf: stateFile),
          let result = try? decoder.decode(ScanResult.self, from: data),
          result.version == Unload.version else {
        fail("No usable scan found. Run `unload scan` first.")
    }
    if env.now.timeIntervalSince(result.createdAt) > 3600 {
        fail("The last scan is more than an hour old. Run `unload scan` again so the numbers are current.")
    }
    return result
}

func freeLine() -> String {
    guard let c = env.volumeCapacity() else { return "" }
    return "\(ByteFormat.string(c.available)) free of \(ByteFormat.string(c.total))"
}

/// Shows exactly what will happen, asks for "yes", then removes item by item.
@MainActor func confirmAndClean(_ chosen: [Finding]) {
    guard !chosen.isEmpty else { print("Nothing selected. Nothing was changed."); return }
    let total = chosen.reduce(Int64(0)) { $0 + $1.bytes }
    print(Style.bold("\nYou chose \(chosen.count) item\(chosen.count == 1 ? "" : "s") (\(ByteFormat.string(total))):\n"))
    let groups: [(String, (Finding) -> Bool)] = [
        ("Delete (rebuildable, comes back when needed):", { if case .delete = $0.removal { return true }; return false }),
        ("Empty:", { $0.removal == .deleteContents }),
        ("Move to the Trash (you can put it back):", { $0.removal == .trash }),
        ("Remove with the vendor's own tool:", { if case .command = $0.removal { return true }; return false }),
    ]
    for (heading, belongs) in groups {
        let items = chosen.filter(belongs)
        if items.isEmpty { continue }
        print("  " + heading)
        for f in items { print("    " + Text.padLeft(ByteFormat.string(f.bytes), 8) + "  " + f.title) }
    }
    print("")
    if dryRun {
        print(Style.dim("Dry run: checking each item, changing nothing.\n"))
    } else if !assumeYes {
        print("Type " + Style.bold("yes") + " to go ahead, anything else to cancel: ", terminator: "")
        guard readLine()?.trimmingCharacters(in: .whitespaces).lowercased() == "yes" else {
            print("Cancelled. Nothing was changed.")
            return
        }
        print("")
    }

    var freed: Int64 = 0, trashed: Int64 = 0
    for (f, outcome) in Cleaner(env: env).clean(chosen, dryRun: dryRun) {
        let title = f.title
        switch outcome {
        case .deleted(let b), .ranCommand(let b): print(Style.fg(Style.green, "  ✓ ") + "\(title): \(ByteFormat.string(b)) freed")
        case .trashed(let b): print(Style.fg(Style.green, "  ✓ ") + "\(title): \(ByteFormat.string(b)) moved to the Trash")
        case .wouldRemove(let how): print("  · \(title): would \(how)")
        case .skipped(let why): print(Style.fg(Style.yellow, "  ↷ ") + "\(title): skipped, \(why)")
        case .failed(let why): print(Style.fg(Style.red, "  ✗ ") + "\(title): failed, \(why)")
        }
        freed += outcome.freedNow
        trashed += outcome.inTrash
    }
    print("")
    if dryRun { print("Dry run finished. Nothing was changed."); return }
    print(Style.bold("Freed \(ByteFormat.string(freed)) now.") + (trashed > 0
        ? " \(ByteFormat.string(trashed)) is in the Trash: empty it to free that space too." : ""))
    if let c = env.volumeCapacity() { print("Free space: \(ByteFormat.string(c.available)).") }
}

// MARK: - Commands

switch args.first {
case nil:
    guard Term.isInteractive else { print(usage); exit(0) }
    let app = InteractiveApp(env: env, options: options, dryRun: dryRun)
    let before = env.volumeCapacity()
    guard let outcome = app.run() else { print("Quit. Nothing was changed."); exit(0) }
    if let scan = outcome.scan { save(scan) }
    print(Render.summary(outcome.outcomes, before: before, dryRun: dryRun), terminator: "")

case "scan":
    progress("Scanning (read-only)…")
    let result = Scanner(env: env).scan(options)
    save(result)
    if json { emitJSON(result) }
    else if Style.enabled { print(Render.scan(result, capacity: env.volumeCapacity(), home: home), terminator: "") }
    else { print(TextReport.scan(result, home: home), terminator: "") }

case "doctor":
    progress("Examining your disk (read-only)…")
    let report = Doctor(env: env).examine(options: options)
    save(report.scan)
    if json { emitJSON(report) }
    else if Style.enabled { print(Render.doctor(report, home: home), terminator: "") }
    else { print(TextReport.doctor(report, home: home), terminator: "") }

case "clean":
    let numbers = args.dropFirst().map { Int($0) }
    guard !numbers.isEmpty, numbers.allSatisfy({ $0 != nil }) else { fail("Usage: unload clean 1 3 5   (numbers from `unload scan`)") }
    let last = loadLastScan()
    var chosen: [Finding] = []
    for n in Set(numbers.compactMap { $0 }).sorted() {
        guard let f = last.findings.first(where: { $0.number == n }) else { fail("There is no item \(n) in the last scan.") }
        chosen.append(f)
    }
    confirmAndClean(chosen)

case "uninstall":
    let me = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let binary = (Bundle.main.executableURL ?? me).resolvingSymlinksInPath()
    let data = env.home.appendingPathComponent("Library/Application Support/Unload")
    if binary.path.contains("/node_modules/") {
        print("Unload was installed with npm. Remove it with:  npm uninstall -g unload-mac")
        exit(0)
    }
    if binary.path.contains("/Cellar/") {
        print("Unload was installed with Homebrew. Remove it with:  brew uninstall unload")
        exit(0)
    }
    print("This removes Unload from your Mac:")
    print("  \(binary.path)")
    print("  \(Text.shortPath(data.path, home: home))   (the saved last scan)")
    if !assumeYes {
        print("Type yes to continue: ", terminator: "")
        guard readLine()?.trimmingCharacters(in: .whitespaces).lowercased() == "yes" else { print("Nothing was changed."); exit(0) }
    }
    try? FileManager.default.removeItem(at: data)
    do { try FileManager.default.removeItem(at: binary) } catch { fail("Could not remove \(binary.path): \(error.localizedDescription)") }
    print(Style.fg(Style.green, "✓") + " Unload is uninstalled. Thanks for trying it.")
    for rc in [".zshrc", ".bash_profile"] {
        let url = env.home.appendingPathComponent(rc)
        if let text = try? String(contentsOf: url, encoding: .utf8), text.contains("# Added by Unload") {
            print("  The PATH line in ~/\(rc) marked \"# Added by Unload\" is harmless; delete it if you like.")
        }
    }

case "rules":
    for r in Catalog.rules { print("\(r.risk.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0)) \(r.id): \(r.title)") }
    for a in Catalog.artifacts {
        let marker = (a.markersBeside + a.markersInside).joined(separator: " or ")
        print("safe    project.\(a.folderName): \(a.folderName) (with \(marker))")
    }

default:
    FileHandle.standardError.write(Data("Unknown command: \(args.first ?? "")\n\n".utf8))
    print(usage)
    exit(2)
}
