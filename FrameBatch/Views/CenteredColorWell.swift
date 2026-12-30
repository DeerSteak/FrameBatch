import AppKit
import SwiftUI

/// A native color well that opens the shared macOS color panel on its own window's display.
struct CenteredColorWell: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let color: BackgroundColor
    let onChange: (NSColor) -> Void

    init(color: BackgroundColor, onChange: @escaping (NSColor) -> Void) {
        self.color = color
        self.onChange = onChange
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> Well {
        let well = Well()
        well.colorWellStyle = .minimal
        well.supportsAlpha = false
        well.target = context.coordinator
        well.action = #selector(Coordinator.colorChanged(_:))
        well.pulldownTarget = well
        well.pulldownAction = #selector(Well.showColorPanel(_:))
        well.setAccessibilityLabel("Background color")
        return well
    }

    func updateNSView(_ well: Well, context: Context) {
        context.coordinator.onChange = onChange
        well.isEnabled = isEnabled
        if !isEnabled && well.isActive { well.deactivate() }
        let selected = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        if well.color != selected { well.color = selected }
    }

    final class Coordinator: NSObject {
        var onChange: (NSColor) -> Void

        init(onChange: @escaping (NSColor) -> Void) {
            self.onChange = onChange
        }

        @objc func colorChanged(_ sender: NSColorWell) {
            onChange(sender.color)
        }
    }

    final class Well: NSColorWell {
        @objc func showColorPanel(_ sender: Any?) {
            activate(true)
        }

        override func activate(_ exclusive: Bool) {
            guard isEnabled else { return }
            let panel = NSColorPanel.shared
            let needsPosition = !isActive || !panel.isVisible
            let screen = window?.screen
            super.activate(exclusive)
            panel.showsAlpha = false
            if needsPosition, let screen {
                let visibleFrame = screen.visibleFrame
                let size = panel.frame.size
                panel.setFrameOrigin(NSPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.midY - size.height / 2
                ))
            }
            panel.makeKeyAndOrderFront(nil)
        }
    }
}
