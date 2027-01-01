/// A retargetable gain envelope, independent of the scene's crossfade weight.
public struct SceneGain {
    private var start: Float = 0
    private var began = 0.0
    public private(set) var target: Float = 0
    private let duration = 0.35

    public init() {}

    public func value(at time: Double) -> Float {
        let t = Float(min(1, max(0, (time - began) / duration)))
        return start + (target - start) * t * t * (3 - 2 * t)
    }

    public mutating func retarget(audible: Bool, at time: Double) {
        let next: Float = audible ? 1 : 0
        guard next != target else { return }
        start = value(at: time)
        began = time
        target = next
    }
}
