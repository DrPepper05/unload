import AppKit
import CoreText
import SwiftUI
import UnloadCore

/// Maquette's palette, applied with restraint: one warm neutral family, one accent (gold), and data colors
/// that live only inside the storage map and its legend (rulebook §4).
enum Palette {
    static let bg = Color(hex: 0x0D0C0E)
    static let deep = Color(hex: 0x070608)
    /// The one surface level above the background (rulebook §2.4: one container level).
    static let panel = Color(hex: 0x151316)
    static let raised = Color(hex: 0x1F1C1D)
    static let bone = Color(hex: 0xF5F1E9)
    /// Secondary text: ≈ 9.6:1 on bg.
    static let mute = Color(hex: 0xF5F1E9).opacity(0.68)
    /// Tertiary text and labels: ≈ 5.1:1 on bg, still AA for body text (rulebook §4.3–4.4; was 40%, ≈ 3.2:1).
    static let dim = Color(hex: 0xF5F1E9).opacity(0.52)
    /// Non-text marks only (ticks, tracks): never use for text.
    static let faint = Color(hex: 0xF5F1E9).opacity(0.26)
    static let line = Color(hex: 0xF5F1E9).opacity(0.09)
    static let lineStrong = Color(hex: 0xF5F1E9).opacity(0.18)
    /// Disk space in use: a warm neutral, so gold can mean "you get this back".
    static let used = Color(hex: 0x54483F)
    /// The accent: primary actions, selection, and the one number that matters.
    static let gold = Color(hex: 0xF88847)
    static let goldPressed = Color(hex: 0xE87A3C)
    /// Errors only (a failed removal).
    static let danger = Color(hex: 0xED5855)
}

/// Category colors for the storage map and its legend only. Muted, close in lightness, none of them gold.
enum DataPalette {
    static let steel = Color(hex: 0x7FA3C4)
    static let ochre = Color(hex: 0xC6A26A)
    static let terracotta = Color(hex: 0xC97F63)
    static let sage = Color(hex: 0x93AE8C)
    static let teal = Color(hex: 0x62A69A)
    static let sand = Color(hex: 0xB9AB98)
    static let rose = Color(hex: 0xC48C9C)
    static let stone = Color(hex: 0x8E8984)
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

// MARK: - Motion

/// The app's few motion patterns (rulebook §2.9, §6.5). Everyday motion is short; brand moments are slower.
enum Motion {
    /// Hover and press feedback.
    static let micro = Animation.easeOut(duration: 0.14)
    /// State changes: selection, toggles.
    static let state = Animation.spring(duration: 0.32, bounce: 0.22)
    /// Scene changes: switching sections, sheets arriving.
    static let scene = Animation.smooth(duration: 0.55)
    /// Data transitions (map tiles travelling, rings re-drawing): ~1 s (Heer & Robertson 2007).
    static let data = Animation.smooth(duration: 0.9)

    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Clamped, eased progress of `t` through [a, b]. Slow-in/slow-out by default (rulebook §6.2).
func seg(_ t: Double, _ a: Double, _ b: Double, ease: Bool = true) -> Double {
    let x = min(1, max(0, (t - a) / (b - a)))
    return ease ? x * x * (3 - 2 * x) : x
}

/// Ease-out cubic, for things that arrive (fast start, gentle landing).
func easeOut(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }

func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }

/// A view whose content is a function of one animatable number. Animate `t` with `withAnimation` and the content
/// is re-evaluated every frame; set it directly (snapshots) and you get that exact frame. Drives the intro,
/// the results reveal and the "done" beat, so every moment of them can be rendered as a still.
struct Driven<Content: View>: View, Animatable {
    var t: Double
    @ViewBuilder var content: (Double) -> Content
    nonisolated var animatableData: Double {
        get { t }
        set { t = newValue }
    }
    var body: some View { content(t) }
}

/// Text that rolls between byte counts (rulebook §6.7: numbers roll as a secondary action).
struct RollingBytes: View, Animatable {
    var value: Double
    var font: Font
    var color: Color = Palette.bone
    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        Text(bytes(Int64(max(0, value)))).font(font).foregroundStyle(color).monospacedDigit()
    }
}

/// The big number + small unit, rolling. "32.6" + "GB".
struct RollingHero: View, Animatable {
    var value: Double
    var size: CGFloat
    var color: Color = Palette.bone
    var unitColor: Color = Palette.mute
    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        let parts = splitBytes(Int64(max(0, value)))
        HStack(alignment: .firstTextBaseline, spacing: size * 0.08) {
            Text(parts.number).font(Typo.display(size, .bold)).tracking(-size * 0.03).foregroundStyle(color).monospacedDigit()
            Text(parts.unit).font(Typo.display(size * 0.36, .semibold)).foregroundStyle(unitColor)
        }
    }
}

// MARK: - Intro environment

/// Seconds into the first-launch intro, or nil when it isn't playing. Real screen elements read this to
/// arrive in step with the intro's last beat, so its final frame is the real Overview (rulebook §7, opening 4).
struct IntroTimeKey: EnvironmentKey { static let defaultValue: Double? = nil }
/// Shared namespace for elements that keep their identity across screens (rulebook §6.6).
struct MatchNamespaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }

extension EnvironmentValues {
    var introTime: Double? {
        get { self[IntroTimeKey.self] }
        set { self[IntroTimeKey.self] = newValue }
    }
    var matchSpace: Namespace.ID? {
        get { self[MatchNamespaceKey.self] }
        set { self[MatchNamespaceKey.self] = newValue }
    }
}

/// Makes an element arrive during the intro's hand-over beat: hidden before `at`, then it moves `dx/dy` into place and fades in.
struct IntroArrive: ViewModifier {
    @Environment(\.introTime) private var time
    let at: Double
    var duration: Double = 0.8
    var dx: CGFloat = 0
    var dy: CGFloat = 10
    func body(content: Content) -> some View {
        let p = time.map { easeOut(($0 - at) / duration) } ?? 1
        content.opacity(p).offset(x: dx * (1 - p), y: dy * (1 - p))
    }
}

extension View {
    func introArrive(at: Double, duration: Double = 0.8, dx: CGFloat = 0, dy: CGFloat = 10) -> some View {
        modifier(IntroArrive(at: at, duration: duration, dx: dx, dy: dy))
    }

    /// Keeps this element's identity across screens (matchedGeometryEffect), when a namespace is set.
    @ViewBuilder func matched(_ id: String, _ ns: Namespace.ID?, isSource: Bool = true) -> some View {
        if let ns { matchedGeometryEffect(id: id, in: ns, isSource: isSource) } else { self }
    }
}
