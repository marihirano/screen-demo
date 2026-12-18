import AVFoundation

/// Plays the edited sound in the preview. The sound is rendered ahead (in the finished video's time, by `SoundRender`, the
/// same render the export encodes) into a small temporary file; this second player plays that file at normal speed while
/// the video player shows the picture (muted). Cuts and speed changes are already in the sound, so the two only need to
/// agree on the finished video's clock: the picture follows the sound (`PlaybackController.pictureNudge`), and the sound
/// is only moved for a real jump.
@MainActor
final class SoundPreview {
    let player = AVPlayer()
    private var tracks: [DecodedTrack] = []
    private var offset = 0.0
    private var loadID = 0
    private var renderTask: Task<Void, Never>?
    private var fileURL: URL?
    private var wantsPlaying = false
    private var lastSeek = Date.distantPast
    private var startID = 0
    /// Every time the sound had to be pulled back to the picture while playing: (finished-video time, drift in seconds).
    private(set) var resyncs: [(time: Double, drift: Double)] = []
    /// Where the video is on the finished video's clock; asked when new sound arrives mid-play.
    var outputTime: () -> Double = { 0 }

    init() {
        player.automaticallyWaitsToMinimizeStalling = false
        Self.removeStaleFiles()
    }

    /// Quitting doesn't run `deinit`, so preview sound files from earlier runs (over a day old) are tidied up here.
    private static func removeStaleFiles() {
        let fm = FileManager.default, dir = fm.temporaryDirectory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where name.hasPrefix("screendemo-preview-") || name.hasPrefix("recordemo-preview-") || name.hasPrefix("video-editor-preview-") {
            let url = dir.appendingPathComponent(name)
            if let date = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
               Date().timeIntervalSince(date) > 86_400 { try? fm.removeItem(at: url) }
        }
    }

    deinit {
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
    }

    /// Reads the recording's sound tracks (in the background).
    func load(asset: AVAsset, offset: Double, then ready: @escaping @MainActor () -> Void) {
        loadID += 1
        let id = loadID
        renderTask?.cancel()
        tracks = []; self.offset = offset
        player.replaceCurrentItem(with: nil)
        Task { [weak self] in
            let decoded = (try? await SoundRender.decode(asset: asset)) ?? []
            guard let self, self.loadID == id else { return }
            self.tracks = decoded
            ready()
        }
    }

    /// Renders the sound for the current edits (after a short pause, so dragging a slider doesn't render on every step).
    func update(timeline: Timeline, map: TimeMap) {
        renderTask?.cancel()
        guard !tracks.isEmpty else { return }
        let tracks = self.tracks, offset = self.offset, id = loadID
        let box = Inputs(timeline: timeline, map: map)
        renderTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("screendemo-preview-\(UUID().uuidString).caf")
            let written: Bool = await Task.detached(priority: .userInitiated) {
                guard let sound = SoundRender.render(tracks: tracks, timeline: box.timeline, map: box.map, offset: offset) else { return false }
                do { try SoundRender.writeFile(sound, to: url); return true } catch { return false }
            }.value
            guard let self, !Task.isCancelled, self.loadID == id else { try? FileManager.default.removeItem(at: url); return }
            self.install(written ? url : nil)
        }
    }

    private struct Inputs: @unchecked Sendable { let timeline: Timeline, map: TimeMap }

    private func install(_ url: URL?) {
        let old = fileURL
        fileURL = url
        if let url {
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            if wantsPlaying { start(at: outputTime()) }
        } else {
            player.replaceCurrentItem(with: nil)
        }
        if let old { try? FileManager.default.removeItem(at: old) }
    }

    /// Starts the sound in step with the picture. A plain "seek and play" takes a moment to get going (~0.2 s), so the
    /// sound would start behind, get pulled back again, stall again… (that made sped-up parts choppy, 2026-12-18).
    /// Instead: get the sound ready at where the picture will be a moment from now, and start it at exactly that moment.
    private func start(at t: Double) {
        startID += 1
        let id = startID
        let lead = Settings.soundStartLeadSeconds
        lastSeek = Date().addingTimeInterval(2)   // no pull-backs while getting ready
        player.rate = 0
        player.seek(to: CMTime(seconds: max(0, t + lead), preferredTimescale: 48_000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] done in
            Task { @MainActor in
                guard let self, done, self.wantsPlaying, self.startID == id else { return }
                // The picture takes a moment to get going when playback starts: wait until it moves (at most ~1 s),
                // or the sound would start ahead of it.
                var before = self.outputTime()
                for _ in 0..<30 {
                    try? await Task.sleep(nanoseconds: 30_000_000)
                    guard self.wantsPlaying, self.startID == id else { return }
                    let now = self.outputTime()
                    if now - before > 0.005 { break }
                    before = now
                }
                // Where the picture is now (it kept moving during the seek), and the moment `lead` from now.
                let now = CMClockGetTime(CMClockGetHostTimeClock())
                let at = max(0, self.outputTime() + lead)
                self.player.setRate(1, time: CMTime(seconds: at, preferredTimescale: 48_000),
                                    atHostTime: CMTimeAdd(now, CMTime(seconds: lead, preferredTimescale: 1_000_000_000)))
                self.lastSeek = Date().addingTimeInterval(lead)
            }
        }
    }

    func play(atOutput t: Double) {
        wantsPlaying = true
        if player.currentItem != nil { start(at: t) }
    }

    func pause() {
        wantsPlaying = false
        startID += 1
        player.pause()
    }

    /// The video jumped (seek, a cut, the playhead moved). While playing, a jump over a cut leaves the finished video's
    /// clock where it was, so the sound keeps going; a real jump (more than ~0.1 s on that clock) moves it.
    func seek(toOutput t: Double) {
        if wantsPlaying {
            guard player.currentItem != nil, Date() > lastSeek else { return }
            if abs(player.currentTime().seconds - t) > Settings.soundSeekSeconds { start(at: t) }
        } else if player.currentItem != nil {
            player.seek(to: CMTime(seconds: max(0, t), preferredTimescale: 48_000), toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    /// While playing: how far the sound is ahead of the picture (finished-video seconds; nil while it's getting ready).
    /// The picture follows the sound (see `PlaybackController`); only a real jump (more than `Settings.soundJumpSeconds`)
    /// moves the sound.
    @discardableResult
    func sync(toOutput t: Double) -> Double? {
        guard wantsPlaying, player.currentItem != nil, Date() > lastSeek, player.rate > 0 else { return nil }
        let drift = player.currentTime().seconds - t
        guard abs(drift) > Settings.soundJumpSeconds else { return drift }
        resyncs.append((t, drift))
        start(at: t)
        return nil
    }
}
