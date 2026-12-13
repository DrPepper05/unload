import SwiftUI
import UnloadCore

struct CleanupView: View {
    @Bindable var model: AppModel

    var body: some View {
        if model.findings.isEmpty {
            EmptyState(model: model)
        } else {
            VStack(spacing: 0) {
                header.padding(.horizontal, 36).padding(.top, 40).padding(.bottom, 22)
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 14) {
                        StorageMap(model: model)
                        legend
                    }
                    Inspector(model: model).frame(width: 340)
                }
                .padding(.horizontal, 36)
                Hairline().padding(.top, 20)
                ActionBar(model: model).padding(.horizontal, 36).padding(.vertical, 18)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cleanup").font(Typo.display(34, .bold)).tracking(-0.6)
                Text("Each tile is something on your disk, sized by its gigabytes. Click to choose; nothing is chosen for you.")
                    .font(Typo.body(13.5)).foregroundStyle(Palette.mute)
            }
            Spacer(minLength: 20)
            HStack(spacing: 18) {
                if !model.selected.isEmpty {
                    Button("Clear") { model.clearSelection() }.buttonStyle(QuietButtonStyle())
                        .transition(.opacity)
                }
                Button("Select recommended") { model.selectRecommended() }.buttonStyle(SecondaryButtonStyle())
            }
            .animation(Motion.state, value: model.selected.isEmpty)
        }
    }

    /// The map's own legend: as many categories as fit on one line, biggest first.
    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([8, 6, 5, 4, 3, 2], id: \.self) { n in legendRow(Array(model.kindsPresent.prefix(n))) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendRow(_ kinds: [Kind]) -> some View {
        HStack(spacing: 18) {
            ForEach(kinds) { kind in
                HStack(spacing: 7) {
                    KindSwatch(kind: kind)
                    Text(kind.name).font(Typo.body(12, .medium)).foregroundStyle(Palette.mute)
                    Text(bytes(model.bytes(of: kind))).font(Typo.mono(11)).foregroundStyle(Palette.dim)
                }
                .fixedSize()
            }
        }
        .padding(.leading, 2)
        .frame(height: 18)
    }
}

/// One panel: the focused item on top, the full list below. One container level, divided by a hairline.
struct Inspector: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let f = model.focused.flatMap(model.finding) {
                detail(f)
                    .padding(20)
                    .id(f.number)
                    .transition(.opacity)
                Hairline()
            }
            Scrollable {
                LazyVStack(alignment: .leading, spacing: 0) {
                    group(.safe, "Recommended", "rebuilds itself")
                    group(.review, "Worth a look", "goes to the Trash")
                }
                .padding(.vertical, 8)
            }
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Palette.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(Motion.micro, value: model.focused)
    }

    @ViewBuilder
    private func group(_ risk: Risk, _ title: String, _ note: String) -> some View {
        let items = model.findings.filter { $0.risk == risk }
        if !items.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Eyebrow(text: title)
                Text(note).font(Typo.body(11.5)).foregroundStyle(Palette.dim).lineLimit(1)
                Spacer()
                Text(bytes(items.reduce(0) { $0 + $1.bytes })).font(Typo.mono(11)).foregroundStyle(Palette.dim)
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 6)
            ForEach(items) { f in Row(finding: f, model: model) }
        }
    }

    private func detail(_ f: Finding) -> some View {
        let blocked = model.blockers[f.number]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Eyebrow(text: f.kind.name)
                Spacer()
                Text(f.risk == .safe ? "Recommended" : "Your call").font(Typo.mono(11)).foregroundStyle(Palette.mute)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(f.title).font(Typo.body(18, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(bytes(f.bytes)).font(Typo.mono(15, .medium))
            }
            Text(f.detail).font(Typo.body(13)).foregroundStyle(Palette.mute).lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true).lineLimit(4)
            VStack(alignment: .leading, spacing: 5) {
                fact("arrow.uturn.backward", action(f))
                if let path = f.paths.first { fact("folder", shortPath(path) + (f.paths.count > 1 ? "  +\(f.paths.count - 1)" : "")) }
            }
            .padding(.top, 2)
            if let why = blocked {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.system(size: 11))
                    Text(why.prefix(1).uppercased() + why.dropFirst()).font(Typo.body(13, .semibold))
                    Spacer()
                    if !f.needsAdmin && !(f.quitFirst + f.blockedBy).isEmpty {
                        Button("Quit \((f.quitFirst + f.blockedBy)[0])") { model.quitApps(for: f) }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(.top, 4)
            } else if !f.paths.isEmpty {
                Button { model.reveal(f) } label: { Label("Show in Finder", systemImage: "arrow.up.forward.app") }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 10.5)).foregroundStyle(Palette.dim).frame(width: 14)
            Text(text).font(Typo.mono(11.5)).foregroundStyle(Palette.dim).lineLimit(1).truncationMode(.middle)
        }
    }

    private func action(_ f: Finding) -> String {
        switch f.removal {
        case .delete: "Deleted · rebuilds itself when needed"
        case .deleteContents: "Emptied · the folder stays"
        case .trash: "Moved to the Trash · you can put it back"
        case .command: "Removed with Xcode's own tool"
        }
    }
}

func shortPath(_ path: String) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
}

/// A list row: the same item as its tile on the map, and as its line in the review and while cleaning.
struct Row: View {
    let finding: Finding
    @Bindable var model: AppModel
    @State private var hover = false

    var body: some View {
        let on = model.selected.contains(finding.number)
        let blocked = model.blockers[finding.number] != nil
        let focused = model.focused == finding.number
        HStack(spacing: 12) {
            Check(on: on, blocked: blocked)
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title).font(Typo.body(13, .medium)).lineLimit(1)
                    .foregroundStyle(blocked ? Palette.mute : Palette.bone)
                Text(subtitle(blocked)).font(Typo.mono(11)).foregroundStyle(Palette.dim).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(bytes(finding.bytes)).font(Typo.mono(12)).foregroundStyle(on ? Palette.gold : Palette.mute)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Palette.bone.opacity(focused ? 0.06 : (hover ? 0.035 : 0))))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { hover = $0; if $0 { model.focused = finding.number } }
        .onTapGesture { model.toggle(finding.number) }
        .animation(Motion.micro, value: hover)
    }

    private func subtitle(_ blocked: Bool) -> String {
        if blocked { return finding.needsAdmin ? "needs your admin password" : (model.blockers[finding.number] ?? "") }
        return finding.kind.name + (finding.removal == .trash ? " · to Trash" : "")
    }
}

struct ActionBar: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            if let c = model.capacity {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Eyebrow(text: "Free space")
                        Text(bytes(c.available)).font(Typo.mono(13)).foregroundStyle(Palette.mute)
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.dim)
                        RollingBytes(value: Double(c.available + model.selectedFreedNow), font: Typo.mono(15, .medium),
                                     color: model.selectedFreedNow == 0 ? Palette.mute : Palette.gold)
                        if model.selectedToTrash > 0 {
                            Text("+\(bytes(model.selectedToTrash)) after emptying the Trash").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                                .lineLimit(1).layoutPriority(-1)
                        }
                    }
                    FreeBar(capacity: c, freeing: model.selectedFreedNow, trashing: model.selectedToTrash)
                }
            }
            Spacer(minLength: 10)
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(model.selected.count) chosen").font(Typo.body(12, .medium)).foregroundStyle(Palette.mute)
                    .contentTransition(.numericText())
                RollingBytes(value: Double(model.selectedBytes), font: Typo.body(21, .bold))
            }
            Button { model.showReview = true } label: { Text("Review & unload") }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .disabled(model.selected.isEmpty)
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// Used space, with the part you're about to free in gold.
struct FreeBar: View {
    let capacity: Capacity
    let freeing: Int64
    let trashing: Int64
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, total = CGFloat(max(1, capacity.total))
            let used = CGFloat(capacity.total - capacity.available) / total * w
            let free = CGFloat(freeing) / total * w
            let trash = CGFloat(trashing) / total * w
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.bone.opacity(0.07))
                Capsule().fill(Palette.used).frame(width: used)
                Rectangle().fill(Palette.gold).frame(width: max(0, free)).offset(x: used - free - trash)
                Rectangle().fill(Palette.gold.opacity(0.4)).frame(width: max(0, trash)).offset(x: used - trash)
            }
            .clipShape(Capsule())
            .animation(Motion.data, value: freeing)
            .animation(Motion.data, value: trashing)
        }
        .frame(maxWidth: 380).frame(height: 5)
    }
}

struct EmptyState: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(spacing: 16) {
            LogoMark(size: 48)
            Text(model.phase == .scanning ? "Still looking…" : (model.scannedAt == nil ? "Nothing scanned yet" : "Nothing big left to remove"))
                .font(Typo.display(30, .bold)).tracking(-0.5).padding(.top, 6)
            Text(model.scannedAt == nil ? "Run a scan first. It only reads; nothing changes." : "Your disk is in good shape.")
                .font(Typo.body(14)).foregroundStyle(Palette.mute)
            if model.phase != .scanning {
                Button(model.scannedAt == nil ? "Scan my Mac" : "Scan again") { model.scan() }
                    .buttonStyle(PrimaryButtonStyle(large: true)).padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
