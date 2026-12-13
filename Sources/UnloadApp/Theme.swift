import AppKit
import CoreText
import SwiftUI
import UnloadCore

/// Maquette's palette: warm near-black, bone text, gold accent.
enum Palette {
    static let bg = Color(hex: 0x0D0C0E)
    static let deep = Color(hex: 0x070608)
    static let panel = Color(hex: 0x141215)
    static let surface = Color(hex: 0x1E1B1A)
    static let raised = Color(hex: 0x29241F)
    static let bone = Color(hex: 0xF5F1E9)
    static let mute = Color(hex: 0xF5F1E9).opacity(0.66)
    static let dim = Color(hex: 0xF5F1E9).opacity(0.40)
    static let line = Color(hex: 0xF5F1E9).opacity(0.10)
    static let lineStrong = Color(hex: 0xF5F1E9).opacity(0.20)
    static let gold = Color(hex: 0xF88847)
    static let amber = Color(hex: 0xEB8642)
    static let bronze = Color(hex: 0xD47860)
    static let copper = Color(hex: 0xD3654E)
    static let coral = Color(hex: 0xED5855)
    static let emerald = Color(hex: 0x34D399)
    static let sand = Color(hex: 0xC9B08F)
    static let lilac = Color(hex: 0xC4A5F2)
    static let teal = Color(hex: 0x5FBFA6)
    static let sky = Color(hex: 0x7FB6E8)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// Maquette's type: Bricolage Grotesque for display, Plus Jakarta Sans for text, DM Mono for numbers and labels.
enum Typo {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        Fonts.available ? .custom("Bricolage Grotesque", size: size).weight(weight) : .system(size: size, weight: weight, design: .rounded)
    }
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Fonts.available ? .custom("Plus Jakarta Sans", size: size).weight(weight) : .system(size: size, weight: weight)
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Fonts.available ? .custom([Font.Weight.medium, .semibold, .bold, .heavy, .black].contains(weight) ? "DMMono-Medium" : "DMMono-Regular", size: size) : .system(size: size, weight: weight, design: .monospaced)
    }
}

enum Fonts {
    nonisolated(unsafe) static var available = false

    /// Registers the bundled fonts: from Unload.app/Contents/Resources/Fonts, or from App/Fonts when run from the source tree.
    static func register() {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("App/Fonts"),
        ].compactMap { $0 }
        for dir in candidates {
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            let fonts = files.filter { $0.pathExtension == "ttf" }
            if fonts.isEmpty { continue }
            for url in fonts { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
            available = NSFont(name: "DMMono-Regular", size: 12) != nil
            return
        }
    }
}

/// "87.5 GB" → ("87.5", "GB"), for big numbers with a small unit.
func splitBytes(_ bytes: Int64) -> (number: String, unit: String) {
    let parts = ByteFormat.string(bytes).split(separator: " ")
    return (String(parts.first ?? ""), parts.count > 1 ? String(parts[1]) : "")
}

func bytes(_ b: Int64) -> String { ByteFormat.string(b) }

/// True while rendering screenshots: scroll views become plain stacks so they render.
struct SnapshotModeKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var snapshotMode: Bool {
        get { self[SnapshotModeKey.self] }
        set { self[SnapshotModeKey.self] = newValue }
    }
}

/// A vertical scroll view, or a plain stack when rendering screenshots.
struct Scrollable<Content: View>: View {
    @Environment(\.snapshotMode) private var snapshot
    @ViewBuilder var content: Content
    var body: some View {
        if snapshot {
            VStack(spacing: 0) { content }.frame(minHeight: 0, maxHeight: .infinity, alignment: .top).clipped()
        } else {
            ScrollView { content }.scrollIndicators(.never)
        }
    }
}
