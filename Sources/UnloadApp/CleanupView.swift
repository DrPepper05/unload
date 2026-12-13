import SwiftUI
import UnloadCore

struct CleanupView: View {
    @Bindable var model: AppModel

    var body: some View {
        if model.findings.isEmpty {
            EmptyState(model: model)
        } else {
            VStack(spacing: 0) {
                header.padding(.horizontal, 32).padding(.top, 34).padding(.bottom, 18)
                HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 12) {
                        StorageMap(model: model)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.panel.opacity(0.7)))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line, lineWidth: 1))
                        legend
                    }
                    Inspector(model: model).frame(width: 350)
                }
                .padding(.horizontal, 32)
                ActionBar(model: model).padding(.horizontal, 32).padding(.vertical, 20)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Cleanup").font(Typo.display(34, .bold))
                Text("Every tile is something on your disk, sized by its gigabytes. Click to choose. Nothing is chosen for you.")
                    .font(Typo.body(13)).foregroundStyle(Palette.mute)
            }
            Spacer(minLength: 20)
            HStack(spacing: 8) {
                Button { model.selectRecommended() } label: { Label("Select recommended", systemImage: "checkmark.circle") }
                    .buttonStyle(GhostButtonStyle())
                if !model.selected.isEmpty {
                    Button("Clear") { model.clearSelection() }.buttonStyle(GhostButtonStyle())
                }
            }
        }
    }

    /// As many categories as fit on one line, biggest first.
    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([8, 6, 5, 4, 3, 2], id: \.self) { n in legendRow(Array(model.kindsPresent.prefix(n))) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendRow(_ kinds: [Kind]) -> some View {
        HStack(spacing: 16) {
            ForEach(kinds) { kind in
                HStack(spacing: 6) {
                    KindDot(kind: kind)
                    Text(kind.name).font(Typo.body(11.5, .medium)).foregroundStyle(Palette.mute)
                    Text(bytes(model.bytes(of: kind))).font(Typo.mono(11)).foregroundStyle(Palette.dim)
                }
                .fixedSize()
            }
        }
        .frame(height: 18)
    }
}

struct Inspector: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            if let f = model.focused.flatMap(model.finding) { detail(f) }
            Panel(padding: 0) {
                Scrollable {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                        group(.safe, "Recommended", "Rebuilds itself when needed")
                        group(.review, "Worth a look", "Your call · goes to the Trash")
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ risk: Risk, _ title: String, _ note: String) -> some View {
        let items = model.findings.filter { $0.risk == risk }
        if !items.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased()).font(Typo.mono(10.5, .medium)).tracking(1.2).foregroundStyle(risk == .safe ? Palette.gold : Palette.lilac)
                Text(note).font(Typo.body(10.5)).foregroundStyle(Palette.dim).lineLimit(1)
                Spacer()
                Text(bytes(items.reduce(0) { $0 + $1.bytes })).font(Typo.mono(10.5)).foregroundStyle(Palette.dim)
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
            ForEach(items) { f in Row(finding: f, model: model) }
        }
    }

    private func detail(_ f: Finding) -> some View {
        let blocked = model.blockers[f.number]
        return Panel(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: f.kind.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(f.kind.color)
                    Text(f.kind.name.uppercased()).font(Typo.mono(10, .medium)).tracking(1.2).foregroundStyle(f.kind.color)
                    Spacer()
                    Text(f.risk == .safe ? "RECOMMENDED" : "YOUR CALL").font(Typo.mono(9.5, .medium)).tracking(1)
                        .foregroundStyle(f.risk == .safe ? Palette.gold : Palette.lilac)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().stroke((f.risk == .safe ? Palette.gold : Palette.lilac).opacity(0.4), lineWidth: 1))
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(f.title).font(Typo.display(19, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(bytes(f.bytes)).font(Typo.mono(15, .medium)).foregroundStyle(f.kind.color)
                }
                Text(f.detail).font(Typo.body(12.5)).foregroundStyle(Palette.mute).lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true).lineLimit(4)
                VStack(alignment: .leading, spacing: 6) {
                    fact("arrow.uturn.backward.circle", action(f))
                    if let path = f.paths.first { fact("folder", shortPath(path) + (f.paths.count > 1 ? "  +\(f.paths.count - 1)" : "")) }
                }
                if let why = blocked {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Palette.gold)
                        Text(why.prefix(1).uppercased() + why.dropFirst()).font(Typo.body(12, .medium)).foregroundStyle(Palette.bone)
                        Spacer()
                        if !f.needsAdmin && !(f.quitFirst + f.blockedBy).isEmpty {
                            Button("Quit app") { model.quitApps(for: f) }.buttonStyle(GhostButtonStyle())
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Palette.gold.opacity(0.08)))
                } else if !f.paths.isEmpty {
                    Button { model.reveal(f) } label: { Label("Show in Finder", systemImage: "magnifyingglass") }
                        .buttonStyle(GhostButtonStyle())
                }
            }
        }
        .id(f.number)
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Palette.dim).frame(width: 14)
            Text(text).font(Typo.mono(11)).foregroundStyle(Palette.mute).lineLimit(1).truncationMode(.middle)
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

struct Row: View {
    let finding: Finding
    @Bindable var model: AppModel
    @State private var hover = false

    var body: some View {
        let on = model.selected.contains(finding.number)
        let blocked = model.blockers[finding.number] != nil
        HStack(spacing: 11) {
            Check(on: on, blocked: blocked)
            RoundedRectangle(cornerRadius: 2).fill(finding.kind.color).frame(width: 3, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(finding.title).font(Typo.body(12.5, on ? .semibold : .medium)).lineLimit(1)
                    .foregroundStyle(blocked ? Palette.dim : Palette.bone)
                Text(subtitle(blocked)).font(Typo.mono(10)).foregroundStyle(blocked ? Palette.gold.opacity(0.8) : Palette.dim).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(bytes(finding.bytes)).font(Typo.mono(11.5, on ? .medium : .regular)).foregroundStyle(on ? Palette.gold : Palette.mute)
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(model.focused == finding.number || hover ? Palette.bone.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hover = $0; if $0 { model.focused = finding.number } }
        .onTapGesture { model.toggle(finding.number) }
    }

    private func subtitle(_ blocked: Bool) -> String {
        if blocked { return finding.needsAdmin ? "needs admin password" : (model.blockers[finding.number] ?? "") }
        return finding.kind.name + (finding.removal == .trash ? " · to Trash" : "")
    }
}

struct ActionBar: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 24) {
            if let c = model.capacity {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("FREE SPACE").font(Typo.mono(10, .medium)).tracking(1.2).foregroundStyle(Palette.dim)
                        Text(bytes(c.available)).font(Typo.mono(13)).foregroundStyle(Palette.mute)
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.dim)
                        Text(bytes(c.available + model.selectedFreedNow)).font(Typo.mono(15, .medium)).foregroundStyle(Palette.gold)
                            .contentTransition(.numericText())
                        if model.selectedToTrash > 0 {
                            Text("+\(bytes(model.selectedToTrash)) after emptying the Trash").font(Typo.mono(10.5)).foregroundStyle(Palette.dim)
                                .lineLimit(1).layoutPriority(-1)
                        }
                    }
                    FreeBar(capacity: c, freeing: model.selectedFreedNow, trashing: model.selectedToTrash)
                }
            }
            Spacer(minLength: 10)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(model.selected.count) selected").font(Typo.body(12, .medium)).foregroundStyle(Palette.mute)
                    .contentTransition(.numericText())
                Text(bytes(model.selectedBytes)).font(Typo.display(20, .bold)).contentTransition(.numericText())
            }
            Button { model.showReview = true } label: { Label("Review & unload", systemImage: "arrow.down.to.line") }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .disabled(model.selected.isEmpty)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Palette.line, lineWidth: 1))
        .animation(.snappy, value: model.selected)
    }
}

/// Used space, with the part you're about to free shown in gold stripes.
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
                Capsule().fill(Palette.bone.opacity(0.22)).frame(width: used)
                Rectangle().fill(Palette.gold).frame(width: max(0, free)).offset(x: used - free - trash)
                Rectangle().fill(Palette.gold.opacity(0.4)).frame(width: max(0, trash)).offset(x: used - trash)
            }
            .clipShape(Capsule())
        }
        .frame(maxWidth: 380).frame(height: 6)
    }
}

struct EmptyState: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(spacing: 18) {
            LogoMark(size: 56).opacity(0.8)
            Text(model.phase == .scanning ? "Still looking…" : (model.scannedAt == nil ? "Nothing scanned yet" : "Nothing big left to remove"))
                .font(Typo.display(28, .bold))
            Text(model.scannedAt == nil ? "Run a scan first. It only reads, nothing changes." : "Your disk is in good shape.")
                .font(Typo.body(14)).foregroundStyle(Palette.mute)
            if model.phase != .scanning {
                Button(model.scannedAt == nil ? "Scan my Mac" : "Scan again") { model.scan() }.buttonStyle(PrimaryButtonStyle(large: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
