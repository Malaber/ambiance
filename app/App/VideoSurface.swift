import AVFoundation
import SwiftUI

#if os(macOS)
struct VideoSurface: NSViewRepresentable {
    let layers: [AVPlayerLayer]

    final class Surface: NSView {
        // Video is decorative. Let the SwiftUI controls and gallery receive mouse events.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.sublayers?.forEach { $0.frame = bounds }
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.wantsLayer = true
        layers.forEach { view.layer?.addSublayer($0) }
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {}
}
#else
struct VideoSurface: UIViewRepresentable {
    let layers: [AVPlayerLayer]

    final class Surface: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.sublayers?.forEach { $0.frame = bounds }
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        layers.forEach { view.layer.addSublayer($0) }
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}
#endif
