import AVFoundation
import EditorCore
import Foundation

/// VET_DEBUG_PLAYBACK=<video> plays it in the real playback controller (no window) with the clips 1× / VET_DEBUG_RATE
/// (default 2) / 1× / 4×, and prints how far the preview's sound is from the picture.
@MainActor
enum DebugPlayback {
    static func run() async throws -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["VET_DEBUG_PLAYBACK"] else { return false }
        let rate = Double(env["VET_DEBUG_RATE"] ?? "2") ?? 2
        let info = try await VideoInfo.load(URL(fileURLWithPath: path))
        let pc = PlaybackController()
        var tl = Timeline()
        tl.clips = [Clip(start: 0, end: 5, rate: 1), Clip(start: 5, end: 12, rate: rate), Clip(start: 12, end: 16, rate: 1), Clip(start: 16, end: info.duration, rate: 4)]
        if env["VET_DEBUG_CUT"] != nil { tl.clips[1] = Clip(start: 7, end: 12, rate: rate) }   // 5–7 s deleted
        pc.load(info)
        pc.timeMap = TimeMap(timeline: tl, sourceDuration: info.duration)
        try await Task.sleep(nanoseconds: 4_000_000_000)   // decode + render the sound
        pc.play()
        let start = Date()
        while Date().timeIntervalSince(start) < 15 {
            let fine = env["VET_DEBUG_FINE"] != nil && pc.currentTime > 4.7 && pc.currentTime < 6
            try await Task.sleep(nanoseconds: fine ? 20_000_000 : 250_000_000)
            print(String(format: "wall %5.2f  source %6.3f  output %6.3f  sound %6.3f  drift %+6.0f ms  videoRate %.2f",
                         Date().timeIntervalSince(start), pc.currentTime, pc.outputTime, pc.soundPlayerTime,
                         (pc.soundPlayerTime - pc.outputTime) * 1000, pc.player.rate))
        }
        pc.pause()
        print("resyncs:", pc.soundResyncs.count)
        for r in pc.soundResyncs { print(String(format: "  at %.2f s, drift %+.0f ms", r.time, r.drift * 1000)) }
        return true
    }
}
