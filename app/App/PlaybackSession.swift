import AmbianceCore
import AVFoundation
import SwiftUI

@MainActor
private final class PlayerGain {
    private let player: AVPlayer
    private var envelope = SceneGain()
    private var weight: Float = 0
    private var task: Task<Void, Never>?

    init(_ player: AVPlayer) { self.player = player }

    func update(weight: Float, audible: Bool) {
        self.weight = weight
        let now = ProcessInfo.processInfo.systemUptime
        let previous = envelope.target
        envelope.retarget(audible: audible, at: now)
        sample()
        guard previous != envelope.target else { return }
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard self?.sample() == true else { return }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
        }
    }

    @discardableResult
    private func sample() -> Bool {
        let value = envelope.value(at: ProcessInfo.processInfo.systemUptime)
        player.volume = weight * value
        return value != envelope.target
    }

    func reset() {
        task?.cancel()
        task = nil
        envelope = SceneGain()
        player.volume = 0
    }
}

@MainActor
final class PlaybackDeck {
    let layer = AVPlayerLayer()
    let video = AVQueuePlayer()
    let audio = AVQueuePlayer()
    var scene: AmbienceScene?
    var videoLoop: AVPlayerLooper?
    var audioLoop: AVPlayerLooper?
    var clips = [String: AVURLAsset]()
    var tail: String?
    var currentObservation: NSKeyValueObservation?
    var readyObservation: NSKeyValueObservation?
    var soundTask: Task<Void, Never>?
    private lazy var videoGain = PlayerGain(video)
    private lazy var bedGain = PlayerGain(audio)
    private var scenePlaying = false

    func setSceneGain(weight: Float, muted: Bool) {
        videoGain.update(weight: weight, audible: scenePlaying && !muted)
        bedGain.update(weight: weight, audible: scenePlaying && audioLoop != nil && !muted)
    }

    func startScene(weight: Float, muted: Bool) {
        scenePlaying = true
        setSceneGain(weight: weight, muted: muted)
        play()
    }

    func startBedIfPlaying() {
        if scenePlaying { audio.play() }
    }

    init() {
        layer.player = video
        layer.opacity = 0
    }

    func appendClips() {
        while video.items().count < 4, let tail, let asset = clips[tail] {
            video.insert(AVPlayerItem(asset: asset), after: nil)
            self.tail = scene?.next?[tail]?.randomElement()
        }
    }

    func loopVideo(_ asset: AVURLAsset) {
        videoLoop = AVPlayerLooper(player: video, templateItem: AVPlayerItem(asset: asset))
    }

    func pause() {
        video.pause()
        audio.pause()
        scenePlaying = false
        videoGain.reset()
        bedGain.reset()
    }

    func play() {
        video.playImmediately(atRate: scene?.playbackRate ?? 1)
        if audioLoop != nil { audio.play() }
    }

    func reset() {
        pause()
        currentObservation = nil
        readyObservation = nil
        soundTask?.cancel()
        soundTask = nil
        videoLoop?.disableLooping()
        audioLoop?.disableLooping()
        videoLoop = nil
        audioLoop = nil
        video.removeAllItems()
        audio.removeAllItems()
        clips.removeAll()
        tail = nil
        scene = nil
        layer.opacity = 0
        video.preventsDisplaySleepDuringVideoPlayback = false
    }
}

@MainActor @Observable
final class PlaybackSession {
    enum Phase { case idle, preparing, playing, paused, failed }

    private(set) var scene: AmbienceScene?
    private(set) var phase = Phase.idle
    private(set) var ready = false
    var shuffle: Bool { store.preferences.shuffleEnabled == true }
    var isFullScreen = false
    let store = LibraryStore()

    private let decks = [PlaybackDeck(), PlaybackDeck()]
    var layers: [AVPlayerLayer] { decks.map(\.layer) }
    private var active = 0
    private var current: PlaybackDeck { decks[active] }
    private var spare: PlaybackDeck { decks[1-active] }
    private var task: Task<Void, Never>?
    private var generation = 0
    private var used = Set<String>()
    private var blend: Float = 0
    private var audioNotifications = [NSObjectProtocol]()

    func open(_ choice: AmbienceScene) {
        if choice == scene && phase != .failed {
            isFullScreen = true
            return
        }
        close()
        scene = choice
        isFullScreen = true
        used = [choice.id]
        phase = .preparing
        let token = generation
        task = Task {
            guard await prepare(current, choice) else {
                if token == generation {
                    clear(current)
                    phase = .failed
                }
                return
            }
            guard token == generation else { return }
            current.layer.opacity = 1
            if phase != .paused { resume() }
        }
    }

    private func prepare(_ deck: PlaybackDeck, _ choice: AmbienceScene) async -> Bool {
        guard let entry = store.acquire(choice) else { return false }
        deck.scene = choice
        do {
            let paths = choice.next.map { Array($0.keys) } ?? [choice.path]
            var assets = [String: AVURLAsset]()
            for path in paths {
                guard let url = path == choice.path ? entry : choice.pack.flatMap({ store.clip(path, pack: $0) }) else {
                    return false
                }
                let asset = AVURLAsset(url: url)
                let (playable, duration) = try await asset.load(.isPlayable, .duration)
                let tracks = try await asset.loadTracks(withMediaType: .video)
                try Task.checkCancellation()
                guard playable, duration.seconds.isFinite, duration.seconds > 0, !tracks.isEmpty else { return false }
                assets[path] = asset
            }
            guard let asset = assets[choice.path] else { return false }
            if choice.next == nil {
                deck.loopVideo(asset)
            } else {
                deck.clips = assets
                deck.tail = [choice.path, choice.alternateEntry].compactMap { $0 }.randomElement()
                deck.appendClips()
            }
            let options: NSKeyValueObservingOptions = [.initial, .new]
            deck.currentObservation = deck.video.observe(\.currentItem, options: options) { [weak deck] _, _ in
                Task { @MainActor in deck?.appendClips() }
            }
            deck.readyObservation = deck.layer.observe(\.isReadyForDisplay, options: options) { [weak self, weak deck] _, _ in
                Task { @MainActor in
                    guard let self, let deck, deck === self.current, deck.scene != nil else { return }
                    self.ready = deck.layer.isReadyForDisplay
                }
            }
            if let bed = choice.audio, try await asset.loadTracks(withMediaType: .audio).isEmpty {
                try Task.checkCancellation()
                deck.soundTask = Task { [weak self, weak deck] in
                    guard let self, let url = await self.store.downloadSound(bed),
                          !Task.isCancelled, let deck, deck.scene == choice else { return }
                    deck.audioLoop = AVPlayerLooper(player: deck.audio, templateItem: AVPlayerItem(url: url))
                    self.applyPreferences()
                    deck.startBedIfPlaying()
                }
            }
            applyPreferences()
            return true
        } catch { return false }
    }

    func toggleShuffle() {
        store.preferences.shuffleEnabled = !shuffle
    }

    func updateShuffle() {
        guard phase == .playing else { return }
        stopShuffleWork()
        if let scene { used.insert(scene.id) }
        scheduleShuffle()
    }

    private func scheduleShuffle() {
        guard shuffle, phase == .playing else { return }
        let delay = Double(store.preferences.shuffleInterval * 60)
        task = Task {
            do {
                try await Task.sleep(for: .seconds(delay - 12))
                while phase == .playing && shuffle {
                    let eligible = store.scenes.filter { $0.id != scene?.id && store.state($0).playable }
                    if !eligible.isEmpty && eligible.allSatisfy({ used.contains($0.id) }) {
                        used = Set([scene?.id].compactMap { $0 })
                    }
                    for choice in eligible.shuffled() where !used.contains(choice.id) {
                        let incoming = spare
                        let prepared = await prepare(incoming, choice)
                        try Task.checkCancellation()
                        guard prepared else { clear(incoming); continue }
                        try await Task.sleep(for: .seconds(12))
                        if try await crossfade(to: incoming, choice: choice) { break }
                    }
                    try await Task.sleep(for: .seconds(delay - 12))
                }
            } catch {}
        }
    }

    private func crossfade(to incoming: PlaybackDeck, choice: AmbienceScene) async throws -> Bool {
        let outgoing = current
        outgoing.layer.zPosition = 0
        incoming.layer.zPosition = 1
        incoming.startScene(weight: 0, muted: store.preferences.muted)
        for _ in 0..<50 {
            if incoming.layer.isReadyForDisplay && incoming.video.currentItem?.status == .readyToPlay { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard incoming.layer.isReadyForDisplay, incoming.video.currentItem?.status == .readyToPlay else {
            clear(incoming)
            return false
        }
        for step in 1...40 {
            try await Task.sleep(for: .milliseconds(50))
            let fraction = Float(step) / 40
            blend = fraction * fraction * (3 - 2 * fraction)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            incoming.layer.opacity = blend
            CATransaction.commit()
            applyPreferences()
        }
        active = 1 - active
        blend = 0
        scene = choice
        ready = true
        used.insert(choice.id)
        store.preferences.lastPlayed = choice.id
        clear(outgoing)
        applyPreferences()
        return true
    }

    private func stopShuffleWork() {
        guard current.video.currentItem != nil else { return }
        task?.cancel()
        task = nil
        clear(spare)
        blend = 0
        applyPreferences()
    }

    func applyPreferences() {
        let p = store.preferences
        for deck in decks {
            let volume = deck === current ? 1 - blend : blend
            deck.setSceneGain(weight: volume, muted: p.muted)
            deck.video.preventsDisplaySleepDuringVideoPlayback = p.keepAwake && phase == .playing && deck === current
            deck.layer.videoGravity = p.fill ? .resizeAspectFill : .resizeAspect
        }
    }

    func toggle() {
        if phase == .playing { pause() }
        else if phase == .paused { resume() }
    }

    func pause() {
        guard phase == .playing || phase == .preparing else { return }
        if phase == .playing { stopShuffleWork() }
        current.pause()
        phase = .paused
        applyPreferences()
    }

    #if !os(macOS)
    private(set) var activatedAudio = false

    func suspendForAudioCheck() -> Bool {
        let resumeOnExit = phase == .playing || phase == .preparing
        pause()
        return resumeOnExit
    }

    func restoreAfterAudioCheck(resumeOnExit: Bool) {
        if resumeOnExit && phase == .paused { resume() }
    }
    #endif

    private func resume() {
        guard current.video.currentItem != nil else { phase = .preparing; return }
        #if !os(macOS)
        do {
            let audioSession = AVAudioSession.sharedInstance()
            #if os(tvOS)
            try audioSession.setCategory(.playback, mode: .moviePlayback)
            #else
            try audioSession.setCategory(.playback, mode: .default)
            #endif
            try audioSession.setActive(true)
            activatedAudio = true
        } catch {
            // An audio-route failure should not take down the video.
            NSLog("Ambiance audio session: %@", error.localizedDescription)
        }
        if audioNotifications.isEmpty {
            for name in [AVAudioSession.didBecomeInactiveNotification, AVAudioSession.routeChangeNotification] {
                audioNotifications.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] note in
                    let lost = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ==
                        AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                    let inactive = note.name == AVAudioSession.didBecomeInactiveNotification
                    if inactive || lost {
                        Task { @MainActor in
                            if inactive { self?.activatedAudio = false }
                            #if os(tvOS)
                            if inactive || AVAudioSession.sharedInstance().currentRoute.outputs.isEmpty {
                                self?.pause()
                            }
                            #else
                            self?.pause()
                            #endif
                        }
                    }
                })
            }
        }
        #endif
        phase = .playing
        store.preferences.lastPlayed = scene?.id
        applyPreferences()
        current.startScene(weight: 1 - blend, muted: store.preferences.muted)
        scheduleShuffle()
    }

    private func clear(_ deck: PlaybackDeck) {
        if let choice = deck.scene { store.release(choice) }
        deck.reset()
    }

    func close() {
        generation += 1
        task?.cancel()
        task = nil
        decks.forEach { clear($0) }
        audioNotifications.forEach { NotificationCenter.default.removeObserver($0) }
        audioNotifications.removeAll()
        #if !os(macOS)
        if scene != nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        activatedAudio = false
        #endif
        scene = nil
        phase = .idle
        ready = false
        blend = 0
        isFullScreen = false
    }
}
