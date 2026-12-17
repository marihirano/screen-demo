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
    /// The recording's sound tracks, once loaded.
    private var audioTracks: [AVAssetTrack] = []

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
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = t.seconds
                if !self.isSkimming { self.playheadTime = t.seconds }
                if self.isPlaying { self.followTimeline() }
            }
        }
    }

    // MARK: Output (finished-video) clock

    /// Current position in the finished video, in seconds.
    public var outputTime: Double { timeMap?.outputTime(forSource: currentTime) ?? currentTime }
    public var outputDuration: Double { timeMap?.outputDuration ?? duration }

    public func seek(toOutput t: Double) {
        seek(to: timeMap?.sourceTime(forOutput: t) ?? t)
    }

    // MARK: Loading and transport

    public func load(_ info: VideoInfo) {
        let asset = AVURLAsset(url: info.url)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = SoundMix.pitchAlgorithm   // sped-up clips keep the voice's pitch
        audioTracks = []
        Task { [weak self] in
            let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            guard let self, self.player.currentItem === item else { return }
            self.audioTracks = tracks
            self.updateSound()
        }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: VideoInfo.decodeSettings)
        item.add(output)
        videoOutput = output
        lastFrame = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isPlaying = false }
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
        followTimeline()
        if map == nil { player.play() }
    }

    public func pause() {
        player.pause()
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
    }

    /// While playing: skip removed parts, use the right speed, stop at the end.
    private func followTimeline() {
        guard isPlaying, let map = timeMap else { return }
        guard let piece = map.piece(atSource: currentTime) else {
            pause()
            seek(to: map.lastSourceTime)
            return
        }
        if currentTime < piece.source.start - 0.001 { seek(to: piece.source.start) }
        let rate = Float(piece.rate)
        if player.rate != rate { player.rate = rate }
    }

    /// Volumes for the current edits: silent in deleted parts, short fades at jumps, muted tracks off.
    private func updateSound() {
        guard let item = player.currentItem, !audioTracks.isEmpty, duration > 0 else { return }
        let map = timeMap ?? TimeMap(timeline: Timeline(), sourceDuration: duration)
        item.audioMix = SoundMix.playbackMix(tracks: audioTracks, timeline: soundTimeline, map: map)
        item.audioTimePitchAlgorithm = SoundMix.pitchAlgorithm(for: map)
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
