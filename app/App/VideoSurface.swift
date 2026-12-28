import AVFoundation
import SwiftUI

#if os(macOS)
struct VideoSurface: NSViewRepresentable {
    let layer: AVPlayerLayer
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer = layer
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
#else
struct VideoSurface: UIViewRepresentable {
    let layer: AVPlayerLayer
    final class Surface: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.sublayers?.first?.frame = bounds
            CATransaction.commit()
        }
    }
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.layer.addSublayer(layer)
        return view
    }
    func updateUIView(_ view: Surface, context: Context) {}
}
#endif
