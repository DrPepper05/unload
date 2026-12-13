import SwiftUI
import UnloadCore

// MARK: - Review

struct ReviewView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = model.selectedFindings.sorted { $0.bytes > $1.bytes }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Last look")
                Text("Unload \(chosen.count) item\(chosen.count == 1 ? "" : "s")?").font(Typo.display(30, .bold))
                Text("Each one is checked again right before it's removed. Anything that changed, or whose app is open, is skipped.")
                    .font(Typo.body(12.5)).foregroundStyle(Palette.mute).fixedSize(horizontal: false, vertical: true)
            }
            .padding(28)

            Rectangle().fill(Palette.line).frame(height: 1)

            Scrollable {
                VStack(alignment: .leading, spacing: 18) {
                    group("Deleted", "rebuilds itself when needed", "bolt.fill", chosen.filter { $0.removal == .delete })
                    group("Emptied", "the folder stays", "tray", chosen.filter { $0.removal == .deleteContents })
                    group("Moved to the Trash", "you can put it back", "trash", chosen.filter { $0.removal == .trash })
                    group("Removed with Xcode", "using its own tool", "hammer", chosen.filter { if case .command = $0.removal { true } else { false } })
                }
                .padding(28)
            }
            .frame(maxHeight: 300)

            Rectangle().fill(Palette.line).frame(height: 1)

            VStack(spacing: 18) {
                if let c = model.capacity {
                    HStack(alignment: .firstTextBaseline) {
                        Text("FREE SPACE").font(Typo.mono(10.5, .medium)).tracking(1.2).foregroundStyle(Palette.dim)
                        Spacer()
                        Text(bytes(c.available)).font(Typo.mono(14)).foregroundStyle(Palette.mute)
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.dim)
                        Text("≈ " + bytes(c.available + model.selectedFreedNow)).font(Typo.display(22, .bold)).foregroundStyle(Palette.gold)
                    }
                }
                HoldButton(title: "Hold to unload \(bytes(model.selectedBytes))") { model.clean() }
                Button("Not yet") { dismiss() }
                    .buttonStyle(.plain).font(Typo.body(13, .medium)).foregroundStyle(Palette.mute)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(28)
        }
        .frame(width: 540)
        .background(Palette.panel)
        .foregroundStyle(Palette.bone)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func group(_ title: String, _ note: String, _ symbol: String, _ items: [Finding]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.gold)
                    Text(title).font(Typo.body(13, .bold))
                    Text(note).font(Typo.body(12)).foregroundStyle(Palette.dim)
                    Spacer()
                    Text(bytes(items.reduce(0) { $0 + $1.bytes })).font(Typo.mono(12, .medium)).foregroundStyle(Palette.mute)
                }
                ForEach(items) { f in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(f.kind.color).frame(width: 3, height: 14)
                        Text(f.title).font(Typo.body(12.5)).foregroundStyle(Palette.mute).lineLimit(1)
                        Spacer()
                        Text(bytes(f.bytes)).font(Typo.mono(11.5)).foregroundStyle(Palette.dim)
                    }
                    .padding(.leading, 19)
                }
            }
        }
    }
}

// MARK: - Cleaning and done

struct CleaningView: View {
    @Bindable var model: AppModel

    var body: some View {
        let done = model.phase == .done
        HStack(alignment: .center, spacing: 56) {
            VStack(alignment: .leading, spacing: 22) {
                Eyebrow(text: done ? "Done" : "Unloading", color: done ? Palette.emerald : Palette.gold)
                if done { doneHeadline } else {
                    Text("Making room…").font(Typo.display(54, .bold))
                }
                list
                if done { doneActions }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DiskRing(capacity: done ? model.capacity : model.capacityBefore.map { ($0.total, $0.available + model.freedNow) },
                     scanning: !done, size: 270)
                .frame(width: 320, height: 320)
        }
        .padding(.horizontal, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var doneHeadline: some View {
        let freed = splitBytes(model.freedNow)
        return VStack(alignment: .leading, spacing: 4) {
            Text("You got back").font(Typo.display(40, .bold)).foregroundStyle(Palette.mute)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(freed.number).font(Typo.display(88, .heavy)).foregroundStyle(
                    LinearGradient(colors: [Palette.bone, Palette.gold], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(freed.unit).font(Typo.display(38, .bold)).foregroundStyle(Palette.gold)
            }
            if model.movedToTrash > 0 {
                Text("+ \(bytes(model.movedToTrash)) in the Trash. Empty it when you're sure, to free that too.")
                    .font(Typo.body(13.5)).foregroundStyle(Palette.mute)
            }
        }
    }

    private var list: some View {
        Panel(padding: 6) {
            Scrollable {
                VStack(spacing: 0) {
                    ForEach(model.order, id: \.self) { n in
                        if let f = model.finding(n) { row(f) }
                    }
                }
            }
            .frame(maxHeight: 250)
        }
        .frame(maxWidth: 560)
    }

    private func row(_ f: Finding) -> some View {
        let (icon, note, color) = status(f)
        return HStack(spacing: 12) {
            ZStack {
                if model.current == f.number { Spinner(size: 13) } else { Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundStyle(color) }
            }
            .frame(width: 16)
            Text(f.title).font(Typo.body(12.5, .medium)).lineLimit(1)
                .foregroundStyle(model.outcomes[f.number] == nil && model.current != f.number ? Palette.dim : Palette.bone)
            Spacer(minLength: 8)
            Text(note).font(Typo.mono(11)).foregroundStyle(color).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func status(_ f: Finding) -> (String, String, Color) {
        switch model.outcomes[f.number] {
        case nil: return model.current == f.number ? ("", "removing…", Palette.gold) : ("circle.dotted", bytes(f.bytes), Palette.dim)
        case .deleted(let b)?, .ranCommand(let b)?: return ("checkmark", "freed \(bytes(b))", Palette.emerald)
        case .trashed(let b)?: return ("trash", "\(bytes(b)) to Trash", Palette.emerald)
        case .wouldRemove?: return ("eye", "checked", Palette.mute)
        case .skipped(let why)?: return ("arrow.uturn.right", "skipped: \(why)", Palette.gold)
        case .failed(let why)?: return ("xmark", "failed: \(why)", Palette.coral)
        }
    }

    private var doneActions: some View {
        HStack(spacing: 12) {
            Button { model.finishCleaning() } label: { Label("Back to overview", systemImage: "arrow.left") }
                .buttonStyle(PrimaryButtonStyle(large: true)).keyboardShortcut(.defaultAction)
            if model.movedToTrash > 0 {
                Button("Open Trash") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")) }
                    .buttonStyle(GhostButtonStyle())
            }
        }
    }
}

// MARK: - Space explained

struct InsightsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Scrollable {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Space explained").font(Typo.display(34, .bold))
                    Text("Where your gigabytes actually are, including what Finder never shows you.")
                        .font(Typo.body(13)).foregroundStyle(Palette.mute)
                }
                if model.scannedAt == nil {
                    EmptyState(model: model).frame(height: 400)
                } else {
                    found
                    HStack(alignment: .top, spacing: 18) {
                        hiddenPanel
                        foldersPanel
                    }
                }
            }
            .padding(.horizontal, 32).padding(.vertical, 34)
        }
    }

    private var found: some View {
        Panel {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("WHAT UNLOAD FOUND, BY KIND").font(Typo.mono(10.5, .medium)).tracking(1.2).foregroundStyle(Palette.dim)
                    Spacer()
                    Text(bytes(model.safeBytes + model.reviewBytes)).font(Typo.display(22, .bold))
                }
                KindBar(parts: model.kindsPresent.map { ($0, model.bytes(of: $0)) }, height: 14)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], alignment: .leading, spacing: 12) {
                    ForEach(model.kindsPresent) { kind in
                        HStack(spacing: 10) {
                            Image(systemName: kind.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(kind.color).frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.name).font(Typo.body(12.5, .semibold))
                                let count = model.findings.filter { $0.kind == kind }.count
                                Text("\(count) item\(count == 1 ? "" : "s")").font(Typo.mono(10)).foregroundStyle(Palette.dim)
                            }
                            Spacer()
                            Text(bytes(model.bytes(of: kind))).font(Typo.mono(12, .medium)).foregroundStyle(kind.color)
                        }
                    }
                }
            }
        }
    }

    private var hiddenPanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 16) {
                Text("HIDDEN IN “SYSTEM DATA”").font(Typo.mono(10.5, .medium)).tracking(1.2).foregroundStyle(Palette.dim)
                if model.hidden.isEmpty {
                    Text("Nothing unusual is hiding.").font(Typo.body(13)).foregroundStyle(Palette.mute)
                }
                ForEach(Array(model.hidden.enumerated()), id: \.offset) { _, h in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(h.title).font(Typo.body(13.5, .semibold))
                            Spacer()
                            Text(h.bytes.map(bytes) ?? "varies").font(Typo.mono(12.5, .medium)).foregroundStyle(Palette.sky)
                        }
                        Text(h.explanation).font(Typo.body(12)).foregroundStyle(Palette.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var foldersPanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("BIGGEST FOLDERS IN YOUR HOME").font(Typo.mono(10.5, .medium)).tracking(1.2).foregroundStyle(Palette.dim)
                    Spacer()
                    if model.foldersLoading { Spinner(size: 11) }
                }
                if model.folders.isEmpty && model.foldersLoading {
                    Text("Measuring… this takes up to a minute.").font(Typo.body(12.5)).foregroundStyle(Palette.dim)
                }
                let top = Double(model.folders.first?.bytes ?? 1)
                ForEach(model.folders, id: \.path) { f in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(shortPath(f.path)).font(Typo.mono(11.5)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(bytes(f.bytes)).font(Typo.mono(11.5, .medium)).foregroundStyle(Palette.mute)
                        }
                        GeometryReader { geo in
                            Capsule().fill(LinearGradient(colors: [Palette.bronze, Palette.gold], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(4, geo.size.width * Double(f.bytes) / top))
                        }
                        .frame(height: 4)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.path)]) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
