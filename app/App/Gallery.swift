import AmbianceCore
import SwiftUI

struct Gallery: View {
    enum Filter: String, CaseIterable {
        case all = "All", favorites = "Favorites", downloads = "Downloads"
    }
    let session: PlaybackSession
    private var store: LibraryStore { session.store }
    @State private var filter = Filter.all
    @State private var removing: AmbienceScene?
    @FocusState private var focused: String?
    #if os(tvOS)
    private let width = 560.0
    private let spacing = 52.0
    #else
    private let width = 340.0
    private let spacing = 24.0
    #endif

    private var filtered: [AmbienceScene] {
        store.scenes.filter { scene in
            let state = store.state(scene)
            switch filter {
            case .all: return true
            case .favorites: return store.preferences.favorites.contains(scene.id)
            case .downloads: return scene.pack != nil && (state.local != .absent || state.transfer != .idle)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                HStack {
                    Label("Ambiance", systemImage: "moon.stars.fill")
                        .font(.largeTitle.bold()).foregroundStyle(.white, .mint)
                    Spacer()
                    Button {
                        store.preferences.keepAwake.toggle()
                    } label: {
                        Label("Keep screen awake", systemImage: store.preferences.keepAwake ? "sun.max.fill" : "moon")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityValue(store.preferences.keepAwake ? Text("On") : Text("Off"))
                    .accessibilityIdentifier("awake")
                    #if !os(tvOS)
                    .help("Keep screen awake")
                    #endif
                }
                Picker("Scenes", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { value in
                        Text(LocalizedStringKey(value.rawValue)).tag(value)
                    }
                }
                .pickerStyle(.segmented).frame(maxWidth: width * 1.5)
                .accessibilityIdentifier("filters")
                if filtered.isEmpty {
                    ContentUnavailableView {
                        Label(filter == .favorites ? "No favorites yet" : "No downloads", systemImage: filter == .favorites ? "heart" : "arrow.down.circle")
                    } description: {
                        Text(filter == .favorites ? "Choose a heart to save a scene." : "Choose a scene in All to download it.")
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: spacing)], alignment: .leading, spacing: spacing) {
                    ForEach(filtered) { scene in
                        card(scene)
                    }
                }
                .padding(.vertical, spacing / 2)
            }
            .padding(spacing)
        }
        .background(LinearGradient(colors: [Color(red: 0.075, green: 0.13, blue: 0.19), .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        .confirmationDialog("Remove download?", isPresented: Binding(get: { removing != nil }, set: {
            if !$0 { removing = nil }
        }), presenting: removing) { scene in
            Button("Remove", role: .destructive) { store.request(scene, removal: true) }
        }
        .onChange(of: session.isFullScreen) {
            if !session.isFullScreen { focused = session.scene?.id }
        }
        .onChange(of: session.scene) { old, new in
            if new == nil { focused = old?.id }
        }
    }

    private func card(_ scene: AmbienceScene) -> some View {
        let state = store.state(scene)
        let favorite = store.preferences.favorites.contains(scene.id)
        let action = state.playable ? "Play" : "Download"
        let size = ByteCountFormatter.string(fromByteCount: scene.bytes, countStyle: .file)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                if state.playable { session.open(scene) }
                else { store.request(scene) }
            } label: {
                Poster(scene: scene).aspectRatio(16/9, contentMode: .fit)
                    .overlay(alignment: .bottomLeading) {
                        Label(LocalizedStringKey(action), systemImage: state.playable ? "play.fill" : "arrow.down.circle.fill")
                            .font(.headline).padding(.horizontal).padding(.vertical, 9)
                            .foregroundStyle(.white).background(.black.opacity(0.7), in: Capsule())
                            .padding()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            #if os(tvOS)
            .buttonStyle(.card)
            #else
            .buttonStyle(.plain)
            #endif
            .focused($focused, equals: scene.id)
            .disabled(!state.playable && (state.transfer.busy || state.local == .unreadable || scene.pack == nil))
            .accessibilityLabel(Text(verbatim: NSLocalizedString(action, comment: "") + " " + NSLocalizedString(scene.title, comment: "")))
            .accessibilityValue(state.playable ? "" : size)
            .accessibilityIdentifier("scene.\(scene.id)")
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(scene.title)).font(.title2.bold())
                    Text(LocalizedStringKey(scene.detail)).foregroundStyle(.secondary)
                    if let credits = scene.credits {
                        Text(credits).font(.footnote).foregroundStyle(.secondary)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { store.preferences.toggleFavorite(scene.id) } label: {
                    Label(favorite ? "Remove favorite" : "Favorite", systemImage: favorite ? "heart.fill" : "heart")
                        .labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("favorite.\(scene.id)")
            }
            if scene.pack != nil {
                HStack {
                    if state.playable { Label("Downloaded", systemImage: "checkmark.circle") }
                    Text(size)
                    Spacer()
                    if store.canCancel(scene) { Button("Cancel") { store.cancel(scene) } }
                    if state.removable && (filter == .downloads || state.local == .unreadable) {
                        Button("Remove", role: .destructive) { removing = scene }
                            .accessibilityIdentifier("remove.\(scene.id)")
                    }
                }.font(.callout)
            } else {
                Label("Included", systemImage: "checkmark.circle").font(.callout)
            }
            if state.local == .unreadable { Text("File unreadable. Remove and download again.") }
            switch state.transfer {
            case .idle: EmptyView()
            case .downloading(let value): ProgressView(value: value)
            case .queued: Text("Waiting for download")
            case .paused: Text("Download paused")
            case .removing: Text("Removing…")
            case .failed(let reason): Text(reason).foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
        }
    }
}
