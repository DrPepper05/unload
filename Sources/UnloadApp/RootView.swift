import SwiftUI
import UnloadCore

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model)
            Rectangle().fill(Palette.line).frame(width: 1)
            ZStack {
                Backdrop()
                Group {
                    if model.phase == .cleaning || model.phase == .done {
                        CleaningView(model: model)
                    } else {
                        switch model.section {
                        case .overview: OverviewView(model: model)
                        case .cleanup: CleanupView(model: model)
                        case .insights: InsightsView(model: model)
                        }
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.99)))
            }
        }
        .background(Palette.bg)
        .foregroundStyle(Palette.bone)
        .tint(Palette.gold)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showReview) { ReviewView(model: model) }
    }
}

/// Maquette's backdrop: soft warm glows on near-black.
struct Backdrop: View {
    var body: some View {
        ZStack {
            Palette.bg
            RadialGradient(colors: [Color(hex: 0xC4552C, opacity: 0.20), .clear], center: UnitPoint(x: 0.78, y: 0.12), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color(hex: 0x7A6E62, opacity: 0.16), .clear], center: UnitPoint(x: 0.15, y: 0.95), startRadius: 0, endRadius: 480)
        }
        .ignoresSafeArea()
    }
}

struct Sidebar: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                LogoMark(size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Unload").font(Typo.display(19, .bold))
                    Text("by Maquette").font(Typo.mono(10)).foregroundStyle(Palette.dim)
                }
            }
            .padding(.top, 44).padding(.bottom, 30)

            VStack(spacing: 4) {
                ForEach(Section.allCases) { s in navItem(s) }
            }

            Spacer()

            disk
            Text("Nothing leaves your Mac.")
                .font(Typo.mono(10)).foregroundStyle(Palette.dim).padding(.top, 14)
        }
        .padding(.horizontal, 18).padding(.bottom, 20)
        .frame(width: 224)
        .background(Palette.panel.opacity(0.75))
    }

    private func navItem(_ s: Section) -> some View {
        let active = model.section == s && model.phase != .cleaning && model.phase != .done
        return Button {
            withAnimation(.snappy) { model.section = s }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: s.symbol).font(.system(size: 13, weight: .semibold)).frame(width: 18)
                    .foregroundStyle(active ? Palette.gold : Palette.mute)
                Text(s.title).font(Typo.body(13.5, active ? .semibold : .medium))
                    .foregroundStyle(active ? Palette.bone : Palette.mute)
                    .lineLimit(1).fixedSize()
                Spacer()
                if s == .cleanup, !model.selected.isEmpty {
                    Text(bytes(model.selectedBytes)).font(Typo.mono(10, .medium)).foregroundStyle(Palette.deep)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Palette.gold))
                        .contentTransition(.numericText())
                } else if s == .cleanup, !model.findings.isEmpty {
                    Text("\(model.findings.count)").font(Typo.mono(10, .medium)).foregroundStyle(Palette.dim)
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? Palette.bone.opacity(0.07) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.phase == .cleaning)
    }

    private var disk: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("MACINTOSH HD").font(Typo.mono(10, .medium)).tracking(1).foregroundStyle(Palette.dim)
                Spacer()
                Circle().fill(levelColor).frame(width: 6, height: 6)
            }
            if let c = model.capacity {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.bone.opacity(0.08))
                        Capsule().fill(LinearGradient(colors: [Palette.bronze, Palette.gold], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * CGFloat(c.total - c.available) / CGFloat(max(1, c.total)))
                    }
                }
                .frame(height: 5)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(bytes(c.available)).font(Typo.mono(12, .medium)).contentTransition(.numericText())
                    Text("free").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.bone.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.line, lineWidth: 1))
    }

    private var levelColor: Color {
        switch model.level { case .ok: Palette.emerald; case .low: Palette.gold; case .critical: Palette.coral }
    }
}

// MARK: - Overview

struct OverviewView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 40) {
                VStack(alignment: .leading, spacing: 0) {
                    switch model.phase {
                    case .scanning: scanningText
                    case .ready: resultText
                    default: introText
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                DiskRing(capacity: model.capacity, scanning: model.phase == .scanning, size: 290)
                    .frame(width: 340, height: 340)
            }
            .padding(.horizontal, 56)
            .frame(maxHeight: .infinity)

            if model.phase == .ready { summary.padding(.horizontal, 56).padding(.bottom, 40) }
        }
    }

    private var introText: some View {
        VStack(alignment: .leading, spacing: 22) {
            Eyebrow(text: "Storage doctor for your Mac")
            Text("Every gigabyte,\nexplained.")
                .font(Typo.display(58, .bold)).lineSpacing(-6).fixedSize(horizontal: false, vertical: true)
            Text("Unload finds what's filling your Mac, tells you what each thing is in plain words, and removes only what you choose. Nothing is pre-selected. Nothing goes without your yes.")
                .font(Typo.body(15.5)).foregroundStyle(Palette.mute).lineSpacing(4).frame(maxWidth: 460, alignment: .leading)
            HStack(spacing: 16) {
                Button { model.scan() } label: { Label("Scan my Mac", systemImage: "sparkle.magnifyingglass") }
                    .buttonStyle(PrimaryButtonStyle(large: true))
                    .keyboardShortcut(.defaultAction)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read-only").font(Typo.mono(11, .medium)).foregroundStyle(Palette.bone)
                    Text("about a minute").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                }
            }
            .padding(.top, 8)
            HealthBadge(level: model.level).padding(.top, 6)
        }
    }

    private var scanningText: some View {
        VStack(alignment: .leading, spacing: 22) {
            Eyebrow(text: "Looking around · read-only")
            Text("Reading\nyour disk…").font(Typo.display(58, .bold)).lineSpacing(-6)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(model.steps.enumerated()), id: \.offset) { i, step in
                    let latest = i == model.steps.count - 1
                    HStack(spacing: 10) {
                        if latest { Spinner(size: 11) } else { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.gold.opacity(0.6)).frame(width: 11) }
                        Text(step).font(Typo.mono(12.5)).lineLimit(1)
                    }
                    .foregroundStyle(latest ? Palette.bone : Palette.dim.opacity(0.4 + Double(i) * 0.1))
                }
            }
            .frame(height: 150, alignment: .bottomLeading)
            .animation(.snappy, value: model.checks)
            Text("\(model.checks) checks · nothing is changed").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                .contentTransition(.numericText())
        }
    }

    private var resultText: some View {
        let total = model.safeBytes + model.reviewBytes
        let t = splitBytes(total)
        return VStack(alignment: .leading, spacing: 20) {
            Eyebrow(text: "Scan complete")
            VStack(alignment: .leading, spacing: 0) {
                Text("We found").font(Typo.display(44, .bold)).foregroundStyle(Palette.mute)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(t.number).font(Typo.display(92, .heavy)).foregroundStyle(
                        LinearGradient(colors: [Palette.bone, Palette.gold], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text(t.unit).font(Typo.display(40, .bold)).foregroundStyle(Palette.gold)
                }
                Text("you could get back.").font(Typo.display(44, .bold))
            }
            HStack(spacing: 14) {
                Button { withAnimation(.snappy) { model.section = .cleanup } } label: {
                    Label("Choose what to unload", systemImage: "arrow.right")
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .keyboardShortcut(.defaultAction)
                Button("Scan again") { model.scan() }.buttonStyle(GhostButtonStyle())
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 14) {
            card("Safe to remove", model.safeBytes, Palette.gold, "Caches and build files. They rebuild themselves when needed.")
            card("Your call", model.reviewBytes, Palette.lilac, "Apps you don't open, leftovers, VMs. These go to the Trash.")
            card("Hidden by macOS", model.hiddenBytes, Palette.sky, "Simulators, snapshots and swap: the “System Data” mystery.") {
                withAnimation(.snappy) { model.section = .insights }
            }
        }
    }

    private func card(_ title: String, _ b: Int64, _ color: Color, _ text: String, action: (() -> Void)? = nil) -> some View {
        Panel(padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(title.uppercased()).font(Typo.mono(10.5, .medium)).tracking(1.2).foregroundStyle(Palette.mute)
                    Spacer()
                    if action != nil { Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.dim) }
                }
                Text(bytes(b)).font(Typo.display(30, .bold)).foregroundStyle(Palette.bone)
                Text(text).font(Typo.body(12)).foregroundStyle(Palette.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture { action?() }
    }
}
