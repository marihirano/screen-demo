import AVFoundation

/// The camera's video for the preview (C3): hands out the camera frame for a moment of the recording
/// without ever making the screen wait. Frames are decoded on a background queue by reading the file
/// forward (playing); a jump backwards or far ahead (skimming, seeking) starts reading again from there.
/// The preview redraws every screen refresh, so a frame that arrives a moment later shows on the next one.
/// Camera-file time t = recording time t (C2).
public final class CameraFrames: @unchecked Sendable {
    public let url: URL
    private let asset: AVURLAsset
    private let queue = DispatchQueue(label: "video-editor.camera-frames", qos: .userInitiated)
    private let lock = NSLock()

    // Shared with the main thread (under `lock`).
    private var wanted: Double = 0
    private var scheduled = false
    private var shown: (buffer: CVPixelBuffer, time: Double)?

    // Only touched on `queue`.
    private let track: AVAssetTrack
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var current: (buffer: CVPixelBuffer, time: Double)?
    private var next: CMSampleBuffer?
    /// The file couldn't be read at all: stop trying.
    private var unreadable = false

    /// Read again from scratch when the wanted moment is this far ahead of what's decoded (seconds).
    private static let jumpAhead = 1.0

    private init(url: URL, asset: AVURLAsset, track: AVAssetTrack) {
        self.url = url
        self.asset = asset
        self.track = track
    }

    /// Opens the camera's video, or nil if it has no video track.
    public static func open(_ url: URL) async -> CameraFrames? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else { return nil }
        return CameraFrames(url: url, asset: asset, track: track)
    }

    /// The camera frame to show for recording time `t` (seconds): the latest one decoded at or before it,
    /// or nil before the first one is ready. Asks for `t` to be decoded if it isn't yet.
    public func frame(at t: Double) -> CVPixelBuffer? {
        lock.lock()
        wanted = t
        let result = shown?.buffer
        let start = !scheduled
        if start { scheduled = true }
        lock.unlock()
        if start { queue.async { [weak self] in self?.work() } }
        return result
    }

    /// Waits (up to `timeout` seconds) until the frame for `t` is decoded. For checks.
    public func frameWaiting(at t: Double, timeout: Double = 3) async -> (buffer: CVPixelBuffer, time: Double)? {
        let end = Date().addingTimeInterval(timeout)
        _ = frame(at: t)
        while Date() < end {
            if let s = settled(at: t) { return s }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return nil
    }

    /// The shown frame, once nothing is being decoded and `t` was the last moment asked for.
    private func settled(at t: Double) -> (buffer: CVPixelBuffer, time: Double)? {
        lock.withLock { !scheduled && wanted == t ? shown : nil }
    }

    private func work() {
        while true {
            lock.lock()
            let t = wanted
            lock.unlock()
            advance(to: t)
            lock.lock()
            if wanted == t {
                shown = current
                scheduled = false
                lock.unlock()
                return
            }
            lock.unlock()   // asked for another moment meanwhile: go again
        }
    }

    /// Decodes up to the frame for `t` (queue only).
    private func advance(to t: Double) {
        let tolerance = 0.001
        let goingBack = current.map { t < $0.time - tolerance } ?? false
        let farAhead = next.map { t > $0.presentationTimeStamp.seconds + Self.jumpAhead } ?? false
        if !unreadable, reader == nil || reader?.status == .failed || goingBack || farAhead {
            restart(at: t)
        }
        while let candidate = next, candidate.presentationTimeStamp.seconds <= t + tolerance {
            if let b = candidate.imageBuffer { current = (b, candidate.presentationTimeStamp.seconds) }
            next = output?.copyNextSampleBuffer()
        }
        // Past the camera's end: keep its last frame.
    }

    private func restart(at t: Double) {
        reader?.cancelReading()
        reader = nil; output = nil; next = nil
        guard let r = try? AVAssetReader(asset: asset) else { unreadable = true; return }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: VideoInfo.decodeSettings)
        out.alwaysCopiesSampleData = false
        r.add(out)
        // From a little before `t`, so the frame showing at `t` (which started earlier) is included.
        let start = max(0, t - 0.1)
        r.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: .positiveInfinity)
        guard r.startReading() else { return }
        reader = r; output = out
        next = out.copyNextSampleBuffer()
        // Going back: forget the later frame, unless nothing earlier exists (t before the first frame).
        if let c = current, c.time > t + 0.001 { current = nil }
        if current == nil, let first = next, let b = first.imageBuffer, first.presentationTimeStamp.seconds > t {
            current = (b, first.presentationTimeStamp.seconds)   // before the first frame: show the first
        }
    }
}
