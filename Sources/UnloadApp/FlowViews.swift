import AppKit
import SwiftUI
import UnloadCore

// MARK: - Review

struct ReviewView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = model.selectedFindings.sorted { $0.bytes > $1.bytes }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: "Last look")
                Text("Unload \(chosen.count) item\(chosen.count == 1 ? "" : "s")?").font(Typo.display(30, .bold)).tracking(-0.5)
                Text("Each one is checked again right before it's removed. Anything that changed, or whose app is open, is skipped.")
                    .font(Typo.body(13)).foregroundStyle(Palette.mute).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 30).padding(.top, 30).padding(.bottom, 24)

            Hairline()

            Scrollable {
                VStack(alignment: .leading, spacing: 20) {
                    group("Deleted", "rebuilds itself when needed", chosen.filter { $0.removal == .delete })
                    group("Emptied", "the folder stays", chosen.filter { $0.removal == .deleteContents })
                    group("Moved to the Trash", "you can put it back", chosen.filter { $0.removal == .trash })
                    group("Removed with Xcode", "using its own tool", chosen.filter { if case .command = $0.removal { true } else { false } })
                }
                .padding(.horizontal, 30).padding(.vertical, 22)
            }
            .frame(maxHeight: 290)

            Hairline()

            VStack(spacing: 16) {
                if let c = model.capacity {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Eyebrow(text: "Free space")
                        Spacer()
                        Text(bytes(c.available)).font(Typo.mono(13)).foregroundStyle(Palette.mute)
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.dim)
                        Text("≈ " + bytes(c.available + model.selectedFreedNow)).font(Typo.mono(17, .medium)).foregroundStyle(Palette.gold)
                    }
                }
                HoldButton(title: "Hold to unload \(bytes(model.selectedBytes))") { model.clean() }
                Button("Not yet") { dismiss() }
                    .buttonStyle(QuietButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 30).padding(.top, 22).padding(.bottom, 24)
        }
        .frame(width: 540)
        .background(Palette.panel)
        .foregroundStyle(Palette.bone)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func group(_ title: String, _ note: String, _ items: [Finding]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(Typo.body(13.5, .bold))
                    Text(note).font(Typo.body(12.5)).foregroundStyle(Palette.dim)
                    Spacer()
                    Text(bytes(items.reduce(0) { $0 + $1.bytes })).font(Typo.mono(12, .medium)).foregroundStyle(Palette.mute)
                }
                ForEach(items) { f in
                    HStack(spacing: 10) {
                        Text(f.title).font(Typo.body(13)).foregroundStyle(Palette.mute).lineLimit(1)
                        Spacer()
                        Text(bytes(f.bytes)).font(Typo.mono(12)).foregroundStyle(Palette.dim)
                    }
                    .padding(.leading, 14)
                }
            }
        }
    }
}

// MARK: - Cleaning and done

struct CleaningView: View {
    @Bindable var model: AppModel

    var body: some View {
        Driven(t: model.celebrate) { c in
            content(c)
        }
    }

    private func content(_ c: Double) -> some View {
        let done = model.phase == .done
        return HStack(alignment: .center, spacing: 32) {
            VStack(alignment: .leading, spacing: 0) {
                if done { doneHeadline(c) } else { cleaningHeadline }
                list(done).padding(.top, 30)
                if done { doneActions.padding(.top, 30).opacity(seg(c, 0.45, 0.9)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ring(done, c).frame(width: 340)
        }
        .padding(.leading, 64).padding(.trailing, 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cleaningHeadline: some View {
        let removed = model.order.filter { model.departed.contains($0) }.count
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: "Unloading · \(removed) of \(model.order.count)").contentTransition(.numericText()).padding(.bottom, 20)
            Text("Making room…").font(Typo.display(60, .bold)).tracking(-1.6)
            HStack(spacing: 6) {
                RollingBytes(value: Double(model.freedNow), font: Typo.mono(13, .medium), color: Palette.gold)
                Text("freed so far").font(Typo.mono(13)).foregroundStyle(Palette.dim)
            }
            .padding(.top, 14)
        }
    }

    private func doneHeadline(_ c: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: "Done").padding(.bottom, 18)
            Text("You got back").font(Typo.display(34, .semibold)).tracking(-0.6).foregroundStyle(Palette.mute)
            RollingHero(value: Double(model.freedNow) * easeOut(c / 0.85), size: 112, color: Palette.gold, unitColor: Palette.gold.opacity(0.8))
                .padding(.top, -4)
            if model.movedToTrash > 0 {
                Text("+ \(bytes(model.movedToTrash)) in the Trash. Empty it when you're sure, to free that too.")
                    .font(Typo.body(14)).foregroundStyle(Palette.mute)
                    .opacity(seg(c, 0.4, 0.8))
            }
        }
    }

    /// While cleaning: the queue. Removed items move out to the left, one by one; skips and failures stay with the reason.
    @ViewBuilder
    private func list(_ done: Bool) -> some View {
        let staying = model.order.filter { !model.departed.contains($0) }
        if done {
            let removed = model.order.count - staying.count
            VStack(alignment: .leading, spacing: 8) {
                Text("\(removed) item\(removed == 1 ? "" : "s") removed" + (staying.isEmpty ? "." : " · \(staying.count) left as they were"))
                    .font(Typo.mono(12)).foregroundStyle(Palette.dim)
                ForEach(staying, id: \.self) { n in if let f = model.finding(n) { row(f) } }
            }
            .frame(maxWidth: 520, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(staying, id: \.self) { n in
                    if let f = model.finding(n) {
                        row(f).transition(.asymmetric(insertion: .opacity,
                                                      removal: Motion.reduced ? .opacity : .offset(x: -56).combined(with: .opacity)))
                    }
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            .frame(height: 230, alignment: .top)
            .clipped()
        }
    }

    private func row(_ f: Finding) -> some View {
        let (icon, note, color) = status(f)
        let active = model.current == f.number
        return HStack(spacing: 12) {
            ZStack {
                if active { Spinner(size: 12) } else { Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(color) }
            }
            .frame(width: 16)
            Text(f.title).font(Typo.body(13, .medium)).lineLimit(1)
                .foregroundStyle(model.outcomes[f.number] == nil && !active ? Palette.mute : Palette.bone)
            Spacer(minLength: 8)
            Text(note).font(Typo.mono(12)).foregroundStyle(color).lineLimit(1)
        }
        .padding(.vertical, 7)
    }

    private func status(_ f: Finding) -> (String, String, Color) {
        switch model.outcomes[f.number] {
        case nil: return model.current == f.number ? ("", "removing…", Palette.gold) : ("circle", bytes(f.bytes), Palette.dim)
        case .deleted(let b)?, .ranCommand(let b)?: return ("checkmark", "freed \(bytes(b))", Palette.mute)
        case .trashed(let b)?: return ("trash", "\(bytes(b)) to Trash", Palette.mute)
        case .wouldRemove?: return ("eye", "checked", Palette.mute)
        case .skipped(let why)?: return ("arrow.uturn.right", "skipped: \(why)", Palette.mute)
        case .failed(let why)?: return ("xmark", "failed: \(why)", Palette.danger)
        }
    }

    private func ring(_ done: Bool, _ c: Double) -> some View {
        let before = model.capacityBefore ?? model.capacity
        let remaining = model.order.filter { model.outcomes[$0] == nil }.compactMap(model.finding).reduce(Int64(0)) { $0 + $1.bytes }
        return VStack(spacing: 18) {
            if done, let b = before, let after = model.capacity {
                // The celebration: free space rolls from before to after while the freed part lifts out of the ring.
                let avail = Double(b.available) + Double(after.available - b.available) * easeOut(c / 0.9)
                DiskRing(capacity: (after.total, Int64(avail)), size: 300, lift: c, liftBytes: model.freedNow)
            } else {
                DiskRing(capacity: before.map { ($0.total, $0.available + model.freedNow) }, reclaimable: remaining, size: 300)
            }
            RingKey(text: done ? "freed" : "still to go").opacity(done ? 1 - seg(c, 0.4, 1) : 1)
        }
    }

    private var doneActions: some View {
        HStack(spacing: 22) {
            Button { model.finishCleaning() } label: { Text("Back to overview") }
                .buttonStyle(PrimaryButtonStyle(large: true)).keyboardShortcut(.defaultAction)
            if model.movedToTrash > 0 {
                Button("Open the Trash") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")) }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }
}

// MARK: - Space explained

struct InsightsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Scrollable {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Space explained").font(Typo.display(34, .bold)).tracking(-0.6)
                    Text("Where your gigabytes are, including what Finder never shows you.")
                        .font(Typo.body(13.5)).foregroundStyle(Palette.mute)
                }
                if model.scannedAt == nil {
                    EmptyState(model: model).frame(height: 420)
                } else {
                    found.padding(.top, 36)
                    Hairline().padding(.vertical, 34)
                    HStack(alignment: .top, spacing: 56) {
                        hiddenList.frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
                        foldersList.frame(width: 340, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 44).padding(.top, 40).padding(.bottom, 34)
        }
    }

    /// The one data view on this screen: category colors live here and in its legend.
    private var found: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: "What Unload found, by kind")
                Spacer()
                Text(bytes(model.safeBytes + model.reviewBytes)).font(Typo.display(30, .bold)).tracking(-0.5)
            }
            KindBar(parts: model.kindsPresent.map { ($0, model.bytes(of: $0)) }, height: 14)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 32)], alignment: .leading, spacing: 14) {
                ForEach(model.kindsPresent) { kind in
                    let count = model.findings.filter { $0.kind == kind }.count
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        KindSwatch(kind: kind).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        Text(kind.name).font(Typo.body(13, .semibold))
                        Text("\(count)").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                        Spacer()
                        Text(bytes(model.bytes(of: kind))).font(Typo.mono(12)).foregroundStyle(Palette.mute)
                    }
                }
            }
        }
    }

    private var hiddenList: some View {
        VStack(alignment: .leading, spacing: 20) {
            Eyebrow(text: "Hidden in “System Data”")
            if model.hidden.isEmpty {
                Text("Nothing unusual is hiding.").font(Typo.body(13.5)).foregroundStyle(Palette.mute)
            }
            ForEach(Array(model.hidden.enumerated()), id: \.offset) { _, h in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(h.title).font(Typo.body(14.5, .semibold))
                        Spacer()
                        Text(h.bytes.map(bytes) ?? "varies").font(Typo.mono(12.5, .medium)).foregroundStyle(Palette.mute)
                    }
                    Text(h.explanation).font(Typo.body(13)).foregroundStyle(Palette.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var foldersList: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Eyebrow(text: "Biggest folders in your home")
                Spacer()
                if model.foldersLoading { Spinner(size: 11, color: Palette.mute) }
            }
            .padding(.bottom, 6)
            if model.folders.isEmpty && model.foldersLoading {
                Text("Measuring… this takes up to a minute.").font(Typo.body(13)).foregroundStyle(Palette.dim)
            }
            let top = Double(model.folders.first?.bytes ?? 1)
            ForEach(model.folders, id: \.path) { f in
                FolderRow(path: f.path, bytes: f.bytes, fraction: Double(f.bytes) / top)
            }
        }
    }
}

struct FolderRow: View {
    let path: String
    let bytes: Int64
    let fraction: Double
    @State private var hover = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(shortPath(path)).font(Typo.mono(12)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(hover ? Palette.bone : Palette.mute)
                Spacer()
                Text(UnloadApp.bytes(bytes)).font(Typo.mono(12, .medium))
            }
            GeometryReader { geo in
                Capsule().fill(Palette.bone.opacity(hover ? 0.5 : 0.3))
                    .frame(width: max(4, geo.size.width * fraction))
            }
            .frame(height: 3)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(Motion.micro, value: hover)
        .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
        .help("Show in Finder")
    }
}
