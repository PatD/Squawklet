import AppKit
import SwiftUI

/// Scroll to zoom and arrow keys to step through planes, which SwiftUI has no handlers for on their own.
struct InputCatcher: NSViewRepresentable {
    var zoom: (Double) -> Void
    var step: (Int) -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.zoom = zoom; view.step = step }

    final class Catcher: NSView {
        var zoom: (Double) -> Void = { _ in }
        var step: (Int) -> Void = { _ in }
        private var monitor: Any?

        // Clicks go straight through to the radar.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                return self.handle(event) ? nil : event
            }
        }

        private func handle(_ event: NSEvent) -> Bool {
            if event.type == .scrollWheel {
                guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return false }
                // Trackpads report many small steps, wheels a few big ones.
                let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.006 : 0.12)
                if delta != 0 { zoom(exp(Double(delta))) }
                return true
            }
            guard !(window?.firstResponder is NSText), event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
            switch event.keyCode {
            case 123, 126: step(-1)
            case 124, 125: step(1)
            default:
                switch event.charactersIgnoringModifiers {
                case "+", "=": zoom(1.25)
                case "-": zoom(0.8)
                default: return false
                }
            }
            return true
        }
    }
}
