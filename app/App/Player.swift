import AmbianceCore
import SwiftUI

struct Player: View {
    let session: PlaybackSession
    let scene: AmbienceScene
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var visible = true
    @State private var activity = 0
    @FocusState private var focus: String?
    private var preferences: Preferences { session.store.preferences }

    private func reveal() {
        visible = true
        activity += 1
        if focus == "surface" { focus = "toggle" }
    }

    var body: some View {
        GeometryReader { geo in
            let regions = layout(geo)
            ZStack {
                Color.black
                ZStack {
                    VideoSurface(layer: session.layer)
                    if !session.ready { Poster(scene: scene) }
                }
                .frame(width: regions.video.width, height: regions.video.height)
                .clipped().position(x: regions.video.midX, y: regions.video.midY)
                .accessibilityHidden(true)
                #if os(tvOS)
                if !visible {
                    Button(action: reveal) {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focus, equals: "surface")
                    .accessibilityLabel("Show controls")
                    .onMoveCommand { _ in reveal() }
                }
                #else
                Color.clear.contentShape(Rectangle()).onTapGesture { reveal() }
                    .accessibilityAction(named: "Show controls", reveal)
                #endif
                if visible {
                    controls
                        .frame(maxWidth: regions.controls.width)
                        .position(x: regions.controls.midX, y: regions.controls.midY)
                }
            }
        }
        .ignoresSafeArea()
        .onChange(of: session.phase) { reveal() }
        .onChange(of: voiceOver) { reveal() }
        .onChange(of: focus) { if visible { activity += 1 } }
        .task(id: activity) {
            guard visible, session.phase == .playing, !voiceOver else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            visible = false
            focus = "surface"
        }
        #if os(tvOS)
        .onPlayPauseCommand { session.toggle(); reveal() }
        .onExitCommand { session.close() }
        #elseif os(macOS)
        .onKeyPress(.space) { session.toggle(); reveal(); return .handled }
        .onExitCommand {
            if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
            } else { session.close() }
        }
        .focusable().focusEffectDisabled()
        #endif
    }

    private func layout(_ geo: GeometryProxy) -> (video: CGRect, controls: CGRect) {
        let bounds = CGRect(origin: .zero, size: geo.size)
        #if os(iOS)
        if #available(iOS 27.1, *) {
            let regions = geo.reservedRegions(kind: .division) + geo.reservedRegions(kind: .occlusion)
            for region in regions where region.isActive {
                let frame = region.frame
                if frame.width > bounds.width * 0.6 && bounds.height - frame.maxY > 115 && frame.minY > 100 {
                    return (CGRect(x: 0, y: 0, width: bounds.width, height: frame.minY),
                            CGRect(x: 0, y: frame.maxY, width: bounds.width, height: bounds.height-frame.maxY))
                }
                if frame.height > bounds.height * 0.6 && frame.minX > 220 {
                    return (bounds, CGRect(x: 0, y: 0, width: frame.minX, height: bounds.height))
                }
            }
        }
        #endif
        return (bounds, bounds)
    }

    private var controls: some View {
        VStack {
            if session.phase == .failed {
                Text("This scene couldn’t play. Retry or remove it in Downloads.")
                    .multilineTextAlignment(.center)
                Button("Retry") { session.open(scene) }
            }
            if session.phase == .preparing { ProgressView() }
            HStack(spacing: 16) {
                if session.phase == .playing || session.phase == .paused {
                    control("toggle", session.phase == .playing ? "Pause" : "Play",
                            session.phase == .playing ? "pause.fill" : "play.fill") { session.toggle() }
                    control("mute", preferences.muted ? "Unmute" : "Mute",
                            preferences.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                        session.store.preferences.muted.toggle()
                    }
                    control("fit", preferences.fill ? "Fit" : "Fill",
                            preferences.fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                        session.store.preferences.fill.toggle()
                    }
                }
                control("close", "Close", "xmark") { session.close() }
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
    }

    private func control(_ id: String, _ title: LocalizedStringKey, _ symbol: String,
                         _ action: @escaping () -> Void) -> some View {
        Button {
            reveal()
            action()
        } label: {
            Label(title, systemImage: symbol).labelStyle(.iconOnly)
                .font(.title2).frame(minWidth: 44, minHeight: 44)
        }
        #if !os(tvOS)
        .buttonStyle(.plain)
        .help(Text(title))
        #endif
        .accessibilityIdentifier("player.\(id)")
        .focused($focus, equals: id)
    }
}
