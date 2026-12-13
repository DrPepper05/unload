import AppKit
import SwiftUI
import UnloadCore

@main
enum Entry {
    @MainActor static func main() {
        Fonts.register()
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Snapshots.render(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if let i = args.firstIndex(of: "--icon"), i + 1 < args.count {
            Snapshots.icon(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        UnloadApplication.main()
    }
}

struct UnloadApplication: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Unload", id: "main") {
            RootView(model: model)
                .frame(minWidth: 1120, minHeight: 740)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Scan Again") { model.scan() }.keyboardShortcut("r")
            }
            CommandGroup(after: .appInfo) {
                Button("Replay Intro") { model.playIntro() }
                    .disabled(model.phase == .scanning || model.phase == .cleaning)
            }
            CommandGroup(replacing: .appInfo) {
                Button("About Unload") {
                    NSApplication.shared.orderFrontStandardAboutPanel(options: [
                        .credits: NSAttributedString(string: "Free and open source, made by Maquette · maquette.ro"),
                    ])
                }
            }
            CommandGroup(replacing: .help) {
                Link("Unload on GitHub", destination: URL(string: "https://github.com/DrPepper05/unload")!)
                Link("Maquette", destination: URL(string: "https://maquette.ro")!)
            }
        }
    }
}
