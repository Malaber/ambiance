import AmbianceCore
import SwiftUI

@main
struct AmbianceApp: App {
    var body: some Scene {
        #if os(macOS)
        Window("Ambiance", id: "gallery") {
            Root().frame(minWidth: 480, minHeight: 360)
        }
        .defaultSize(width: 1120, height: 720)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        #else
        WindowGroup { Root() }
        #endif
    }
}

struct Root: View {
    @State private var session = PlaybackSession()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Gallery(session: session)
                .disabled(session.isFullScreen)
                .accessibilityHidden(session.isFullScreen)
            if let scene = session.scene {
                Player(session: session, scene: scene)
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: session.store.preferences) { session.applyPreferences() }
        .onChange(of: session.store.preferences.shuffleEnabled) { session.updateShuffle() }
        .onChange(of: session.store.preferences.shuffleInterval) { session.updateShuffle() }
        .task(id: phase) {
            if phase == .active { await session.store.reconcile() }
            if phase == .background { session.pause() }
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in session.pause() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in session.pause() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if (note.object as? NSWindow)?.title == "Ambiance" { session.close() }
        }
        #else
        .persistentSystemOverlays(session.isFullScreen ? .hidden : .automatic)
        #endif
    }
}

struct Poster: View {
    let scene: AmbienceScene
    var body: some View {
        GeometryReader { geo in
            if let url = Bundle.main.url(forResource: scene.poster, withExtension: nil),
               let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
            } else {
                ZStack {
                    LinearGradient(colors: [artwork.color.opacity(0.55), .black],
                                   startPoint: .topTrailing, endPoint: .bottomLeading)
                    Image(systemName: artwork.symbol)
                        .font(.system(size: min(geo.size.width, geo.size.height) * 0.3, weight: .thin))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
        }
    }

    private var artwork: (symbol: String, color: Color) {
        switch scene.category {
        case "rain": ("cloud.rain", .blue)
        case "water", "ocean": ("water.waves", .teal)
        case "forest": ("leaf", .green)
        case "fire": ("flame", .orange)
        default: ("moon.stars", .indigo)
        }
    }
}
