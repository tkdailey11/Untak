import AppKit
import SwiftData
import SwiftUI

/// Floating capture box for the global hotkey. SwiftUI can't open a `MenuBarExtra` from code.
final class QuickCapturePanel: NSPanel {
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
        // Non-activating: takes keyboard input without pulling the main window over the current app.
        super.init(contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }

    func toggle() {
        if isVisible {
            close()
            return
        }
        // Fresh view each time, so the field starts empty and focused.
        contentViewController = NSHostingController(rootView: MenuBarCapture().modelContainer(container))
        center()
        makeKeyAndOrderFront(nil)
    }

    /// Escape.
    override func cancelOperation(_ sender: Any?) {
        close()
    }

    /// Clicking elsewhere dismisses it.
    override func resignKey() {
        super.resignKey()
        close()
    }
}
