import SkillCabinetKit
import SwiftUI

@main
struct SkillCabinetApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("SkillCabinet", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 960, minHeight: 580)
                .task { model.start() }
        }
        .defaultSize(width: 1320, height: 820)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Refresh") { model.refresh() }
                    .keyboardShortcut("r")
                Button("Check for Updates") { model.checkForUpdates() }
                    .keyboardShortcut("u")
            }
            CommandGroup(after: .newItem) {
                Button("Open Project…") { model.chooseProject() }
                    .keyboardShortcut("o")
                Button("Global Skills") { model.scope = .global }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }
            CommandGroup(after: .windowArrangement) {
                OpenActivityButton()
            }
        }

        Window("Activity", id: "activity") {
            ActivityView()
                .environment(model)
                .frame(minWidth: 640, minHeight: 360)
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

private struct OpenActivityButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Activity") { openWindow(id: "activity") }
            .keyboardShortcut("l", modifiers: [.command, .shift])
    }
}
