import AppKit

/// A click anywhere outside the text field being edited ends the editing (§8):
/// SwiftUI leaves the field focused when the click lands on something that takes no focus.
enum ClickAway {
    @MainActor private static var monitor: Any?

    @MainActor
    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            guard let window = event.window,
                  let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
                  let field = editor.delegate as? NSView
            else { return event }
            let p = field.convert(event.locationInWindow, from: nil)
            if !field.bounds.contains(p) { window.makeFirstResponder(nil) }
            return event
        }
    }
}
