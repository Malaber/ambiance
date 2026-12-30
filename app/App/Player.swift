import AmbianceCore
import SwiftUI

struct Player: View {
    let session: PlaybackSession
    let scene: AmbienceScene
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var visible = true
    @State private var activity = 0
    @FocusState private var focus: String?
    #if os(tvOS)
    private let controlInset = 64.0
    #else
    private let controlInset = 36.0
    #endif
    private var preferences: Preferences { session.store.preferences }

    private func reveal() {
        visible = true
        activity += 1
        if focus == "surface" { focus = "toggle" }
    }

    var body: some View {
        GeometryReader { geo in
            let regions = layout(geo)
            let fullScreen = session.isFullScreen
            let previewWidth = min(geo.size.width * 0.32, 500)
            let video = fullScreen ? regions.video : CGRect(
                x: geo.size.width - previewWidth - 36,
                y: geo.size.height - previewWidth * 9 / 16 - 36,
                width: previewWidth, height: previewWidth * 9 / 16
            )
            ZStack(alignment: .topLeading) {
                ZStack {
                    Color.black
                    Poster(scene: scene).opacity(session.ready ? 0 : 1)
                    VideoSurface(layers: session.layers)
                }
                .frame(width: video.width, height: video.height)
                .clipShape(RoundedRectangle(cornerRadius: fullScreen ? 0 : 16))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .overlay {
                    if !fullScreen { expandButton }
                }
                .position(x: video.midX, y: video.midY)
                if fullScreen {
                    if visible {
                        Color.clear.frame(width: regions.controls.width, height: regions.controls.height)
                            .allowsHitTesting(false)
                            .overlay(alignment: .bottom) {
                                controls.padding(.bottom, controlInset)
                            }
                            .position(x: regions.controls.midX, y: regions.controls.midY)
                    } else {
                        #if os(tvOS)
                        Button(action: reveal) {
                            Color.clear.frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                        }
                            .buttonStyle(HiddenPlaybackButtonStyle())
                            .focused($focus, equals: "surface")
                            .focusEffectDisabled()
                            .accessibilityLabel("Show controls")
                            .accessibilityIdentifier("player.surface")
                            .onMoveCommand { _ in reveal() }
                            .defaultFocus($focus, "surface")
                            .position(x: regions.controls.midX, y: regions.controls.midY)
                        #else
                        Color.clear.contentShape(Rectangle()).onTapGesture { reveal() }
                            .accessibilityAction(named: "Show controls", reveal)
                        #endif
                    }
                }
            }
        }
        .ignoresSafeArea()
        .onChange(of: session.isFullScreen) {
            if session.isFullScreen {
                reveal()
                focus = "toggle"
            }
        }
        .onChange(of: session.phase) { reveal() }
        .onChange(of: voiceOver) { reveal() }
        .onChange(of: focus) { if visible { activity += 1 } }
        .task(id: activity) {
            #if DEBUG
            if ProcessInfo.processInfo.environment["AMBIANCE_KEEP_PLAYER_CONTROLS"] == "1" { return }
            #endif
            guard session.isFullScreen, visible, session.phase == .playing, !voiceOver else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            visible = false
            focus = "surface"
        }
        #if os(tvOS)
        .onPlayPauseCommand { session.toggle(); reveal() }
        .onExitCommand {
            if session.isFullScreen { session.close() }
        }
        .onChange(of: session.phase, initial: true) {
            if session.phase == .playing && visible { focus = "toggle" }
        }
        #elseif os(macOS)
        .onKeyPress(.space) { session.toggle(); reveal(); return .handled }
        .onExitCommand {
            if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
            } else { session.close() }
        }
        .focusable(session.isFullScreen).focusEffectDisabled()
        #endif
    }

    private var expandButton: some View {
        Button {
            session.isFullScreen = true
            reveal()
        } label: {
            Color.clear
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle())
                        .padding(7)
                }
                .contentShape(Rectangle())
        }
        #if !os(tvOS)
        .buttonStyle(.plain)
        #endif
        .accessibilityLabel("Return to player")
        .accessibilityIdentifier("player.expand")
    }

    private func layout(_ geo: GeometryProxy) -> (video: CGRect, controls: CGRect) {
        let bounds = CGRect(origin: .zero, size: geo.size)
        #if os(iOS)
        if #available(iOS 27.1, *) {
            let regions = geo.reservedRegions(kind: .division) + geo.reservedRegions(kind: .occlusion)
            for region in regions where region.isActive {
                let frame = region.frame
                if frame.width > bounds.width * 0.6 && bounds.height - frame.maxY > 115 && frame.minY > 100 {
                    return (bounds, CGRect(x: 0, y: frame.maxY,
                                           width: bounds.width, height: bounds.height-frame.maxY))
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
                    control("browse", "Browse scenes", "rectangle.inset.bottomright.filled") {
                        session.isFullScreen = false
                    }
                    control("shuffle", session.shuffle ? "Turn shuffle off" : "Turn shuffle on",
                            session.shuffle ? "shuffle.circle.fill" : "shuffle") {
                        session.toggleShuffle()
                    }
                    .accessibilityValue(session.shuffle ? Text("On") : Text("Off"))
                }
                control("close", "Close", "xmark") { session.close() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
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
        #if os(tvOS)
        .buttonStyle(.borderless)
        #else
        .buttonStyle(.plain)
        .help(Text(title))
        #endif
        .accessibilityIdentifier("player.\(id)")
        .focused($focus, equals: id)
    }
}


#if os(tvOS)
private struct HiddenPlaybackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
#endif
