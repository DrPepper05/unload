import AppKit
import SwiftUI
import UnloadCore

struct RootView: View {
    @Bindable var model: AppModel
    @Namespace private var ns
    @Environment(\.snapshotMode) private var snapshot
    @State private var keyMonitor: Any?

    var body: some View {
        // The intro is one number (0…1) animated linearly; every frame is a pure function of it.
        Driven(t: model.introProgress) { t in
            let seconds = t * AppModel.introDuration
            main
                .environment(\.introTime, model.introPlaying && !model.introStill ? seconds : nil)
                .overlayPreferenceValue(IntroAnchorKey.self) { anchors in
                    if model.introPlaying {
                        GeometryReader { geo in
                            IntroOverlay(seconds: model.introStill ? 3 : seconds, still: model.introStill,
                                         headline: anchors["headline"].map { geo[$0] }, size: geo.size) { model.skipIntro() }
                        }
                        .transition(.opacity)
                    }
                }
        }
        .environment(\.matchSpace, ns)
        .background(Palette.bg)
        .foregroundStyle(Palette.bone)
        .tint(Palette.gold)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showReview) { ReviewView(model: model) }
        .onAppear {
            guard !snapshot else { return }
            model.startIntroIfNeeded()
            // Space, Esc or Return skip the intro.
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [model] event in
                let code = event.keyCode
                let handled = MainActor.assumeIsolated { () -> Bool in
                    guard model.introPlaying, [49, 53, 36].contains(code) else { return false }
                    model.skipIntro()
                    return true
                }
                return handled ? nil : event
            }
        }
        .onDisappear { if let keyMonitor { NSEvent.removeMonitor(keyMonitor) } }
    }

    private var main: some View {
        HStack(spacing: 0) {
            Sidebar(model: model)
                .introArrive(at: 7.9, duration: 0.9, dx: -18, dy: 0)
            Hairline(vertical: true).introArrive(at: 7.9, duration: 0.9, dy: 0)
            ZStack {
                Palette.bg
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
                .transition(.opacity)
            }
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Bindable var model: AppModel
    @Namespace private var nav

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                LogoMark(size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Unload").font(Typo.display(18, .bold)).tracking(-0.3)
                    Text("by Maquette").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                }
            }
            .padding(.leading, 6).padding(.top, 46).padding(.bottom, 34)

            VStack(spacing: 2) {
                ForEach(Section.allCases) { s in navItem(s) }
            }

            Spacer()

            disk
        }
        .padding(.horizontal, 14).padding(.bottom, 22)
        .frame(width: 220)
        .background(Palette.panel)
    }

    private func navItem(_ s: Section) -> some View {
        let active = model.section == s && model.phase != .cleaning && model.phase != .done
        return Button {
            withAnimation(Motion.scene) { model.section = s }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: s.symbol).font(.system(size: 12.5, weight: .medium)).frame(width: 18)
                Text(s.title).font(Typo.body(13.5, active ? .semibold : .medium)).lineLimit(1).fixedSize()
                Spacer()
                if s == .cleanup, !model.selected.isEmpty {
                    RollingBytes(value: Double(model.selectedBytes), font: Typo.mono(11, .medium), color: Palette.gold)
                        .lineLimit(1).fixedSize()
                } else if s == .cleanup, !model.findings.isEmpty {
                    Text("\(model.findings.count)").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                }
            }
            .foregroundStyle(active ? Palette.bone : Palette.mute)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background {
                // The highlight slides between items instead of jumping.
                if active {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.bone.opacity(0.07))
                        .matchedGeometryEffect(id: "nav", in: nav)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.phase == .cleaning)
    }

    private var disk: some View {
        VStack(alignment: .leading, spacing: 9) {
            Eyebrow(text: "Macintosh HD")
            if let c = model.capacity {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.bone.opacity(0.08))
                        Capsule().fill(Palette.bone.opacity(0.45))
                            .frame(width: geo.size.width * CGFloat(c.total - c.available) / CGFloat(max(1, c.total)))
                    }
                }
                .frame(height: 4)
                .animation(Motion.data, value: c.available)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        RollingBytes(value: Double(c.available), font: Typo.mono(12, .medium))
                        Text("free of \(bytes(c.total))").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                    }
                    Text(healthWord(model.level)).font(Typo.body(12, .medium))
                        .foregroundStyle(model.level == .critical ? Palette.danger : Palette.mute)
                }
            }
        }
        .padding(.horizontal, 8)
    }
}

/// Disk health as a word, not a dot (rulebook §2.3).
func healthWord(_ level: DoctorReport.Level) -> String {
    switch level {
    case .ok: "Plenty of room"
    case .low: "Getting full"
    case .critical: "Critically full"
    }
}

// MARK: - Overview

/// Where the intro's headline lands: the real Overview headline reports its bounds.
struct IntroAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// "Every gigabyte, explained." The same view in the intro and on the Overview, so one becomes the other.
struct PromiseHeadline: View {
    var body: some View {
        Text("Every gigabyte,\nexplained.")
            .font(Typo.display(60, .bold)).tracking(-1.6)
            .fixedSize()
    }
}

struct OverviewView: View {
    @Bindable var model: AppModel
    @Environment(\.introTime) private var introTime

    var body: some View {
        Driven(t: model.revealProgress) { t in
            content(reveal: t * 2.4)
        }
    }

    private func content(reveal r: Double) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 32) {
                VStack(alignment: .leading, spacing: 0) {
                    switch model.phase {
                    case .scanning: scanningText
                    case .ready: resultText(r)
                    default: introText
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ring(r)
            }
            .padding(.leading, 64).padding(.trailing, 48)
            .frame(maxHeight: .infinity)

            if model.phase == .ready { summary(r).padding(.horizontal, 64).padding(.bottom, 44) }
        }
    }

    private func ring(_ r: Double) -> some View {
        let total = model.safeBytes + model.reviewBytes
        let drawn = introTime.map { seg($0, 7.5, 8.85) } ?? 1
        return VStack(spacing: 18) {
            DiskRing(capacity: model.capacity,
                     reclaimable: model.phase == .ready ? Int64(Double(total) * easeOut(r / 0.9)) : 0,
                     size: 300, drawn: drawn, dimmed: model.phase == .scanning)
            RingKey(text: "could come back").opacity(model.phase == .ready ? seg(r, 0.4, 0.9) : 0)
        }
        .frame(width: 340)
    }

    private var introText: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: "Storage doctor for your Mac")
                .padding(.bottom, 20)
                .introArrive(at: 8.0)
            PromiseHeadline()
                .anchorPreference(key: IntroAnchorKey.self, value: .bounds) { ["headline": $0] }
                .opacity(introTime == nil ? 1 : 0)
            Text("Unload finds what's filling your Mac and says what each thing is in plain words. Nothing is pre-selected, and nothing is removed without your yes.")
                .font(Typo.body(15.5)).foregroundStyle(Palette.mute).lineSpacing(4)
                .frame(maxWidth: 440, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22)
                .introArrive(at: 8.05)
            HStack(spacing: 18) {
                Button { model.scan() } label: { Text("Scan my Mac") }
                    .buttonStyle(PrimaryButtonStyle(large: true))
                    .keyboardShortcut(.defaultAction)
                Text("Read-only · about a minute").font(Typo.mono(12)).foregroundStyle(Palette.dim)
            }
            .padding(.top, 34)
            .introArrive(at: 8.2)
        }
    }

    private var scanningText: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: "Scanning · read-only").padding(.bottom, 20)
            Text("Reading\nyour disk…").font(Typo.display(60, .bold)).tracking(-1.6).fixedSize()
            VStack(alignment: .leading, spacing: 10) {
                RibbedBar(progress: model.scanFraction, start: model.scanStarted)
                    .frame(width: 380)
                HStack {
                    Text("\(model.checks) checks").font(Typo.mono(12)).foregroundStyle(Palette.mute)
                        .contentTransition(.numericText())
                    Spacer()
                    Text("nothing is changed").font(Typo.mono(12)).foregroundStyle(Palette.dim)
                }
                .frame(width: 380)
            }
            .padding(.top, 34)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(model.steps.enumerated()), id: \.element) { i, step in
                    let latest = i == model.steps.count - 1
                    HStack(spacing: 10) {
                        if latest { Spinner(size: 10, color: Palette.bone) }
                        else { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).frame(width: 10) }
                        Text(step).font(Typo.mono(12.5)).lineLimit(1)
                    }
                    .foregroundStyle(latest ? Palette.bone : Palette.dim)
                    .opacity(latest ? 1 : 0.55 + Double(i) * 0.08)
                    .transition(.asymmetric(insertion: .offset(y: 10).combined(with: .opacity), removal: .offset(y: -10).combined(with: .opacity)))
                }
            }
            .frame(height: 140, alignment: .bottomLeading)
            .padding(.top, 26)
            .animation(Motion.state, value: model.checks)
        }
    }

    private func resultText(_ r: Double) -> some View {
        let total = model.safeBytes + model.reviewBytes
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: "Scan complete · \(model.findings.count) items").padding(.bottom, 18)
            Text("You could get back").font(Typo.display(34, .semibold)).tracking(-0.6).foregroundStyle(Palette.mute)
            // Stage 1: the total rolls up.
            RollingHero(value: Double(total) * easeOut(r / 0.9), size: 112)
                .padding(.top, -4)
            HStack(spacing: 22) {
                Button { withAnimation(Motion.data) { model.section = .cleanup } } label: {
                    Label("Choose what to unload", systemImage: "arrow.right").labelStyle(TrailingIcon())
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .keyboardShortcut(.defaultAction)
                Button("Scan again") { model.scan() }.buttonStyle(QuietButtonStyle())
            }
            .padding(.top, 26)
        }
    }

    /// Stage 2 (categories) and stage 3 (tiles).
    private func summary(_ r: Double) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Hairline().opacity(seg(r, 0.7, 1.1))
            HStack(alignment: .top, spacing: 40) {
                column(0, r, "Safe to remove", model.safeBytes, "Caches and build files. They rebuild themselves.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                column(1, r, "Your call", model.reviewBytes, "Unused apps, leftovers, VMs.")
                    .frame(width: 250, alignment: .leading)
                column(2, r, "Hidden by macOS", model.hiddenBytes, "The “System Data” nobody explains.", link: true)
                    .frame(width: 250, alignment: .leading)
            }
            TileStrip(model: model, reveal: seg(r, 1.35, 2.4, ease: false))
                .frame(height: 30)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(Motion.data) { model.section = .cleanup } }
                .help("Open the storage map")
        }
    }

    private func column(_ i: Int, _ r: Double, _ title: String, _ b: Int64, _ text: String, link: Bool = false) -> some View {
        let p = easeOut((r - 0.8 - Double(i) * 0.14) / 0.55)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Eyebrow(text: title)
                if link { Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.dim) }
            }
            Text(bytes(b)).font(Typo.display(30, .bold)).tracking(-0.5)
            Text(text).font(Typo.body(13)).foregroundStyle(Palette.mute).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .opacity(p)
        .offset(y: 10 * (1 - p))
        .contentShape(Rectangle())
        .onTapGesture { if link { withAnimation(Motion.scene) { model.section = .insights } } }
    }
}

struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) { configuration.title; configuration.icon.font(.system(size: 13, weight: .bold)) }
    }
}

// MARK: - Intro

/// The first-launch intro, in three beats over 9 s (rulebook §7):
///  1. 0.0–3.8 s  brand: the mark draws itself, its dot lifts out, the wordmark lands; held, then it leaves.
///  2. 3.8–7.0 s  promise: "Every gigabyte, explained." then "Nothing deleted without your yes."; each held ≥ 1.5 s.
///  3. 7.0–9.0 s  hand-over: the headline glides to its place on the Overview, the real disk ring draws itself,
///                the sidebar and the Scan button arrive. The last frame is the Overview.
/// Click, Space, Esc or Return skips. Reduce Motion: a still card that crossfades away.
struct IntroOverlay: View {
    let seconds: Double
    let still: Bool
    let headline: CGRect?
    let size: CGSize
    let skip: () -> Void

    var body: some View {
        let s = seconds
        let bg = still ? 1 : 1 - seg(s, 7.0, 7.7)
        ZStack(alignment: .topLeading) {
            Palette.bg.opacity(bg)
            if still { stillCard } else {
                brand(s)
                promise(s)
            }
            Button(action: skip) {
                HStack(spacing: 8) {
                    Text("Skip")
                    Text("esc").font(Typo.mono(10.5)).padding(.horizontal, 5).padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.lineStrong, lineWidth: 1))
                }
            }
            .buttonStyle(QuietButtonStyle(size: 12.5))
            .foregroundStyle(Palette.dim)
            .padding(.top, 22).padding(.trailing, 28)
            .frame(width: size.width, alignment: .trailing)
            .opacity(still ? 1 : seg(s, 0.6, 1.4) * (1 - seg(s, 6.8, 7.3)))
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture(perform: skip)
        .allowsHitTesting(still || s < 7.6)
    }

    /// Beat 1.
    private func brand(_ s: Double) -> some View {
        let arrive = seg(s, 1.4, 2.1)
        let by = seg(s, 1.8, 2.4)
        let exit = seg(s, 3.3, 3.9)
        return VStack(spacing: 26) {
            LogoMark(size: 92, draw: seg(s, 0.4, 1.6), lift: easeOutBack(seg(s, 1.3, 1.95, ease: false)))
            VStack(spacing: 6) {
                Text("Unload").font(Typo.display(44, .bold)).tracking(-1)
                    .opacity(arrive).offset(y: 8 * (1 - arrive))
                Text("by Maquette").font(Typo.mono(12)).foregroundStyle(Palette.dim)
                    .opacity(by).offset(y: 6 * (1 - by))
            }
        }
        .scaleEffect(1 - 0.04 * exit)
        .offset(y: -14 * exit)
        .opacity(1 - exit)
        .position(x: size.width / 2, y: size.height / 2 - 10)
    }

    /// Beats 2 and 3.
    private func promise(_ s: Double) -> some View {
        let a = seg(s, 3.9, 4.6)
        let b = seg(s, 4.9, 5.5)
        let bExit = seg(s, 7.0, 7.4)
        let glide = seg(s, 7.0, 7.9)
        let line2Height: CGFloat = 34, gap: CGFloat = 26
        let h = headline?.size ?? CGSize(width: 440, height: 150)
        let start = CGPoint(x: size.width / 2, y: size.height / 2 - (line2Height + gap) / 2)
        let end = headline.map { CGPoint(x: $0.midX, y: $0.midY) } ?? start
        return PromiseHeadline()
            .overlay(alignment: .topLeading) {
                Text("Nothing deleted without your yes.")
                    .font(Typo.display(28, .medium)).tracking(-0.4).foregroundStyle(Palette.mute)
                    .fixedSize()
                    .offset(y: h.height + gap + 8 * (1 - b) - 6 * bExit)
                    .opacity(b * (1 - bExit))
            }
            .offset(y: 14 * (1 - a))
            .opacity(a * (headline == nil ? 1 - bExit : 1))
            .position(x: lerp(start.x, end.x, glide), y: lerp(start.y, end.y, glide))
    }

    private var stillCard: some View {
        VStack(alignment: .leading, spacing: 26) {
            LogoMark(size: 56)
            PromiseHeadline()
            Text("Nothing deleted without your yes.").font(Typo.display(28, .medium)).foregroundStyle(Palette.mute)
        }
        .position(x: size.width / 2, y: size.height / 2)
    }
}

/// Ease-out with a small overshoot: the dot lifts out a touch too far and settles (follow-through).
func easeOutBack(_ x: Double) -> Double {
    let c1 = 1.4, c3 = c1 + 1
    let y = x - 1
    return 1 + c3 * y * y * y + c1 * y * y
}

/// The ring's one-line key: what gold means on it.
struct RingKey: View {
    let text: String
    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1).fill(Palette.gold).frame(width: 12, height: 3)
            Text(text).font(Typo.mono(12)).foregroundStyle(Palette.dim)
        }
    }
}
