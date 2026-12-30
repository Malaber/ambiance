import AmbianceCore
import BackgroundAssets
import Foundation
import Observation
import System

@MainActor
protocol MediaLibrary: AnyObject {
    func local(_ scene: AmbienceScene) -> URL?
    func local(_ path: String, in pack: String) -> URL?
    func transferring(_ id: String) async -> Bool
    func listen(_ id: String, onChange: @escaping (Transfer, Progress?) -> Void) -> Task<Void, Never>
    func download(_ id: String) async throws
    func remove(_ id: String) async throws
}

final class ManagedLibrary: MediaLibrary {
    // AssetPackManager.shared traps when a development build lacks group access.
    // Keep bundled playback operational even if the group cannot be mounted.
    private let manager: AssetPackManager?

    init() {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "BAAppGroupID") as? String,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil else {
            manager = nil
            return
        }
        manager = .shared
    }

    func local(_ scene: AmbienceScene) -> URL? {
        guard let id = scene.pack else { return Bundle.main.url(forResource: scene.path, withExtension: nil) }
        return local(scene.path, in: id)
    }

    func local(_ path: String, in pack: String) -> URL? {
        guard let manager, manager.assetPackIsAvailableLocally(withID: pack) else { return nil }
        return try? manager.url(for: FilePath(path))
    }

    func transferring(_ id: String) async -> Bool {
        guard let manager else { return false }
        return await manager.localStatus(ofAssetPackWithID: id).contains(.downloading)
    }

    func listen(_ id: String, onChange: @escaping (Transfer, Progress?) -> Void) -> Task<Void, Never> {
        guard let manager else { return Task {} }
        let updates = manager.statusUpdates(forAssetPackWithID: id)
        return Task {
            for await status in updates {
                guard !Task.isCancelled else { break }
                switch status {
                case .began: onChange(.queued, nil)
                case .paused: onChange(.paused, nil)
                case .downloading(_, let progress):
                    onChange(.downloading(progress.isIndeterminate ? nil : progress.fractionCompleted), progress)
                case .finished: onChange(.idle, nil); return
                case .failed(_, let error): onChange(.failed(error.localizedDescription), nil); return
                @unknown default: break
                }
            }
        }
    }

    func download(_ id: String) async throws {
        guard let manager else { throw CocoaError(.fileReadNoPermission) }
        guard let pack = try await manager.manifest.assetPack(withID: id) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try Task.checkCancellation()
        try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: false)
    }

    func remove(_ id: String) async throws {
        guard let manager else { throw CocoaError(.fileWriteNoPermission) }
        try await manager.remove(assetPackWithID: id)
    }
}

#if DEBUG
final class FixtureLibrary: MediaLibrary {
    var available = Set<String>()
    func local(_ scene: AmbienceScene) -> URL? {
        if let pack = scene.pack, !available.contains(pack) { return nil }
        return Bundle.main.url(forResource: "northern-lake", withExtension: "mp4")
    }
    func local(_ path: String, in pack: String) -> URL? { localFixture }
    private var localFixture: URL? { Bundle.main.url(forResource: "northern-lake", withExtension: "mp4") }
    func transferring(_ id: String) async -> Bool { false }
    func listen(_ id: String, onChange: @escaping (Transfer, Progress?) -> Void) -> Task<Void, Never> {
        Task {}
    }
    func download(_ id: String) async throws {
        try await Task.sleep(for: .seconds(10))
        available.insert(id)
    }
    func remove(_ id: String) async throws { available.remove(id) }
}
#endif

@MainActor @Observable
final class LibraryStore {
    let scenes: [AmbienceScene]
    var preferences: Preferences {
        didSet { defaults.set(try? JSONEncoder().encode(preferences), forKey: "preferences") }
    }
    private let defaults: UserDefaults
    private let library: any MediaLibrary
    private var states = [String: MediaState]()
    private var progress = [String: Progress]()
    @ObservationIgnored private var operations = [String: Task<Void, Never>]()
    @ObservationIgnored private var listeners = [String: Task<Void, Never>]()

    init() {
        var provider: (any MediaLibrary)?
        var storage = UserDefaults.standard
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") ||
            ProcessInfo.processInfo.environment["AMBIANCE_UI_TESTING"] == "1" {
            provider = FixtureLibrary()
            storage = UserDefaults(suiteName: "AmbianceTests") ?? .standard
            storage.removeObject(forKey: "preferences")
        }
        #endif
        defaults = storage
        library = provider ?? ManagedLibrary()
        preferences = .restore(storage.data(forKey: "preferences"))
        let data = Bundle.main.url(forResource: "catalog", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        scenes = (try? AmbienceScene.catalog(data ?? Data())) ?? []
        for scene in scenes { _ = verify(scene) }
    }

    func state(_ scene: AmbienceScene) -> MediaState { states[scene.id] ?? MediaState() }

    private func verify(_ scene: AmbienceScene) -> URL? {
        let url = library.local(scene)
        let valid = url.map {
            $0.isFileURL && FileManager.default.isReadableFile(atPath: $0.path) &&
                ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
        } ?? false
        states[scene.id, default: MediaState()].local = valid ? .ready : (url == nil ? .absent : .unreadable)
        return valid ? url : nil
    }

    func acquire(_ scene: AmbienceScene) -> URL? {
        guard state(scene).transfer != .removing,
              let url = verify(scene) ?? verify(scene) else { return nil }
        states[scene.id]?.held = true
        return url
    }

    func clip(_ path: String, pack: String) -> URL? { library.local(path, in: pack) }

    func sound(_ bed: AmbienceScene.SoundBed) -> URL? { library.local(bed.path, in: bed.pack) }

    func downloadSound(_ bed: AmbienceScene.SoundBed) async -> URL? {
        if let url = sound(bed) { return url }
        try? await library.download(bed.pack)
        return sound(bed)
    }

    func release(_ scene: AmbienceScene) { states[scene.id]?.held = false }

    func reconcile() async {
        for scene in scenes {
            _ = verify(scene)
            guard let pack = scene.pack, operations[scene.id] == nil else { continue }
            let generation = state(scene).generation
            let active = await library.transferring(pack)
            guard state(scene).generation == generation, operations[scene.id] == nil else { continue }
            if active, let token = states[scene.id]?.begin() {
                observe(scene, pack, token)
                // A download can finish between the initial status read and subscription.
                if !(await library.transferring(pack)) { finish(scene, token) }
            } else if !active && listeners[scene.id] != nil {
                finish(scene, generation)
            }
        }
    }

    private func observe(_ scene: AmbienceScene, _ pack: String, _ token: Int) {
        listeners[scene.id] = library.listen(pack) { [weak self] change, value in
            guard let self, self.state(scene).generation == token, self.state(scene).transfer.busy else { return }
            if change.busy {
                self.states[scene.id]?.update(change, for: token)
                if let value { self.progress[scene.id] = value }
            } else if self.operations[scene.id] == nil {
                self.finish(scene, token, change)
            }
        }
    }

    func request(_ scene: AmbienceScene, removal: Bool = false) {
        guard let pack = scene.pack, let token = states[scene.id]?.begin(removal: removal) else { return }
        if !removal { observe(scene, pack, token) }
        operations[scene.id] = Task {
            do {
                try Task.checkCancellation()
                if removal { try await library.remove(pack) }
                else { try await library.download(pack) }
                guard state(scene).generation == token, !Task.isCancelled else { return }
                let success = removal ? library.local(scene) == nil : verify(scene) != nil
                finish(scene, token, success ? .idle : .failed(String(localized: "Check the download and retry.")))
            } catch {
                if !Task.isCancelled { finish(scene, token, .failed(error.localizedDescription)) }
            }
        }
    }

    func canCancel(_ scene: AmbienceScene) -> Bool { progress[scene.id]?.isCancellable == true }

    func cancel(_ scene: AmbienceScene) {
        guard canCancel(scene) else { return }
        progress[scene.id]?.cancel()
        operations[scene.id]?.cancel()
        finish(scene, state(scene).generation)
        Task { await reconcile() }
    }

    private func finish(_ scene: AmbienceScene, _ token: Int, _ change: Transfer = .idle) {
        guard state(scene).generation == token, state(scene).transfer.busy else { return }
        operations[scene.id] = nil
        listeners.removeValue(forKey: scene.id)?.cancel()
        progress[scene.id] = nil
        _ = verify(scene)
        states[scene.id]?.update(change, for: token)
    }
}
