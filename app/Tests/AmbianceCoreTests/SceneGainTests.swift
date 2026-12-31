import AmbianceCore
import XCTest

final class SceneGainTests: XCTestCase {
    func testEmbeddedAudioAndLateBedStartQuietly() {
        var video = SceneGain()
        var bed = SceneGain()
        video.retarget(audible: true, at: 1)
        XCTAssertEqual(video.value(at: 1), 0)
        XCTAssertEqual(video.value(at: 2), 1)
        XCTAssertEqual(bed.value(at: 2), 0)
        bed.retarget(audible: true, at: 2)
        XCTAssertEqual(bed.value(at: 2), 0)
        XCTAssertEqual(bed.value(at: 2.175), 0.5, accuracy: 0.001)
        XCTAssertEqual(bed.value(at: 3), 1)
    }

    func testRapidMuteReversalsAndReset() {
        var gain = SceneGain()
        gain.retarget(audible: true, at: 0)
        gain.retarget(audible: false, at: 0.175)
        XCTAssertEqual(gain.value(at: 0.175), 0.5, accuracy: 0.001)
        let interrupted = gain.value(at: 0.25)
        gain.retarget(audible: true, at: 0.25)
        XCTAssertEqual(gain.value(at: 0.25), interrupted)
        gain.retarget(audible: true, at: 0.4)
        XCTAssertEqual(gain.value(at: 0.7), 1)
        gain.retarget(audible: false, at: 0.7)
        XCTAssertEqual(gain.value(at: 1.1), 0)
        gain = SceneGain()
        XCTAssertEqual(gain.value(at: 5), 0)
    }
}
