import AppKit
import SwiftUI

enum ColorPanelPlacement {
    static func origin(anchor: NSRect, panel: NSSize, visible: NSRect) -> NSPoint {
        let below = anchor.minY - panel.height - 8
        let y = below >= visible.minY ? below : anchor.maxY + 8
        return NSPoint(x: min(max(visible.minX, anchor.maxX - panel.width), max(visible.minX, visible.maxX - panel.width)),
                       y: min(max(visible.minY, y), max(visible.minY, visible.maxY - panel.height)))
    }
}

final class AnchoredColorWell: NSColorWell {
    override func mouseDown(with event: NSEvent) {
        togglePanel()
    }

    override func performClick(_ sender: Any?) {
        togglePanel()
    }

    private func togglePanel() {
        let panel = NSColorPanel.shared
        if isActive && panel.isVisible {
            deactivate()
            panel.orderOut(nil)
        } else {
            activate(true)
        }
    }

    override func activate(_ exclusive: Bool) {
        NSColorPanel.shared.showsAlpha = false
        super.activate(exclusive)
        guard let window, let screen = window.screen else { return }
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        let anchor = window.convertToScreen(convert(bounds, to: nil))
        panel.setFrameOrigin(ColorPanelPlacement.origin(anchor: anchor, panel: panel.frame.size,
                                                       visible: screen.visibleFrame))
    }
}

struct AnchoredColorPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: Color

    init(_ title: LocalizedStringKey, selection: Binding<Color>) {
        self.title = title
        _selection = selection
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            ColorWell(selection: $selection)
                .frame(width: 44, height: 24)
                .accessibilityLabel(Text(title))
        }
    }

    private struct ColorWell: NSViewRepresentable {
        @Binding var selection: Color

        func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

        func makeNSView(context: Context) -> AnchoredColorWell {
            let well = AnchoredColorWell()
            well.target = context.coordinator
            well.action = #selector(Coordinator.changed(_:))
            well.color = NSColor(selection)
            return well
        }

        func updateNSView(_ well: AnchoredColorWell, context: Context) {
            context.coordinator.selection = $selection
            let color = NSColor(selection)
            if well.color != color { well.color = color }
        }

        final class Coordinator: NSObject {
            var selection: Binding<Color>
            init(selection: Binding<Color>) { self.selection = selection }
            @objc func changed(_ sender: NSColorWell) { selection.wrappedValue = Color(nsColor: sender.color) }
        }
    }
}
