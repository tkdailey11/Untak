import AppKit
import SwiftData
import SwiftUI
import UntakCore

@main
struct UntakApp: App {
    let container: ModelContainer

    init() {
        let dir = URL.applicationSupportDirectory.appending(path: "Untak", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = ModelConfiguration(url: dir.appending(path: "Untak.store"))
        container = try! ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self, configurations: config)
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
        let context = container.mainContext
        HotKey.register {
            NSApplication.shared.activate()
            NotificationCenter.default.post(name: .showQuickCapture, object: nil)
        }
        _ = context
    }

    var body: some Scene {
        WindowGroup("Untak") {
            MainView()
        }
        .modelContainer(container)

        MenuBarExtra("Untak", systemImage: "brain") {
            MenuBarCapture()
                .modelContainer(container)
        }
        .menuBarExtraStyle(.window)
    }
}

extension Notification.Name {
    static let showQuickCapture = Notification.Name("showQuickCapture")
}
