import AVFoundation
import Combine

/// Plays the source video with its sound (C1) and hands out decoded frames for the preview to draw.
///
/// Follows the timeline's TimeMap while playing: starts at the first clip, jumps over deleted parts,
/// changes speed for sped-up parts and stops after the last clip, so the preview
/// plays what the export will contain.
@MainActor
public final class PlaybackController: ObservableObject {
    @Published public private(set) var isPlaying = false
    /// Moment on screen right now (source seconds). While hovering the timeline this is the hovered moment.
    @Published public private(set) var currentTime: Double = 0
    /// Where playback is or will resume from (source seconds): the gray line on the timeline.
    /// Stays put while hovering shows other moments.
    @Published public private(set) var playheadTime: Double = 0
    /// True while the preview shows a hovered moment instead of the playhead.
    @Published public private(set) var isSkimming = false
    /// Length of the recording (source seconds).
    @Published public private(set) var duration: Double = 0

    /// How the edits map the recording onto the finished video. Set by the editor on every edit.
    public var timeMap: TimeMap? {
        didSet { if oldValue?.pieces != timeMap?.pieces { installBoundaries(); updateSound(); if isPlaying { followTimeline() } } }
    }

    /// The timeline's sound settings (which tracks are muted). Set by the editor on every edit.
    public var soundTimeline = Timeline() {
        didSet { if oldValue.audioTracks != soundTimeline.audioTracks { updateSound() } }
    }
    /// The edited sound, rendered ahead and played beside the (muted) video.
    private let sound = SoundPreview()

    public let player = AVPlayer()
    private var videoOutput: AVPlayerItemVideoOutput?
    private var timeObserver: Any?
    private var boundaryObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var lastFrame: (buffer: CVPixelBuffer, time: Double)?
    /// The playback clock at the last `frameForDisplay` call (source seconds). While playing it moves
    /// smoothly at the screen's refresh rate, even when the video has fewer frames (e.g. 30 fps).
    public private(set) var displayClock: Double = 0

    public init() {
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = false   // a local file; and lets the speed change without waiting
        player.isMuted = true   // the sound comes from `sound`, which has the edits (cuts, speed, volume) built in
        // Live, not the last 60-a-second update, so a restarted sound lines up to the millisecond.
        sound.outputTime = { [weak self] in
            guard let self else { return 0 }
            let source = self.isPlaying ? self.player.currentTime().seconds : self.currentTime
            return self.timeMap?.outputTime(forSource: source) ?? source
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = t.seconds
                if !self.isSkimming { self.playheadTime = t.seconds }
                if self.isPlaying {
                    self.pictureNudge = Self.nudge(forDrift: self.sound.sync(toOutput: self.outputTime), current: self.pictureNudge)
                    self.followTimeline()
                }
            }
        }
    }

    // MARK: Output (finished-video) clock

    /// Current position in the finished video, in seconds.
    public var outputTime: Double { timeMap?.outputTime(forSource: currentTime) ?? currentTime }
    public var outputDuration: Double { timeMap?.outputDuration ?? duration }
    /// While playing, the sound plays straight through and the picture follows it: if the picture falls behind (it freezes
    /// for ~0.1 s whenever its speed changes, at every sped-up clip) it plays a few percent faster until it has caught up,
    /// and a few percent slower if it's ahead. Pulling the sound back instead made a hiccup in the voice (2026-12-18).
    private var pictureNudge = 1.0

    /// How much faster (> 1) or slower the picture plays to catch up with the sound, from how far the sound is ahead
    /// (output seconds; nil = no sound playing). Each change of the video player's speed freezes the picture for a moment,
    /// so it changes rarely: a fixed catch-up speed once it's clearly off, held until it's back in step.
    public static func nudge(forDrift drift: Double?, current: Double) -> Double {
        guard let drift else { return 1 }
        if current != 1 {
            // Catching up: keep going until it's a hair past the sound (going back to normal speed freezes it for a
            // moment, which brings it back in step); speed up more if it fell further behind meanwhile.
            let behind = current > 1
            guard behind ? drift > -Settings.pictureOvershootSeconds : drift < Settings.pictureOvershootSeconds else { return 1 }
            if behind, drift > Settings.pictureFarOutOfStepSeconds { return 1 + Settings.pictureCatchUpFast }
            return current
        }
        guard abs(drift) > Settings.pictureOutOfStepSeconds else { return 1 }
        let amount = abs(drift) > Settings.pictureFarOutOfStepSeconds ? Settings.pictureCatchUpFast : Settings.pictureCatchUp
        return drift > 0 ? 1 + amount : 1 - amount
    }

    /// Where the preview's sound player is (finished-video seconds), and each time it was pulled back to the picture.
    public var soundPlayerTime: Double { sound.player.currentTime().seconds }
    public var soundResyncs: [(time: Double, drift: Double)] { sound.resyncs }

    public func seek(toOutput t: Double) {
        seek(to: timeMap?.sourceTime(forOutput: t) ?? t)
    }

    // MARK: Loading and transport

    public func load(_ info: VideoInfo) {
        let asset = AVURLAsset(url: info.url)
        let item = AVPlayerItem(asset: asset)
        sound.load(asset: asset, offset: info.start) { [weak self] in self?.updateSound() }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: VideoInfo.decodeSettings)
        item.add(output)
        videoOutput = output
        lastFrame = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isPlaying = false; self?.sound.pause() }
        }
        player.replaceCurrentItem(with: item)
        duration = info.duration
        isPlaying = false
        seek(to: timeMap?.firstSourceTime ?? 0)
    }

    public func togglePlay() { isPlaying ? pause() : play() }

    /// Shows a moment in the preview without moving the playhead (hovering the timeline while paused).
    public func skim(to seconds: Double) {
        guard !isPlaying, player.currentItem != nil else { return }
        isSkimming = true
        currentTime = min(max(seconds, 0), duration)
        player.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Back to the playhead after hovering.
    public func endSkim() {
        guard isSkimming else { return }
        seek(to: playheadTime)
    }

    public func play() {
        guard player.currentItem != nil else { return }
        if isSkimming { seek(to: playheadTime) }
        let map = timeMap
        // At the end (or past the trim): start over from the beginning of the video.
        if let map, map.piece(atSource: currentTime) == nil { seek(to: map.firstSourceTime) }
        else if map == nil, currentTime >= duration - 0.05 { seek(to: 0) }
        isPlaying = true
        pictureNudge = 1
        followTimeline()
        if map == nil { player.play() }
        sound.play(atOutput: outputTime)
    }

    public func pause() {
        player.pause()
        pictureNudge = 1
        sound.pause()
        isPlaying = false
    }

    /// Jumps to a moment in the recording (source seconds). Allowed anywhere, even inside a cut,
    /// so the timeline can show removed parts; playing from there skips ahead.
    public func seek(to seconds: Double) {
        let s = min(max(seconds, 0), max(duration, 0))
        isSkimming = false
        currentTime = s
        playheadTime = s
        player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        sound.seek(toOutput: outputTime)
    }

    /// While playing: skip removed parts, use the right speed, stop at the end.
    private func followTimeline() {
        guard isPlaying else { return }
        guard let map = timeMap else {
            if player.rate != Float(pictureNudge) { player.rate = Float(pictureNudge) }
            return
        }
        guard let piece = map.piece(atSource: currentTime) else {
            pause()
            seek(to: map.lastSourceTime)
            return
        }
        if currentTime < piece.source.start - 0.001 { seek(to: piece.source.start) }
        let rate = Float(piece.rate * pictureNudge)
        if player.rate != rate { player.rate = rate }
    }

    /// Renders the sound for the current edits again (cuts, speed, muted tracks, volumes).
    private func updateSound() {
        guard duration > 0 else { return }
        sound.update(timeline: soundTimeline, map: timeMap ?? TimeMap(timeline: Timeline(), sourceDuration: duration))
    }

    /// Exact-time callbacks at the end of every kept piece, so cuts are jumped over promptly
    /// (the regular 60-a-second check alone could show a few removed frames at high speed).
    private func installBoundaries() {
        if let boundaryObserver { player.removeTimeObserver(boundaryObserver) }
        boundaryObserver = nil
        guard let map = timeMap else { return }
        let times = map.pieces.map { NSValue(time: CMTime(seconds: $0.source.end, preferredTimescale: 600)) }
        boundaryObserver = player.addBoundaryTimeObserver(forTimes: times, queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                self.currentTime = self.player.currentTime().seconds
                self.playheadTime = self.currentTime
                self.followTimeline()
            }
        }
    }

    /// The frame that should be on screen right now, plus its source time in seconds.
    /// Keeps returning the last frame while paused, so the preview can redraw on resize.
    public func frameForDisplay() -> (buffer: CVPixelBuffer, time: Double)? {
        guard let output = videoOutput else { return nil }
        let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
        displayClock = itemTime.seconds
        if output.hasNewPixelBuffer(forItemTime: itemTime),
           let buffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
            lastFrame = (buffer, itemTime.seconds)
        }
        return lastFrame
    }
}
