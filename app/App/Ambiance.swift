import AmbianceCore
import SwiftUI

@main
struct AmbianceApp: App {
    var body: some Scene {
        #if os(macOS)
        Window("Ambiance", id: "gallery") {
            Root().frame(minWidth: 480, minHeight: 360)
        }.defaultSize(width: 1120, height: 720)
        #else
        WindowGroup { Root() }
        #endif
    }
}

struct Root: View {
    @State private var session = PlaybackSession()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Gallery(session: session)
                .disabled(session.scene != nil)
                .accessibilityHidden(session.scene != nil)
            if let scene = session.scene { Player(session: session, scene: scene) }
        }
        .preferredColorScheme(.dark)
        .onChange(of: session.store.preferences) { session.applyPreferences() }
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
        .persistentSystemOverlays(session.scene == nil ? .automatic : .hidden)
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
            }
        }
    }
}
