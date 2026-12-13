import SwiftUI
import UnloadCore

// MARK: - Brand

/// The Unload mark: a disk ring with a gap, the freed part lifting out.
struct LogoMark: View {
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            Circle().trim(from: 0.0, to: 0.72)
                .stroke(LinearGradient(colors: [Palette.bronze, Palette.gold], startPoint: .bottomLeading, endPoint: .topTrailing),
                        style: StrokeStyle(lineWidth: size * 0.16, lineCap: .round))
                .rotationEffect(.degrees(-90 + 0.28 * 360 / 2 + 15))
            Circle().fill(Palette.gold).frame(width: size * 0.2, height: size * 0.2)
                .offset(x: size * 0.30, y: -size * 0.30)
        }
        .frame(width: size, height: size)
    }
}

struct Eyebrow: View {
    let text: String
    var color: Color = Palette.gold
    var body: some View {
        Text(text.uppercased()).font(Typo.mono(11, .medium)).tracking(1.6).foregroundStyle(color)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var large = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typo.display(large ? 17 : 14, .semibold))
            .foregroundStyle(Palette.deep)
            .padding(.horizontal, large ? 26 : 18).padding(.vertical, large ? 14 : 9)
            .background(Capsule().fill(enabled ? Palette.gold : Palette.gold.opacity(0.3)))
            .shadow(color: Palette.gold.opacity(enabled ? 0.35 : 0), radius: large ? 22 : 12, y: 6)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct GhostButtonStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typo.body(13, .semibold))
            .foregroundStyle(Palette.bone)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(Palette.bone.opacity(configuration.isPressed ? 0.12 : 0.06)))
            .overlay(Capsule().stroke(Palette.lineStrong, lineWidth: 1))
            .contentShape(Capsule())
    }
}

/// Press and hold to confirm: a deliberate gesture for removing files. Gold fills left to right.
struct HoldButton: View {
    let title: String
    var duration: Double = 1.1
    let action: () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.gold.opacity(0.14))
                Capsule().stroke(Palette.gold.opacity(0.55), lineWidth: 1)
                label(Palette.gold)
                Capsule().fill(Palette.gold).frame(width: max(geo.size.height, geo.size.width * progress))
                    .opacity(progress > 0 ? 1 : 0)
                label(Palette.deep)
                    .mask(alignment: .leading) { Rectangle().frame(width: geo.size.width * progress) }
            }
        }
        .frame(height: 50)
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: duration, maximumDistance: 60) {
            action()
        } onPressingChanged: { pressing in
            withAnimation(pressing ? .linear(duration: duration) : .easeOut(duration: 0.25)) { progress = pressing ? 1 : 0 }
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private func label(_ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.tap.fill")
            Text(title)
        }
        .font(Typo.display(16, .semibold))
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Disk ring

/// The big disk ring: used space as a warm arc, free space as the gap, a number in the middle.
struct DiskRing: View {
    let capacity: Capacity?
    var scanning = false
    var freedPreview: Int64 = 0
    var size: CGFloat = 300

    @State private var spin = 0.0

    private var usedFraction: Double {
        guard let c = capacity, c.total > 0 else { return 0 }
        return Double(c.total - c.available) / Double(c.total)
    }
    private var previewFraction: Double {
        guard let c = capacity, c.total > 0 else { return 0 }
        return min(usedFraction, Double(freedPreview) / Double(c.total))
    }

    var body: some View {
        let line = size * 0.075
        ZStack {
            Circle().stroke(Palette.bone.opacity(0.06), lineWidth: line)
            // ticks
            ForEach(0..<60) { i in
                Rectangle().fill(Palette.bone.opacity(i % 5 == 0 ? 0.16 : 0.07))
                    .frame(width: 1, height: i % 5 == 0 ? 7 : 4)
                    .offset(y: -size / 2 - line - 6)
                    .rotationEffect(.degrees(Double(i) * 6))
            }
            Circle().trim(from: 0, to: usedFraction - previewFraction)
                .stroke(AngularGradient(colors: [Palette.bronze, Palette.gold, Palette.amber], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(360 * max(usedFraction, 0.01))),
                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if previewFraction > 0 {
                Circle().trim(from: usedFraction - previewFraction, to: usedFraction)
                    .stroke(Palette.gold.opacity(0.35), style: StrokeStyle(lineWidth: line, lineCap: .butt, dash: [3, 3]))
                    .rotationEffect(.degrees(-90))
            }
            if scanning {
                Circle().trim(from: 0, to: 0.16)
                    .stroke(AngularGradient(colors: [Palette.bone.opacity(0), Palette.bone.opacity(0.95)], center: .center,
                                            startAngle: .degrees(0), endAngle: .degrees(58)),
                            style: StrokeStyle(lineWidth: line * 0.4, lineCap: .round))
                    .frame(width: size - line * 2.6, height: size - line * 2.6)
                    .rotationEffect(.degrees(spin))
                    .onAppear { withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { spin = 360 } }
            }
            center
        }
        .frame(width: size, height: size)
        .background {
            Circle().fill(RadialGradient(colors: [Palette.gold.opacity(0.10), .clear], center: .center, startRadius: 0, endRadius: size * 0.7))
                .frame(width: size * 1.5, height: size * 1.5)
                .allowsHitTesting(false)
        }
        .animation(.smooth(duration: 0.5), value: freedPreview)
    }

    private var center: some View {
        VStack(spacing: 2) {
            if let c = capacity {
                let free = splitBytes(c.available + freedPreview)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(free.number).font(Typo.display(size * 0.22, .bold)).foregroundStyle(Palette.bone)
                        .contentTransition(.numericText())
                    Text(free.unit).font(Typo.display(size * 0.08, .semibold)).foregroundStyle(Palette.mute)
                }
                Text(freedPreview > 0 ? "free after unloading" : "free of \(bytes(c.total))")
                    .font(Typo.mono(12)).foregroundStyle(freedPreview > 0 ? Palette.gold : Palette.dim)
            } else {
                Text("—").font(Typo.display(size * 0.2))
            }
        }
    }
}

struct HealthBadge: View {
    let level: DoctorReport.Level
    var body: some View {
        let (text, color): (String, Color) = switch level {
        case .ok: ("Healthy", Palette.emerald)
        case .low: ("Getting full", Palette.gold)
        case .critical: ("Critically full", Palette.coral)
        }
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 7, height: 7).shadow(color: color, radius: 4)
            Text(text).font(Typo.mono(12, .medium)).foregroundStyle(color)
        }
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Capsule().fill(color.opacity(0.10)))
        .overlay(Capsule().stroke(color.opacity(0.3), lineWidth: 1))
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

// MARK: - Panels

struct Panel<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line, lineWidth: 1))
    }
}

/// A horizontal bar split into colored parts by kind, with gaps, like the site's rule lines.
struct KindBar: View {
    let parts: [(Kind, Int64)]
    var height: CGFloat = 12
    var body: some View {
        GeometryReader { geo in
            let total = max(1, parts.reduce(0) { $0 + $1.1 })
            let gap: CGFloat = 3
            let usable = geo.size.width - gap * CGFloat(max(0, parts.count - 1))
            HStack(spacing: gap) {
                ForEach(parts, id: \.0) { kind, b in
                    RoundedRectangle(cornerRadius: height / 3, style: .continuous).fill(kind.color)
                        .frame(width: max(3, usable * CGFloat(b) / CGFloat(total)))
                }
            }
        }
        .frame(height: height)
    }
}

struct KindDot: View {
    let kind: Kind
    var body: some View { RoundedRectangle(cornerRadius: 3).fill(kind.color).frame(width: 10, height: 10) }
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
                        .offset(x: rects[i].minX, y: rects[i].minY)
                }
            }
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
        let color = finding.kind.color
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? AnyShapeStyle(LinearGradient(colors: [color, color.opacity(0.82)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                   : AnyShapeStyle(color.opacity(hover ? 0.22 : 0.13)))
                if blocked { Stripes().stroke(color.opacity(0.16), lineWidth: 1).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(focused ? Palette.bone.opacity(0.9) : color.opacity(selected ? 0 : (hover ? 0.7 : 0.38)), lineWidth: focused ? 1.5 : 1)
                if w > 54 && h > 36 {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if selected { Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .bold)) }
                            else if blocked { Image(systemName: "lock.fill").font(.system(size: 10)) }
                            Text(bytes(finding.bytes)).font(Typo.mono(w > 140 ? 13 : 11, .medium))
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        if h > 62 && w > 96 {
                            Text(finding.title).font(Typo.body(w > 180 ? 13 : 11, .semibold)).lineLimit(h > 100 ? 3 : 2)
                                .opacity(selected ? 0.9 : 0.85)
                        }
                    }
                    .foregroundStyle(selected ? Palette.deep : Palette.bone)
                    .padding(10)
                } else if selected && w > 18 && h > 18 {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Palette.deep).padding(5)
                }
            }
        }
        .padding(2.5)
        .contentShape(Rectangle())
        .onHover { h in hover = h; if h { model.focused = finding.number } }
        .onTapGesture { model.toggle(finding.number) }
        .help(finding.title)
        .animation(.snappy(duration: 0.2), value: hover)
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

/// A round checkbox in the brand colors.
struct Check: View {
    let on: Bool
    var blocked = false
    var body: some View {
        ZStack {
            Circle().stroke(blocked ? Palette.dim.opacity(0.5) : (on ? Palette.gold : Palette.lineStrong), lineWidth: 1.5)
            if on { Circle().fill(Palette.gold); Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Palette.deep) }
            if blocked { Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(Palette.dim) }
        }
        .frame(width: 18, height: 18)
    }
}
