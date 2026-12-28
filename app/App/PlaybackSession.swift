import AmbianceCore
import AVFoundation
import SwiftUI

@MainActor @Observable
final class PlaybackSession {
    enum Phase { case idle, preparing, playing, paused, failed }
    private(set) var scene: AmbienceScene?
    private(set) var phase = Phase.idle
    private(set) var ready = false
    let layer = AVPlayerLayer()
    let store = LibraryStore()
    private let queue = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var preparation: Task<Void, Never>?
    private var generation = 0
    private var observations = [NSKeyValueObservation]()
    private var itemObservation: NSKeyValueObservation?
    private var notifications = [NSObjectProtocol]()

    func open(_ choice: AmbienceScene) {
        close()
        guard let url = store.acquire(choice) else { return }
        scene = choice
        phase = .preparing
        let token = generation
        preparation = Task {
            do {
                let asset = AVURLAsset(url: url)
                let (playable, duration) = try await asset.load(.isPlayable, .duration)
                let tracks = try await asset.loadTracks(withMediaType: .video)
                guard token == generation else { return }
                guard playable, duration.seconds.isFinite, duration.seconds > 0, !tracks.isEmpty else {
                    fail()
                    return
                }
                let loop = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(asset: asset))
                looper = loop
                layer.player = queue
                applyPreferences()
                observe(loop, token)
                if phase != .paused { resume() }
            } catch {
                if token == generation { fail() }
            }
        }
    }

    private func observe(_ loop: AVPlayerLooper, _ token: Int) {
        let options: NSKeyValueObservingOptions = [.initial, .new]
        observations = [
            layer.observe(\.isReadyForDisplay, options: options) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    self.ready = self.layer.isReadyForDisplay
                }
            },
            loop.observe(\.status, options: options) { [weak self] _, _ in
                Task { @MainActor in self?.checkFailure(token) }
            },
            queue.observe(\.status, options: options) { [weak self] _, _ in
                Task { @MainActor in self?.checkFailure(token) }
            },
            queue.observe(\.currentItem, options: options) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    self.itemObservation = self.queue.currentItem?.observe(\.status, options: [.initial, .new]) {
                        [weak self] _, _ in Task { @MainActor in self?.checkFailure(token) }
                    }
                }
            }
        ]
        #if !os(macOS)
        for name in [AVAudioSession.didBecomeInactiveNotification, AVAudioSession.routeChangeNotification] {
            notifications.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] note in
                let interrupted = note.name == AVAudioSession.didBecomeInactiveNotification
                let lost = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                if interrupted || lost {
                    Task { @MainActor in if self?.generation == token { self?.pause() } }
                }
            })
        }
        #endif
    }

    private func checkFailure(_ token: Int) {
        guard token == generation else { return }
        if queue.status == .failed || looper?.status == .failed || queue.currentItem?.status == .failed { fail() }
    }

    func applyPreferences() {
        let p = store.preferences
        queue.isMuted = p.muted
        queue.preventsDisplaySleepDuringVideoPlayback = p.keepAwake && phase == .playing
        layer.videoGravity = p.fill ? .resizeAspectFill : .resizeAspect
    }

    func toggle() {
        if phase == .playing { pause() }
        else if phase == .paused { resume() }
    }

    func pause() {
        guard phase == .playing || phase == .preparing else { return }
        queue.pause()
        phase = .paused
        applyPreferences()
    }

    private func resume() {
        guard looper != nil else { phase = .preparing; return }
        #if !os(macOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch { fail(); return }
        #endif
        phase = .playing
        store.preferences.lastPlayed = scene?.id
        applyPreferences()
        queue.play()
    }

    private func fail() {
        tearDown()
        phase = .failed
    }

    private func tearDown() {
        generation += 1
        preparation?.cancel()
        preparation = nil
        queue.pause()
        queue.preventsDisplaySleepDuringVideoPlayback = false
        observations.removeAll()
        itemObservation = nil
        notifications.forEach { NotificationCenter.default.removeObserver($0) }
        notifications.removeAll()
        looper?.disableLooping()
        layer.player = nil
        queue.removeAllItems()
        looper = nil
        ready = false
        #if !os(macOS)
        if scene != nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        #endif
        if let scene { store.release(scene) }
    }

    func close() {
        tearDown()
        scene = nil
        phase = .idle
    }
}
