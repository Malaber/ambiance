import Foundation

public struct AmbienceScene: Identifiable, Codable, Equatable, Sendable {
    public let id, category, title, detail, poster, path: String
    public let pack: String?
    public let bytes: Int64
    public let duration: Double
    public let alternateEntry: String?
    public let next: [String: [String]]?
    public let audio: SoundBed?
    public let credits: String?

    public struct SoundBed: Codable, Equatable, Sendable {
        public let pack: String
        public let path: String
    }

    private var hasValidClipGraph: Bool {
        guard let next else { return alternateEntry == nil }
        guard next[path] != nil, alternateEntry.map({ next[$0] != nil }) ?? true else { return false }
        return next.allSatisfy { clip, successors in
            !clip.isEmpty && !clip.contains("..") && !clip.hasPrefix("/") &&
                !successors.isEmpty && successors.allSatisfy { next[$0] != nil }
        }
    }

    public static func catalog(_ data: Data) throws -> [Self] {
        let scenes = try JSONDecoder().decode([Self].self, from: data)
        var ids = Set<String>(), paths = Set<String>(), packs = Set<String>()
        guard !scenes.isEmpty, scenes.allSatisfy({ scene in
            !scene.id.isEmpty && !scene.path.contains("..") && !scene.path.hasPrefix("/") &&
            scene.duration > 0 && scene.bytes > 0 &&
            scene.hasValidClipGraph &&
            ids.insert(scene.id.lowercased()).inserted &&
            paths.insert(scene.path.lowercased()).inserted &&
            (scene.pack.map { packs.insert($0.lowercased()).inserted } ?? true)
        }) else { throw CocoaError(.fileReadCorruptFile) }
        return scenes
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    public var favorites = Set<String>()
    public var lastPlayed: String?
    public var muted = false
    public var fill = true
    public var keepAwake = true
    private var version = 1

    public init() {}

    public static func restore(_ data: Data?) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data),
              value.version == 1 else { return Self() }
        return value
    }

    public mutating func toggleFavorite(_ id: String) {
        if !favorites.insert(id).inserted { favorites.remove(id) }
    }
}

public enum Availability: Equatable, Sendable {
    case checking, absent, ready, unreadable
}

public enum Transfer: Equatable, Sendable {
    case idle, queued, downloading(Double?), paused, removing, failed(String)

    public var busy: Bool {
        switch self {
        case .idle, .failed: false
        default: true
        }
    }
}

public struct MediaState: Equatable, Sendable {
    public var local = Availability.checking
    public private(set) var transfer = Transfer.idle
    public private(set) var generation = 0
    public var held = false
    public init() {}

    public var playable: Bool { local == .ready && transfer != .removing }
    public var removable: Bool { !held && !transfer.busy && (local == .ready || local == .unreadable) }

    public mutating func begin(removal: Bool = false) -> Int? {
        guard removal ? removable : !transfer.busy else { return nil }
        generation += 1
        transfer = removal ? .removing : .queued
        return generation
    }

    public mutating func update(_ next: Transfer, for token: Int) {
        guard token == generation, transfer.busy else { return }
        transfer = next
    }
}
