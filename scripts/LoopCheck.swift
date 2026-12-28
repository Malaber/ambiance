import AVFoundation
import Foundation

@main
struct LoopCheck {
    @MainActor static func main() async throws {
        let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
        let duration = try await asset.load(.duration)
        precondition(duration.seconds.isFinite && duration.seconds > 0)
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        for cycle in 0...20 {
            let loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
            player.play()
            let deadline = Date().addingTimeInterval(cycle == 0 ? 50 : 8)
            let goal = cycle == 0 ? 30 : 0
            while loop.loopCount < goal || player.timeControlStatus != .playing {
                try await Task.sleep(for: .milliseconds(50))
                if let error = loop.error ?? player.error ?? player.currentItem?.error { throw error }
                guard Date() < deadline else { fatalError("Playback timed out at loop \(loop.loopCount)") }
            }
            if cycle == 0 { print("Observed \(loop.loopCount) boundaries") }
            player.pause()
            loop.disableLooping()
            player.removeAllItems()
            precondition(player.items().isEmpty && player.rate == 0)
        }
        print("20 additional start/stop cycles passed")
    }
}
