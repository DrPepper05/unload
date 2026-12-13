import AppKit
import SwiftUI
import UnloadCore

// MARK: - Brand

/// The Unload mark: a disk ring with a gap, the freed part lifting out as a dot.
/// `draw` (0…1) draws the ring; `lift` (0…1) moves the dot from the gap out to its place. Both 1 = the finished mark.
struct LogoMark: View {
    var size: CGFloat = 28
    var draw: Double = 1
    var lift: Double = 1

    var body: some View {
        // The gap sits at the top right; the dot leaves it along a short arc.
        let gapAngle = Angle.degrees(-45)
        let rest = CGSize(width: size * 0.31, height: -size * 0.31)
        let start = CGSize(width: cos(gapAngle.radians) * size * 0.42, height: sin(gapAngle.radians) * size * 0.42)
        let l = lift
        ZStack {
            Circle().trim(from: 0, to: 0.74 * draw)
                .stroke(Palette.gold, style: StrokeStyle(lineWidth: size * 0.15, lineCap: .round))
                .rotationEffect(.degrees(-45 + 0.26 * 360 / 2 + 2))
                .padding(size * 0.075)
            Circle().fill(Palette.gold).frame(width: size * 0.2, height: size * 0.2)
                .offset(x: lerp(start.width * 0.8, rest.width, l), y: lerp(start.height * 0.8, rest.height, l) - CGFloat(sin(l * .pi)) * size * 0.08)
                .scaleEffect(0.4 + 0.6 * min(1, l * 1.6))
                .opacity(min(1, l * 3))
        }
        .frame(width: size, height: size)
    }
}

struct Eyebrow: View {
    let text: String
    var color: Color = Palette.dim
    var body: some View {
        Text(text.uppercased()).font(Typo.mono(11, .medium)).tracking(1.4).foregroundStyle(color)
    }
}

// MARK: - Buttons

/// The one primary action per screen: a gold pill. No glow; depth comes from contrast (rulebook §2.1, §2.11).
struct PrimaryButtonStyle: ButtonStyle {
    var large = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, large: large) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let large: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(Typo.body(large ? 15.5 : 13.5, .bold))
                .foregroundStyle(Palette.deep.opacity(enabled ? 1 : 0.55))
                .padding(.horizontal, large ? 24 : 16).padding(.vertical, large ? 13 : 8)
                .background(Capsule().fill(enabled ? (configuration.isPressed ? Palette.goldPressed : Palette.gold) : Palette.gold.opacity(0.28)))
                .overlay(Capsule().fill(Color.white.opacity(hover && enabled && !configuration.isPressed ? 0.07 : 0)))
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(configuration.isPressed ? Motion.micro : Motion.state, value: configuration.isPressed)
                .animation(Motion.micro, value: hover)
                .contentShape(Capsule())
                .onHover { hover = $0 }
        }
    }
}

/// Secondary: an outline pill, never competing with the primary.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(Typo.body(13, .semibold))
                .foregroundStyle(Palette.bone)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(Palette.bone.opacity(configuration.isPressed ? 0.12 : (hover ? 0.06 : 0))))
                .overlay(Capsule().stroke(Palette.lineStrong, lineWidth: 1))
                .animation(Motion.micro, value: hover)
                .contentShape(Capsule())
                .onHover { hover = $0 }
        }
    }
}

/// Tertiary: text only, brightens on hover.
struct QuietButtonStyle: ButtonStyle {
    var size: CGFloat = 13
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, size: size) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let size: CGFloat
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(Typo.body(size, .semibold))
                .foregroundStyle(hover || configuration.isPressed ? Palette.bone : Palette.mute)
                .padding(.vertical, 6)
                .animation(Motion.micro, value: hover)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

/// Press and hold to confirm: a deliberate gesture for removing files.
/// Anticipation: the pill presses in as you hold. The fill runs slow-to-fast. Follow-through: on completion it
/// springs back past its size and settles, then acts (rulebook §6.3, Chang & Ungar 1993).
struct HoldButton: View {
    let title: String
    var duration: Double = 1.1
    let action: () -> Void
    @State private var progress: CGFloat = 0
    @State private var pressed = false
    @State private var fired = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.gold.opacity(0.10))
                Capsule().stroke(Palette.gold.opacity(0.5), lineWidth: 1)
                label(Palette.gold)
                Capsule().fill(Palette.gold).frame(width: max(geo.size.height, geo.size.width * progress))
                    .opacity(progress > 0.001 ? 1 : 0)
                label(Palette.deep)
                    .mask(alignment: .leading) { Rectangle().frame(width: geo.size.width * progress) }
            }
        }
        .frame(height: 50)
        .scaleEffect(pressed ? 0.975 : 1)
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: duration, maximumDistance: 60) {
            fired = true
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            withAnimation(.spring(duration: 0.45, bounce: 0.5)) { pressed = false; progress = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { action() }
        } onPressingChanged: { pressing in
            guard !fired else { return }
            if pressing {
                withAnimation(Motion.micro) { pressed = true }
                withAnimation(.timingCurve(0.55, 0, 0.85, 0.65, duration: duration)) { progress = 1 }
            } else {
                withAnimation(.spring(duration: 0.35, bounce: 0.15)) { pressed = false; progress = 0 }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private func label(_ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: fired ? "checkmark" : "hand.tap.fill")
            Text(fired ? "Unloading…" : title)
        }
        .font(Typo.body(15.5, .bold))
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Disk ring

/// The disk ring: space in use as a warm neutral arc, what you could get back in gold at its end,
/// free space as the open track. One number in the middle.
struct DiskRing: View {
    let capacity: Capacity?
    /// Part of the used space that a scan found (gold).
    var reclaimable: Int64 = 0
    /// Part of the used space currently chosen (gold, dashed: "about to be freed").
    var freedPreview: Int64 = 0
    var size: CGFloat = 300
    var caption: String? = nil
    /// 0…1: how much of the ring has drawn itself (intro).
    var drawn: Double = 1
    /// Celebration: a freed segment that lifts out of the ring and fades (0 = in place, 1 = gone).
    var lift: Double = 1
    var liftBytes: Int64 = 0
    var dimmed = false

    private func frac(_ b: Int64) -> Double {
        guard let c = capacity, c.total > 0 else { return 0 }
        return min(1, max(0, Double(b) / Double(c.total)))
    }

    var body: some View {
        let line = size * 0.062
        let used = capacity.map { frac($0.total - $0.available) } ?? 0
        let gold = min(used, frac(max(reclaimable, freedPreview)))
        let dashed = freedPreview > 0
        let d = drawn
        ZStack {
            Circle().stroke(Palette.bone.opacity(0.07), lineWidth: line)
                .opacity(min(1, d * 3))
            // Used, not reclaimable.
            Circle().trim(from: 0, to: max(0, used - gold - (gold > 0 ? 0.004 : 0)) * d)
                .stroke(Palette.used, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            // Reclaimable / chosen.
            if gold > 0 {
                Circle().trim(from: (used - gold) * d, to: used * d)
                    .stroke(Palette.gold.opacity(dashed ? 0.9 : 1),
                            style: StrokeStyle(lineWidth: line, lineCap: .butt, dash: dashed ? [line * 0.18, line * 0.14] : []))
                    .rotationEffect(.degrees(-90))
            }
            // Celebration: the freed part lifts out of the ring, like the dot in the mark.
            if liftBytes > 0 && lift < 1 {
                let l = frac(liftBytes)
                Circle().trim(from: used, to: min(1, used + l))
                    .stroke(Palette.gold, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                    .scaleEffect(1 + 0.16 * easeOut(lift))
                    .opacity(1 - seg(lift, 0.35, 1))
            }
            center
        }
        .frame(width: size, height: size)
        .opacity(dimmed ? 0.55 : 1)
        .animation(Motion.data, value: freedPreview)
        .animation(Motion.data, value: reclaimable)
    }

    private var center: some View {
        VStack(spacing: 4) {
            if let c = capacity {
                let free = Double(c.available + freedPreview)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    RollingNumberOnly(value: free * drawn, size: size * 0.19)
                    Text(splitBytes(Int64(free)).unit).font(Typo.display(size * 0.07, .semibold)).foregroundStyle(Palette.mute)
                }
                Text(caption ?? (freedPreview > 0 ? "free after unloading" : "free of \(bytes(c.total))"))
                    .font(Typo.mono(12)).foregroundStyle(freedPreview > 0 ? Palette.gold : Palette.dim)
                    .opacity(seg(drawn, 0.5, 1))
            } else {
                Text("—").font(Typo.display(size * 0.2))
            }
        }
        .opacity(seg(drawn, 0, 0.35))
    }
}

/// Only the number part of a byte count, rolling ("31.2").
struct RollingNumberOnly: View, Animatable {
    var value: Double
    var size: CGFloat
    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        Text(splitBytes(Int64(max(0, value))).number)
            .font(Typo.display(size, .bold)).tracking(-size * 0.03).foregroundStyle(Palette.bone).monospacedDigit()
    }
}

/// A small spinning arc (custom, so it renders everywhere and matches the palette).
struct Spinner: View {
    var size: CGFloat = 14
    var color: Color = Palette.gold
    @State private var angle = 0.0
    var body: some View {
        Circle().trim(from: 0, to: 0.7)
            .stroke(color, style: StrokeStyle(lineWidth: size * 0.14, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(angle))
            .onAppear { withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { angle = 360 } }
    }
}

// MARK: - Progress

/// Scan progress with backward-moving, decelerating ribs: perceived ~11% faster than a plain bar (Harrison et al. 2010).
/// Ribs start at about 4× their final speed and slow down over the scan; they always run against the fill.
struct RibbedBar: View {
    let progress: Double
    let start: Date
    var height: CGFloat = 8
    @Environment(\.snapshotMode) private var snapshot

    var body: some View {
        TimelineView(.animation(paused: snapshot || Motion.reduced)) { ctx in
            let t = snapshot ? 6 : ctx.date.timeIntervalSince(start)
            // v(t) = vMin + (v0 − vMin)·e^(−t/τ), integrated: backwards, decelerating.
            let v0 = 64.0, vMin = 16.0, tau = 14.0
            let travelled = vMin * t + (v0 - vMin) * tau * (1 - exp(-t / tau))
            GeometryReader { geo in
                let w = max(height, geo.size.width * progress)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.bone.opacity(0.07))
                    ZStack {
                        Palette.gold
                        Ribs(phase: Motion.reduced ? 0 : -travelled).fill(Palette.deep.opacity(0.20))
                    }
                    .frame(width: w)
                    .clipShape(Capsule())
                    .animation(.smooth(duration: 0.6), value: progress)
                }
            }
        }
        .frame(height: height)
    }
}

/// Diagonal ribs, shifted by `phase` points (negative = moving left).
struct Ribs: Shape {
    var phase: Double
    var spacing: CGFloat = 12
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let shift = CGFloat(phase.truncatingRemainder(dividingBy: Double(spacing)))
        var x = -rect.height - spacing + shift
        while x < rect.width + spacing {
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            p.addLine(to: CGPoint(x: x + rect.height + spacing * 0.45, y: rect.minY))
            p.addLine(to: CGPoint(x: x + spacing * 0.45, y: rect.maxY))
            p.closeSubpath()
            x += spacing
        }
        return p
    }
}

// MARK: - Containers

/// The one container level. Radius 16 (panels), distinct from tiles (8) and pills (rulebook §2.8).
struct Panel<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Palette.line, lineWidth: 1))
    }
}

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Palette.line).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// A horizontal bar split into parts by kind (a data view: category colors allowed).
struct KindBar: View {
    let parts: [(Kind, Int64)]
    var height: CGFloat = 12
    var body: some View {
        GeometryReader { geo in
            let total = max(1, parts.reduce(0) { $0 + $1.1 })
            let gap: CGFloat = 2
            let usable = geo.size.width - gap * CGFloat(max(0, parts.count - 1))
            HStack(spacing: gap) {
                ForEach(parts, id: \.0) { kind, b in
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(kind.color)
                        .frame(width: max(3, usable * CGFloat(b) / CGFloat(total)))
                }
            }
        }
        .frame(height: height)
    }
}

/// Legend swatch, only next to a data view.
struct KindSwatch: View {
    let kind: Kind
    var body: some View { RoundedRectangle(cornerRadius: 2).fill(kind.color).frame(width: 8, height: 8) }
}

// MARK: - Storage map

/// Squarified treemap: rectangles whose areas match the values, as close to square as possible.
enum Treemap {
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var out = [CGRect](repeating: .zero, count: values.count)
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return out }
        let scale = rect.width * rect.height / total
        let areas = values.map { $0 * scale }
        var r = rect
        var i = 0
        while i < areas.count {
            let side = min(r.width, r.height)
            var row = [areas[i]]
            var j = i + 1
            while j < areas.count, worst(row + [areas[j]], side) <= worst(row, side) {
                row.append(areas[j]); j += 1
            }
            let sum = row.reduce(0, +)
            if r.width >= r.height {
                let w = sum / r.height
                var y = r.minY
                for (k, a) in row.enumerated() { let h = a / w; out[i + k] = CGRect(x: r.minX, y: y, width: w, height: h); y += h }
                r = CGRect(x: r.minX + w, y: r.minY, width: max(0, r.width - w), height: r.height)
            } else {
                let h = sum / r.width
                var x = r.minX
                for (k, a) in row.enumerated() { let w = a / h; out[i + k] = CGRect(x: x, y: r.minY, width: w, height: h); x += w }
                r = CGRect(x: r.minX, y: r.minY + h, width: r.width, height: max(0, r.height - h))
            }
            i = j
        }
        return out
    }

    private static func worst(_ row: [Double], _ side: Double) -> Double {
        let s = row.reduce(0, +)
        guard let mx = row.max(), let mn = row.min(), s > 0, mn > 0 else { return .infinity }
        return max(side * side * mx / (s * s), s * s / (side * side * mn))
    }
}

/// Every finding as a tile sized by its gigabytes. Click to choose; chosen tiles light up.
struct StorageMap: View {
    @Bindable var model: AppModel
    @Environment(\.matchSpace) private var ns

    var body: some View {
        GeometryReader { geo in
            let items = model.findings.sorted { $0.bytes > $1.bytes }
            let total = Double(items.reduce(0) { $0 + $1.bytes })
            let values = items.map { max(Double($0.bytes), total * 0.006) }
            let rects = Treemap.layout(values, in: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.number) { i, f in
                    Tile(finding: f, model: model)
                        .frame(width: rects[i].width, height: rects[i].height)
                        .matched("tile-\(f.number)", ns)
                        .position(x: rects[i].midX, y: rects[i].midY)
                }
            }
        }
    }
}

/// The look of an unchosen / chosen tile, shared by the map and the overview strip so a tile is the same object in both.
struct TileFace: View {
    let kind: Kind
    let selected: Bool
    var hover = false
    var focused = false
    var blocked = false
    var radius: CGFloat = 8

    var body: some View {
        let color = kind.color
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(color.opacity(selected ? 1 : (hover ? 0.25 : 0.16)))
            if blocked { Stripes().stroke(color.opacity(0.2), lineWidth: 1).clipShape(shape) }
            shape.stroke(focused ? Palette.bone.opacity(0.9) : color.opacity(selected ? 0 : (hover ? 0.75 : 0.42)), lineWidth: focused ? 1.5 : 1)
        }
    }
}

struct Tile: View {
    let finding: Finding
    @Bindable var model: AppModel
    @State private var hover = false

    var body: some View {
        let selected = model.selected.contains(finding.number)
        let blocked = model.blockers[finding.number] != nil
        let focused = model.focused == finding.number
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                TileFace(kind: finding.kind, selected: selected, hover: hover, focused: focused, blocked: blocked)
                if w > 54 && h > 36 {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if selected { Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .bold)) }
                            else if blocked { Image(systemName: "lock.fill").font(.system(size: 10)) }
                            Text(bytes(finding.bytes)).font(Typo.mono(w > 140 ? 13 : 11, .medium))
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        if h > 62 && w > 96 {
                            Text(finding.title).font(Typo.body(w > 180 ? 13 : 11.5, .semibold)).lineLimit(h > 100 ? 3 : 2)
                        }
                        Spacer(minLength: 0)
                        if h > 150 && w > 160 {
                            Text(finding.kind.name.uppercased()).font(Typo.mono(10, .medium)).tracking(1.2).opacity(0.7)
                        }
                    }
                    .foregroundStyle(selected ? Palette.deep : Palette.bone)
                    .padding(10)
                } else if selected && w > 18 && h > 18 {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Palette.deep).padding(5)
                }
            }
        }
        .padding(2)
        // Selecting lights the tile up with a spring: a small press-in, then it settles (anticipation + follow-through).
        .phaseAnimator(Motion.reduced ? [1.0] : [1.0, 0.955], trigger: selected) { view, scale in
            view.scaleEffect(scale)
        } animation: { scale in
            scale < 1 ? .easeOut(duration: 0.08) : .spring(duration: 0.42, bounce: 0.45)
        }
        .contentShape(Rectangle())
        .onHover { h in hover = h; if h { model.focused = finding.number } }
        .onTapGesture { model.toggle(finding.number) }
        .help(finding.title)
        .animation(Motion.micro, value: hover)
    }
}

/// The overview's one-line storage map: the same tiles, in a strip. They travel into the full map on Cleanup.
struct TileStrip: View {
    @Bindable var model: AppModel
    /// 0…1: tiles arrive one by one, biggest first (the reveal's last stage).
    var reveal: Double = 1
    @Environment(\.matchSpace) private var ns

    var body: some View {
        GeometryReader { geo in
            let items = model.findings.sorted { $0.bytes > $1.bytes }
            let total = Double(max(1, items.reduce(0) { $0 + $1.bytes }))
            let gap: CGFloat = 3
            let usable = geo.size.width - gap * CGFloat(max(0, items.count - 1))
            let minW: CGFloat = 4
            let flex = usable - minW * CGFloat(items.count)
            let widths = items.map { minW + max(0, flex) * CGFloat(Double($0.bytes) / total) }
            let xs = widths.indices.map { i in widths[..<i].reduce(0, +) + gap * CGFloat(i) }
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.number) { i, f in
                    let a = Double(i) / Double(max(1, items.count)) * 0.6
                    let p = easeOut((reveal - a) / 0.4)
                    TileFace(kind: f.kind, selected: model.selected.contains(f.number), radius: 5)
                        .frame(width: widths[i], height: geo.size.height)
                        .matched("tile-\(f.number)", ns)
                        .position(x: xs[i] + widths[i] / 2, y: geo.size.height / 2)
                        .scaleEffect(x: 1, y: 0.4 + 0.6 * p, anchor: .bottom)
                        .opacity(p)
                }
            }
        }
    }
}

struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = -rect.height
        while x < rect.width {
            p.move(to: CGPoint(x: x, y: rect.maxY)); p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY)); x += 8
        }
        return p
    }
}

/// A round checkbox: gold when chosen (selection is an accent use).
struct Check: View {
    let on: Bool
    var blocked = false
    var body: some View {
        ZStack {
            Circle().stroke(blocked ? Palette.faint : (on ? Palette.gold : Palette.lineStrong), lineWidth: 1.5)
            Circle().fill(Palette.gold).scaleEffect(on ? 1 : 0.2).opacity(on ? 1 : 0)
            Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Palette.deep)
                .scaleEffect(on ? 1 : 0.5).opacity(on ? 1 : 0)
            if blocked { Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(Palette.dim) }
        }
        .frame(width: 18, height: 18)
        .animation(Motion.state, value: on)
    }
}
