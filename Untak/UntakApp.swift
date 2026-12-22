import AppKit
import SwiftData
import SwiftUI

@main
struct UntakApp: App {
    let container: ModelContainer

    init() {
        let dir = URL.applicationSupportDirectory.appending(path: "Untak", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let testing = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let config = testing
            ? ModelConfiguration(isStoredInMemoryOnly: true)
            : ModelConfiguration(url: dir.appending(path: "Untak.store"))
        container = try! ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self, configurations: config)
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
        let panel = QuickCapturePanel(container: container)
        HotKey.register { panel.toggle() }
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
