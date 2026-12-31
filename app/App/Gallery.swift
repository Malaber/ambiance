import AmbianceCore
#if os(tvOS)
import AVFoundation
#endif
import SwiftUI

struct Gallery: View {
    enum Filter: String, CaseIterable {
        case all = "All", favorites = "Favorites", downloads = "Downloads"
    }
    let session: PlaybackSession
    private var store: LibraryStore { session.store }
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var subject: String?
    @State private var origin: String?
    @State private var settings = false
    @State private var removing: AmbienceScene?
    @FocusState private var focused: String?
    #if os(tvOS)
    @FocusState private var diagnosticsFocused: Bool
    @State private var showingDiagnostics = false
    #endif
    #if os(tvOS)
    private let width = 560.0
    private let spacing = 52.0
    #else
    private let width = 290.0
    private let spacing = 24.0
    #endif

    private var filtered: [AmbienceScene] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return store.scenes.filter { scene in
            let labels = ([scene.title, scene.detail] + (scene.subjects ?? []) + [scene.origin].compactMap { $0 })
                .map { NSLocalizedString($0, comment: "") }
            guard scene.matches(subject: subject, origin: origin, words: words, labels: labels) else { return false }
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
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Label("Ambiance", systemImage: "moon.stars.fill")
                        .font(.largeTitle.bold()).foregroundStyle(.white, .mint)
                    Spacer()
                    #if !os(tvOS)
                    settingsButton
                    #endif
                }
                #if os(tvOS)
                settingsButton
                #endif
                TextField("Search scenes", text: $query)
                    #if !os(tvOS)
                    .textFieldStyle(.roundedBorder)
                    #endif
                    .frame(maxWidth: width * 1.5)
                    .accessibilityIdentifier("gallery.search")
                HStack {
                    filterMenu("Subject", selection: $subject,
                               values: Set(store.scenes.flatMap { $0.subjects ?? [] }), id: "subject")
                    filterMenu("Origin", selection: $origin,
                               values: Set(store.scenes.compactMap(\.origin)), id: "origin")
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
                        Label("No matching scenes", systemImage: "magnifyingglass")
                    } description: {
                        if !query.isEmpty || subject != nil || origin != nil {
                            Button("Clear search and filters") {
                                query = ""
                                subject = nil
                                origin = nil
                            }
                        }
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
        #if os(tvOS)
        .defaultFocus($focused, "northern-lake")
        #endif
        .background(LinearGradient(colors: [Color(red: 0.075, green: 0.13, blue: 0.19), .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        .sheet(isPresented: $settings, onDismiss: {
            #if os(tvOS)
            focused = "settings"
            #endif
        }) { settingsPanel }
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

    private func filterMenu(_ title: String, selection: Binding<String?>, values: Set<String>,
                            id: String) -> some View {
        Menu {
            Picker(LocalizedStringKey(title), selection: selection) {
                Text("All").tag(String?.none)
                ForEach(values.sorted(by: { NSLocalizedString($0, comment: "").localizedCompare(
                    NSLocalizedString($1, comment: "")) == .orderedAscending }), id: \.self) {
                    Text(LocalizedStringKey($0)).tag(Optional($0))
                }
            }
        } label: {
            Label(LocalizedStringKey(selection.wrappedValue ?? title), systemImage: "line.3.horizontal.decrease")
        }
        .accessibilityIdentifier("gallery.\(id)")
    }

    private var settingsButton: some View {
        Button { settings = true } label: {
            Label("Settings", systemImage: "gearshape")
        }
        .focused($focused, equals: "settings")
        .accessibilityIdentifier("gallery.settings")
    }

    private var settingsPanel: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                #if os(tvOS)
                Button("Audio diagnostics") { showingDiagnostics = true }
                    .focused($diagnosticsFocused)
                    .accessibilityIdentifier("settings.audioDiagnostics")
                    .padding(.horizontal, 48)
                #endif
                settingsForm
            }
            #if os(tvOS)
            .defaultFocus($diagnosticsFocused, true)
            .navigationDestination(isPresented: $showingDiagnostics) {
                AudioDiagnostics(session: session)
            }
            #endif
            .navigationTitle("Settings")
        }
    }

    private var settingsForm: some View {
        Form {
            Section {
                Toggle("Shuffle downloaded scenes", isOn: Binding(
                    get: { session.shuffle }, set: { store.preferences.shuffleEnabled = $0 }
                ))
                .accessibilityIdentifier("settings.shuffle")
                Picker("Change scene every", selection: Binding(
                    get: { store.preferences.shuffleInterval }, set: { store.preferences.shuffleMinutes = $0 }
                )) {
                    Text("1 minute").tag(1)
                    Text("3 minutes").tag(3)
                    Text("5 minutes").tag(5)
                    Text("10 minutes").tag(10)
                }
                .accessibilityIdentifier("settings.interval")
            } footer: {
                Text("Download at least two scenes to shuffle them.")
            }
            Toggle("Keep screen awake", isOn: Binding(
                get: { store.preferences.keepAwake }, set: { store.preferences.keepAwake = $0 }
            ))
            .accessibilityIdentifier("awake")
            Picker("Video framing", selection: Binding(
                get: { store.preferences.fill }, set: { store.preferences.fill = $0 }
            )) {
                Text("Fill screen").tag(true)
                Text("Fit original aspect ratio").tag(false)
            }
            .accessibilityIdentifier("settings.framing")
            Section("Audio") {
                Toggle("Mute scene audio", isOn: Binding(
                    get: { store.preferences.muted }, set: { store.preferences.muted = $0 }
                ))
                .accessibilityIdentifier("settings.mute")
                #if os(iOS)
                diagnosticsLink
                #endif
                #if os(tvOS)
                let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portName)
                if !outputs.isEmpty {
                    LabeledContent("Audio output", value: outputs.joined(separator: ", "))
                }
                #endif
            }
            Button("Done") { settings = false }
        }
    }

    #if os(iOS)
    private var diagnosticsLink: some View {
        NavigationLink("Audio diagnostics") { AudioDiagnostics(session: session) }
            .accessibilityIdentifier("settings.audioDiagnostics")
    }
    #endif

    @ViewBuilder private func downloadBadge(_ scene: AmbienceScene, state: MediaState) -> some View {
        switch state.transfer {
        case .queued, .downloading(nil):
            ProgressView()
                .accessibilityLabel("Downloading")
                .accessibilityIdentifier("download.progress")
        case .downloading(let value?):
            ZStack {
                Circle().strokeBorder(.white.opacity(0.25), lineWidth: 3)
                Circle().trim(from: 0, to: min(max(value, 0), 1))
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down").font(.caption)
            }
            .frame(width: 34, height: 34)
            .accessibilityLabel("Downloading")
            .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
            .accessibilityIdentifier("download.progress")
        case .paused:
            Label("Download paused", systemImage: "pause.circle")
        case .removing:
            ProgressView().accessibilityLabel("Removing…")
        case .idle, .failed:
            if scene.pack == nil {
                Label("Included", systemImage: "checkmark.circle.fill")
            } else if state.playable {
                Label("Downloaded", systemImage: "checkmark.circle.fill")
            } else {
                Label("Download", systemImage: "arrow.down.circle")
            }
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
                    .saturation(state.playable ? 1 : 0.72)
                    .overlay(alignment: .bottomTrailing) {
                        downloadBadge(scene, state: state)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(.black.opacity(0.75), in: Capsule())
                            .padding(12)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .contentShape(Rectangle())
            }
            #if os(tvOS)
            .buttonStyle(.card)
            #else
            .buttonStyle(.plain)
            #endif
            .focused($focused, equals: scene.id)
            .disabled(!state.playable && (state.transfer.busy || state.local == .unreadable || scene.pack == nil))
            .accessibilityLabel(Text(verbatim: NSLocalizedString(action, comment: "") + " " + NSLocalizedString(scene.title, comment: "")))
            .accessibilityValue(state.transfer.busy ? Text("Downloading") :
                                    state.playable ? Text(scene.pack == nil ? "Included" : "Downloaded") : Text(size))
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
                    Text(size)
                    Spacer()
                    if store.canCancel(scene) { Button("Cancel") { store.cancel(scene) } }
                    if state.removable && (filter == .downloads || state.local == .unreadable) {
                        Button("Remove", role: .destructive) { removing = scene }
                            .accessibilityIdentifier("remove.\(scene.id)")
                    }
                }.font(.callout)
            }
            if state.local == .unreadable { Text("File unreadable. Remove and download again.") }
            switch state.transfer {
            case .idle, .queued, .downloading, .paused, .removing: EmptyView()
            case .failed(let reason): Text(reason).foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
        }
    }
}
