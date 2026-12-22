import AppKit
import SwiftData
import Testing
@testable import Untak

@MainActor
struct QuickCapturePanelTests {
    @Test func toggleShowsFocusedFieldThenHides() async throws {
        let container = try ModelContainer(for: WorkItem.self, Entry.self, Project.self, Capture.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let panel = QuickCapturePanel(container: container)

        panel.toggle()
        try await Task.sleep(for: .milliseconds(500))
        #expect(panel.isVisible)
        #expect(panel.firstResponder is NSTextView) // the text field's editor

        press("a", code: 0, in: panel)
        #expect((panel.firstResponder as? NSTextView)?.string == "a")

        press("\u{1b}", code: 53, in: panel) // Escape
        #expect(!panel.isVisible)

        // The hotkey closes it too.
        panel.toggle()
        panel.toggle()
        #expect(!panel.isVisible)
    }

    private func press(_ characters: String, code: UInt16, in window: NSWindow) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: window.windowNumber, context: nil, characters: characters,
                                     charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        window.sendEvent(event)
    }
}
