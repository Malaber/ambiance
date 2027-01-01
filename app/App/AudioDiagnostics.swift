#if os(iOS) || os(tvOS)
import AVFoundation
import SwiftUI
import UIKit

@MainActor @Observable
private final class AudioCheck {
    enum Probe: String, CaseIterable, Identifiable {
        case pcm, audioOnly, embedded, separate, fjord, scene
        var id: String { rawValue }
        var title: String {
            switch self {
            case .pcm: "PCM tone · AVAudioPlayer"
            case .audioOnly: "PCM tone · AVPlayer"
            case .embedded: "Video · embedded stereo AAC"
            case .separate: "Video + separate PCM tone"
            case .fjord: "Fjord · embedded AAC directly"
            case .scene: "Fjord · scene loop and mute setting"
            }
        }
    }

    enum Mode: String, CaseIterable {
        case standard = "Default", movie = "Movie playback"
        var value: AVAudioSession.Mode { self == .movie ? .moviePlayback : .default }
    }

    private struct Key: Hashable { let probe: Probe; let mode: Mode }
    private struct Result {
        var heard = "Unrated"
        var details = "Preparing"
    }

    let sceneSession: PlaybackSession
    var mode: Mode = .standard
    private(set) var selected: Probe?
    private(set) var running = false
    private(set) var details = "Choose a test."
    private(set) var activeRoute = ""
    private(set) var videoLayer: AVPlayerLayer?
    private var results = [Key: Result]()
    private var task: Task<Void, Never>?
    private var player: AVPlayer?
    private var pcm: AVAudioPlayer?
    private var deck: PlaybackDeck?
    private var savedSession: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions, Bool)?
    private var activated = false
    private var resumeScene = false
    private var tracks = "audio tracks pending"
    private var lastTime: Double = 0
    private var lastPCMTime: Double = 0
    private let audio = AVAudioSession.sharedInstance()

    init(sceneSession: PlaybackSession) { self.sceneSession = sceneSession }

    func refreshRoute() {
        activeRoute = route
    }

    private var route: String {
        let outputs = audio.currentRoute.outputs.map {
            "\($0.portType.rawValue) (\($0.channels?.count ?? 0) ch)"
        }
        let ports = outputs.isEmpty ? "No active output" : outputs.joined(separator: ", ")
        return "\(ports) · \(audio.outputNumberOfChannels) output ch · system volume \(Int(audio.outputVolume * 100))%"
    }

    var summary: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let header = "Ambiance audio · build \(build) · OS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        let rows = Mode.allCases.flatMap { mode in
            Probe.allCases.compactMap { probe -> String? in
                guard let result = results[Key(probe: probe, mode: mode)] else { return nil }
                return "\(mode.rawValue) / \(probe.title) — \(result.heard)\n\(result.details)"
            }
        }
        return ([header] + rows).joined(separator: "\n\n")
    }

    func enter() {
        guard savedSession == nil else { return }
        savedSession = (audio.category, audio.mode, audio.categoryOptions, sceneSession.activatedAudio)
        resumeScene = sceneSession.suspendForAudioCheck()
        refreshRoute()
    }

    func leave(resume: Bool) {
        stop()
        guard let (category, mode, options, wasActive) = savedSession else { return }
        savedSession = nil
        do {
            try audio.setCategory(category, mode: mode, options: options)
            if activated && !wasActive {
                try audio.setActive(false, options: .notifyOthersOnDeactivation)
            } else if wasActive && resume {
                try audio.setActive(true)
            }
        } catch { NSLog("Ambiance audio diagnostics session restore: %@", errorCode(error)) }
        activated = false
        sceneSession.restoreAfterAudioCheck(resumeOnExit: resume && resumeScene)
    }

    func interrupted() {
        activated = false
        refreshRoute()
        guard running else { return }
        details += " · interrupted (session inactive)"
        save()
        stop()
    }

    func play(_ probe: Probe) {
        stop()
        enter()
        let key = Key(probe: probe, mode: mode)
        selected = probe
        results[key] = Result()
        lastTime = 0
        lastPCMTime = 0
        tracks = "audio tracks pending"
        details = "Preparing"
        running = true
        task = Task {
            do {
                try audio.setCategory(.playback, mode: key.mode.value)
                try audio.setActive(true)
                activated = true
                refreshRoute()
                try await prepare(probe)
                for _ in 0..<32 {
                    try Task.checkCancellation()
                    sample()
                    save()
                    if player?.currentItem?.status == .failed || player?.status == .failed { break }
                    try await Task.sleep(for: .milliseconds(250))
                }
            } catch is CancellationError {
                return
            } catch {
                details = "\(route) · \(sessionStatus) · \(errorCode(error))"
                save()
            }
            stop()
        }
    }

    private func prepare(_ probe: Probe) async throws {
        if probe == .pcm || probe == .separate {
            let sound = try AVAudioPlayer(contentsOf: resource("wav"))
            pcm = sound
            guard sound.prepareToPlay() else { throw Failure.pcmPlayback }
            tracks = "PCM \(sound.numberOfChannels) ch"
        }
        if probe != .pcm {
            let url: URL
            if probe == .fjord || probe == .scene {
                guard let fjord = sceneSession.store.scenes.first(where: { $0.id == "gentle-rain" }),
                      let pack = fjord.pack, let local = sceneSession.store.clip(fjord.path, pack: pack)
                else { throw Failure.downloadFjord }
                url = local
            } else {
                url = try resource(probe == .audioOnly ? "wav" : "mov")
            }
            let asset = AVURLAsset(url: url)
            let (playable, duration) = try await asset.load(.isPlayable, .duration)
            guard playable, duration.seconds.isFinite, duration.seconds > 0 else { throw Failure.unplayable }
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            var channels: [String] = []
            for track in audioTracks {
                for format in try await track.load(.formatDescriptions) {
                    if let format = CMAudioFormatDescriptionGetStreamBasicDescription(format) {
                        let info = format.pointee
                        let codec = switch info.mFormatID {
                        case kAudioFormatMPEG4AAC: "AAC"
                        case kAudioFormatLinearPCM: "PCM"
                        default: "format \(info.mFormatID)"
                        }
                        channels.append("\(codec) \(info.mChannelsPerFrame) ch")
                    }
                }
            }
            try Task.checkCancellation()
            let audio = "\(audioTracks.count) audio track(s) \(channels.joined(separator: ", "))"
            tracks = probe == .separate ? "\(audio) (muted) + \(tracks)" : audio
            if probe == .scene {
                let loop = PlaybackDeck()
                loop.loopVideo(asset)
                loop.video.isMuted = sceneSession.store.preferences.muted
                deck = loop
                player = loop.video
            } else {
                player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                player?.isMuted = probe == .separate
            }
            player?.volume = (probe == .fjord || probe == .scene) ? 0.25 : 1
            if probe != .audioOnly { videoLayer = AVPlayerLayer(player: player) }
        }
        if let deck { deck.play() }
        else { player?.play() }
        if let pcm, !pcm.play() { throw Failure.pcmPlayback }
    }

    private func resource(_ ext: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: "audio-check", withExtension: ext)
        else { throw Failure.missingResource }
        return url
    }

    private var sessionStatus: String {
        "\(audio.category.rawValue.replacingOccurrences(of: "AVAudioSessionCategory", with: ""))/" +
        "\(audio.mode.rawValue.replacingOccurrences(of: "AVAudioSessionMode", with: "")) · activation \(activated ? "OK" : "inactive or failed")"
    }

    private func sample() {
        var metrics = [route, sessionStatus, tracks]
        if let player {
            let time = player.currentTime().seconds
            if time.isFinite { lastTime = max(time, lastTime) }
            let ready = player.currentItem?.status == .readyToPlay ? "ready" : "not ready"
            let state = player.timeControlStatus == .playing ? "playing" :
                player.timeControlStatus == .waitingToPlayAtSpecifiedRate ? "waiting" : "paused"
            let mute = player.isMuted ? "muted" : "unmuted"
            let clock = lastTime > 0.05 ? "advanced" : "stationary"
            metrics.append("AVPlayer \(ready)/\(state), \(mute) \(Int(player.volume * 100))%, \(clock) \(lastTime.formatted(.number.precision(.fractionLength(1))))s")
            if let videoLayer { metrics.append(videoLayer.isReadyForDisplay ? "video ready" : "video waiting") }
            if let error = player.error { metrics.append("Player \(errorCode(error))") }
            if let error = player.currentItem?.error { metrics.append("Item \(errorCode(error))") }
        }
        if let pcm {
            lastPCMTime = max(pcm.currentTime, lastPCMTime)
            let clock = lastPCMTime > 0.05 ? "advanced" : "stationary"
            metrics.append("PCM \(pcm.isPlaying ? "playing" : "stopped"), volume \(Int(pcm.volume * 100))%, \(clock) \(lastPCMTime.formatted(.number.precision(.fractionLength(1))))s")
        }
        details = metrics.joined(separator: " · ")
    }

    private func save() {
        guard let selected else { return }
        results[Key(probe: selected, mode: mode)]?.details = details
    }

    func rate(_ heard: Bool) {
        guard let selected else { return }
        results[Key(probe: selected, mode: mode)]?.heard = heard ? "Heard" : "Not heard"
    }

    func changeMode() {
        stop()
        selected = nil
        details = "Choose a test."
    }

    func stop() {
        task?.cancel()
        task = nil
        player?.pause()
        pcm?.stop()
        deck?.reset()
        deck = nil
        player = nil
        pcm = nil
        videoLayer = nil
        running = false
    }

    private func errorCode(_ error: Error) -> String {
        if let error = error as? Failure { return error.rawValue }
        let error = error as NSError
        return "\(error.domain) (\(error.code))"
    }

    private enum Failure: String, Error {
        case downloadFjord = "Download Gentle Rain in the gallery before this test."
        case unplayable = "The test asset could not be played."
        case missingResource = "Bundled test file missing."
        case pcmPlayback = "AVAudioPlayer rejected playback."
    }
}

struct AudioDiagnostics: View {
    @State private var check: AudioCheck
    @Environment(\.scenePhase) private var phase
    @State private var showResults = false

    init(session: PlaybackSession) { _check = State(initialValue: AudioCheck(sceneSession: session)) }

    var body: some View {
        @Bindable var check = check
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Play one test at a time, then mark what you heard. The output follows your system settings.")
                Text(check.activeRoute).font(.footnote).foregroundStyle(.secondary)
                Picker("Playback mode", selection: $check.mode) {
                    ForEach(AudioCheck.Mode.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("diagnostics.mode")
                .disabled(check.running)
                .onChange(of: check.mode) { check.changeMode() }
                ForEach(AudioCheck.Probe.allCases) { probe in
                    Button { check.play(probe) } label: {
                        Label(LocalizedStringKey(probe.title), systemImage: check.selected == probe && check.running ? "waveform" : "play.fill")
                    }
                    .accessibilityIdentifier("diagnostics.\(probe.rawValue)")
                }
                if let layer = check.videoLayer {
                    VideoSurface(layers: [layer]).aspectRatio(16 / 9, contentMode: .fit)
                        .frame(maxWidth: 360).accessibilityHidden(true)
                }
                Text(check.details).font(.footnote).accessibilityIdentifier("diagnostics.details")
                HStack {
                    Button("Heard") { check.rate(true) }.accessibilityIdentifier("diagnostics.heard")
                    Button("Not heard") { check.rate(false) }.accessibilityIdentifier("diagnostics.notHeard")
                    Button("Stop") { check.stop() }.disabled(!check.running)
                }
                .disabled(check.selected == nil)
                Button(showResults ? LocalizedStringKey("Hide results") : LocalizedStringKey("Show results")) { showResults.toggle() }
                    .accessibilityIdentifier("diagnostics.results")
                if showResults { results }
            }.padding()
        }
        .navigationTitle("Audio diagnostics")
        .onAppear { check.enter() }
        .onDisappear { check.leave(resume: phase == .active) }
        .onChange(of: phase) { if phase != .active { check.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.didBecomeInactiveNotification)) { _ in
            check.interrupted()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            check.refreshRoute()
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 16) {
            #if os(iOS)
            Button("Copy results") { UIPasteboard.general.string = check.summary }
                .accessibilityIdentifier("diagnostics.copy")
            #else
            Text("Photograph this screen to share your results. Scroll for more tests.")
            #endif
            Text(check.summary).font(.footnote.monospaced())
                .accessibilityIdentifier("diagnostics.summary")
        }
    }
}
#endif
