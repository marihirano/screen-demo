import CoreGraphics
import Foundation

/// Every tunable value in the app lives here, so tuning never means hunting through code.
public enum Settings {

    // MARK: Project files
    /// Extension of the project package (a folder that Finder shows as one file).
    public static let projectExtension = "vetproj"
    /// Uniform type id declared in the app's Info.plist for project packages.
    public static let projectTypeIdentifier = "com.marihirano.screendemo.project"
    /// Name of the edits file inside the project package.
    public static let projectFileName = "project.json"
    /// Version written into project.json, bumped when the format changes.
    public static let projectFormatVersion = 1

    // MARK: Output canvas (the size of the exported video)
    public static let defaultOutputWidth = 1920
    public static let defaultOutputHeight = 1080
    public static let defaultOutputFPS = 60
    /// Shape of a new project's video, and the widescreen ratio (16:9) the other shapes are built from:
    /// square is 1:1, vertical is 9:16. Sizes (720p, 1080p, 4K) are the shorter side in every shape.
    public static let defaultVideoShape = VideoShape.wide
    public static let wideAspect = 16.0 / 9.0

    // MARK: Look
    /// Plain colour used when the background is "Color" (RGBA, 0–1).
    public static let defaultBackground = RGBAColor(r: 0.09, g: 0.09, b: 0.11, a: 1)
    /// Which background a new project starts with, and which built-in one.
    public static let defaultBackgroundKind = BackgroundKind.gradient
    public static let defaultWallpaper = 0
    public static let defaultGradient = 1   // Ocean (the blue one)

    /// Space around the video, as a percentage of the canvas's shorter side (its height in 16:9,
    /// its width in 9:16; same on all sides).
    public static let defaultPadding = 8.0
    public static let paddingRange = 0.0...25.0
    /// Rounded-corner size, in pixels on a canvas whose shorter side is 1080 (scales with the output size).
    public static let defaultCornerRadius = 14.0
    public static let cornerRadiusRange = 0.0...60.0
    /// Drop shadow. Blur and distance are in pixels on a 1080-tall canvas.
    public static let defaultShadowOpacity = 0.45
    public static let shadowOpacityRange = 0.0...1.0
    public static let defaultShadowBlur = 40.0
    public static let shadowBlurRange = 0.0...120.0
    public static let defaultShadowOffset = 16.0
    public static let shadowOffsetRange = 0.0...60.0
    /// Direction used when a gradient is picked from a swatch (degrees, 180 = top to bottom).
    public static let defaultGradientAngle = 135.0

    /// Built-in gradients (original colour pairs).
    public static let gradients: [GradientPreset] = [
        .init(name: "Sunrise", start: RGBAColor(hex: 0xF6D365), end: RGBAColor(hex: 0xFD8A6B), angle: 135),
        .init(name: "Ocean", start: RGBAColor(hex: 0x1E5AA8), end: RGBAColor(hex: 0x5FD3E8), angle: 135),
        .init(name: "Violet", start: RGBAColor(hex: 0x5B5BE0), end: RGBAColor(hex: 0x9B4FC7), angle: 135),
        .init(name: "Mint", start: RGBAColor(hex: 0x0F8F7E), end: RGBAColor(hex: 0x6EE59A), angle: 135),
        .init(name: "Slate", start: RGBAColor(hex: 0x1E2024), end: RGBAColor(hex: 0x4A4F58), angle: 135),
        .init(name: "Blush", start: RGBAColor(hex: 0xE8A0B4), end: RGBAColor(hex: 0xFBE3E8), angle: 135),
    ]

    /// Built-in wallpapers: soft blends of four colours, drawn by the shader (no image files).
    public static let wallpapers: [WallpaperPreset] = [
        .init(name: "Aurora", colors: [RGBAColor(hex: 0x0B1026), RGBAColor(hex: 0x3EE6B0), RGBAColor(hex: 0x7A5CFF), RGBAColor(hex: 0x2A7BFF)]),
        .init(name: "Dusk", colors: [RGBAColor(hex: 0x2B1B4E), RGBAColor(hex: 0xFF7E67), RGBAColor(hex: 0xC84B9B), RGBAColor(hex: 0x5B3FA8)]),
        .init(name: "Meadow", colors: [RGBAColor(hex: 0x0F3B2E), RGBAColor(hex: 0x7BD88F), RGBAColor(hex: 0xE8F5A3), RGBAColor(hex: 0x1F7A6B)]),
        .init(name: "Ember", colors: [RGBAColor(hex: 0x1A0F1F), RGBAColor(hex: 0xFF5F3D), RGBAColor(hex: 0xFFB347), RGBAColor(hex: 0xB8325A)]),
    ]
    /// The interface's accent blue (selected choices, tools that are on, the main button). A little
    /// deeper than the system blue so white text on it is easy to read.
    public static let accentColor = RGBAColor(hex: 0x0095A3)
    /// Colour of the app window behind the preview.
    public static let previewSurround = RGBAColor(r: 0.11, g: 0.11, b: 0.12, a: 1)

    // MARK: Preview
    public static let previewMaxFPS = 60

    // MARK: Timeline
    /// Speed-ups offered in the Speed menu (a custom value can also be typed in).
    public static let speedPresets: [Double] = [2, 4, 8]
    public static let customSpeedRange = 1.1...32.0
    /// Shortest clip a split can make, in seconds of finished video.
    public static let minimumClipSeconds = 0.1
    /// Height of each timeline track (clips on top, zooms below), in points.
    public static let timelineTrackHeight: Double = 40
    /// Gap drawn between clips on the timeline, in points.
    public static let timelineClipGap: Double = 4
    /// Timeline colours: clips (and the selected clip), the clip label (white), the blue edit line,
    /// the white playhead, and the (empty) zoom track.
    public static let timelineClipColor = RGBAColor(hex: 0xDE2A78)
    public static let timelineSelectedClipColor = RGBAColor(hex: 0xF57AA8)
    public static let timelineClipLabelColor = RGBAColor(r: 1, g: 1, b: 1, a: 1)
    public static let timelineEditLineColor = RGBAColor(r: 1, g: 1, b: 1, a: 0.3)   // subtle gray hover line
    public static let timelineEditTagColor = RGBAColor(hex: 0x3A3A3D)   // the hover time tag (solid, so the ruler doesn't show through)
    public static let timelinePlayheadColor = accentColor   // the accent teal
    public static let timelineZoomTrackColor = RGBAColor(hex: 0x14282C)
    /// How solid the clip and zoom bars' fill is (labels and the selection ring stay fully solid).
    public static let timelineBarOpacity = 0.45       // zoom bars
    public static let timelineClipOpacity = 0.38      // clip bars (the magenta)
    /// Lighter purple for the ring around the selected zoom (the selected clip's ring uses the selected-clip orange).
    public static let timelineSelectedZoomColor = RGBAColor(hex: 0x3CC8D6)
    /// Width of the ring around the selected clip or zoom, in points.
    public static let timelineSelectionRingWidth: Double = 1
    /// Zoom blocks on the zoom track.
    public static let timelineZoomColor = RGBAColor(hex: 0x007683)
    /// Width of the grab area at each end of a zoom block for resizing, in points.
    public static let timelineZoomEdgeGrab: Double = 7
    /// Time ruler above the tracks: its height, the steps it can count in (seconds), and the
    /// least room between two labels (points); the smallest step that leaves that room is used.
    public static let timelineRulerHeight: Double = 22
    public static let timelineRulerSteps: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600]
    public static let timelineRulerMinLabelSpacing: Double = 60
    /// Room left of the tracks for each track's small icon, in points.
    public static let timelineGutterWidth: Double = 23
    /// Space under the ruler before the clip track, and between the clip track and the zoom track, in points.
    public static let timelineRulerToTrackGap: Double = 4
    public static let timelineTrackGap: Double = 12
    /// How far the playhead and blue line reach below the zoom track, in points.
    public static let timelineLineOverhang: Double = 8

    // MARK: Zoom
    /// How far a new zoom goes (1.5 = 150%), and the range of the Amount slider.
    public static let defaultZoomScale = 1.5
    public static let zoomScaleRange = 1.1...4.0
    /// Clicking the empty zoom track adds a zoom this long: a share of the video's length,
    /// kept between the range's ends (seconds of finished video).
    public static let clickZoomFractionOfVideo = 0.10
    public static let clickZoomSecondsRange = 1.0...10.0
    /// Shortest zoom, in seconds of finished video.
    public static let minimumZoomSeconds = 0.3
    /// Easing presets: transition = seconds for the zoom-in (and again for the zoom-out),
    /// bounce = 0 (settles smoothly) to 1 (most overshoot).
    public static let zoomEasingPresets: [EasingPreset] = [
        .init(name: "Smooth", transition: 1.0, bounce: 0),
        .init(name: "Quick", transition: 0.6, bounce: 0),
        .init(name: "Gentle", transition: 1.6, bounce: 0),
        .init(name: "Bouncy", transition: 0.9, bounce: 0.5),
    ]
    public static let defaultZoomEasing = 0
    public static let zoomTransitionRange = 0.2...3.0
    /// The spring behind the easing. Damping at full bounce (1 = no overshoot; 0.5 ≈ 16% overshoot),
    /// and how settled the spring is when the transition ends (higher = faster start, longer tail).
    public static let springMinDamping = 0.5
    public static let springSettle = 6.0

    // MARK: Crop
    /// Smallest crop, as a fraction of the recording's width and height.
    public static let minimumCropFraction = 0.1

    /// Slider drags and handle drags closer together than this count as one undo step.
    public static let undoCoalesceSeconds = 0.6
    /// How many edits Undo remembers.
    public static let undoLimit = 200

    // MARK: Export
    /// Sizes offered for MP4, as the shorter side (1080 = 1920×1080, 1080×1080 or 1080×1920), and the frame rates offered.
    public static let mp4Heights = [720, 1080, 2160]
    public static let mp4FPSChoices = [30, 60]
    /// GIF: sizes (shorter side) up to 1080p; frame rates stay low because GIFs get big fast.
    public static let gifHeights = [480, 720, 1080]
    public static let gifFPSChoices = [10, 15, 20, 25]
    public static let defaultGIFHeight = 720
    public static let defaultGIFFPS = 15
    /// How many moments of the video are sampled to pick the GIF colours and estimate its size.
    public static let gifSampleCount = 8
    /// Strength of the dithering that hides colour banding in gradients (0 = off), in 0–255 colour steps.
    public static let gifDither = 7
    /// How many finished frames the GPU may work ahead of the encoder (speeds up export).
    public static let exportFramesInFlight = 4
    /// Video bitrate in bits per second per million output pixels. Screen content has
    /// sharp text, so this is generous: about 16 Mbit/s at 1080p.
    public static let exportBitsPerMegapixel: Double = 7_700_000
    /// Seconds between keyframes in the exported MP4.
    public static let exportKeyframeIntervalSeconds: Double = 2
    /// Try the Apple-silicon hardware encoder first; fall back to software only if it refuses.
    public static let exportRequireHardwareEncoder = true

    // MARK: Recording (phase 2, P1)
    /// Seconds counted down (3, 2, 1) before recording starts.
    public static let recordingCountdownSeconds = 3
    /// Frames per second the screen is captured at (fewer when nothing on screen changes).
    public static let recordingFPS = 60
    /// Recording bitrate: bits per second per megapixel of the video (HEVC, hardware encoder).
    /// A Retina 3024×1964 recording gets about 36 Mbit/s; screen content compresses well.
    public static let recordingBitsPerMegapixel = 6_000_000.0
    /// The video is written in pieces this long (seconds), so a crash keeps everything but the last piece.
    public static let recordingFragmentSeconds = 2.0
    /// How often the cursor is looked at (times per second). Positions are only kept when it moves.
    public static let cursorPollHz = 120.0
    /// A new cursor position is kept only after moving at least this far (video pixels).
    public static let cursorMinMovePixels = 0.5
    /// How often the cursor's shape (arrow, I-beam…) is checked (times per second).
    public static let cursorShapePollHz = 20.0
    /// The smallest area that can be recorded (points per side).
    public static let recordingMinAreaPoints = 64.0
    /// The area card goes below the area only if at least this much (points) stays free between the card's bottom and the screen's bottom (Mari: 80).
    public static let recordingCardBottomClearance = 80.0
    /// The old recordings folder (inside ~/Movies). Since 2026-12-18 new recordings go to the Desktop (`RecordingLocation`); this name only identifies older recordings.
    public static let recordingsFolderName = "Screen Demo"
    /// The old folder's earlier names: recordings there still count as made in the app (renamed 2026-12-17).
    public static let oldRecordingsFolderNames = ["RecorDemo", "Video Editor"]
    /// The app's earlier bundle ids, newest first (Video Editor, then RecorDemo, renamed Screen Demo on 2026-12-17).
    /// The first one with saved settings is copied over once.
    public static let oldBundleIdentifiers = ["com.marihirano.recordemo", "com.marihirano.video-editor"]
    /// Hide desktop icons while recording, unless switched off.
    public static let defaultHideDesktopIcons = true
    /// The recording control sits this far above the bottom of the screen (above the Dock).
    public static let recordingControlBottomGap: Double = 24
    /// Recording an area: the control sits this far below the area (it includes the bar's own 4 pt margin).
    public static let recordingControlAreaGap: Double = 4
    /// Recording an area: the rest of its display is dimmed with black at this opacity (Mari's wireframe).
    public static let recordingAreaDimOpacity: Double = 0.45
    /// Recording a window: a muted magenta border around it (Claude's shade, for Mari to review).
    public static let recordingWindowBorderColor = RGBAColor(hex: 0xB8579A)
    public static let recordingWindowBorderWidth: Double = 5
    /// The border's inner corner radius. Big enough to sit outside macOS 26's rounded window corners, so no
    /// gap shows; the border also overlaps the window's edge by `recordingWindowBorderOverlap`.
    public static let recordingWindowBorderInnerRadius: Double = 22
    public static let recordingWindowBorderOverlap: Double = 1

    // MARK: Cursor (phase 2, P2) — drawn from the cursor log; all values Claude's calls, for Mari to review
    /// New recordings' cursor look.
    public static let defaultCursorStyle = CursorLook.Style.black
    /// Size: 1 = the pointer's size on screen while recording.
    public static let defaultCursorSize = 1.5
    public static let cursorSizeRange = 0.5...4.0
    /// Smoothing 0–1. At 1 the path is averaged over about ±`cursorMaxSmoothingSeconds` × 2 (a bell curve).
    public static let defaultCursorSmoothing = 0.5
    public static let cursorMaxSmoothingSeconds = 0.14
    /// Motion blur 0–1. At 1 each frame blurs the cursor over the last `cursorMaxBlurSeconds` of its movement
    /// (in finished-video seconds), so it only shows when the cursor moves fast.
    public static let defaultCursorMotionBlur = 0.5
    public static let cursorMaxBlurSeconds = 0.05
    /// The longest the blur streak can get, as a share of the cursor's 32-point cell (the arrow is about
    /// 0.65 of it), at motion blur 1; it scales with the slider. Keeps fast moves reading as a cursor,
    /// not a grey smear (Mari, P3, 2026-11-16). At the default 50% the streak is at most ~0.3 of the cell.
    public static let cursorMaxBlurLengthCells = 0.6
    /// The most copies of the cursor blended for one blurred frame.
    public static let cursorMaxBlurSamples = 24
    public static let defaultCursorClickEffect = CursorLook.ClickEffect.ripple
    public static let defaultCursorHideWhenIdle = true
    /// Hide when idle: fade out after this many seconds without moving or clicking, over `cursorFadeSeconds`;
    /// it fades back in over the same time, finishing as it starts to move.
    public static let cursorIdleSeconds = 2.0
    public static let cursorFadeSeconds = 0.3
    /// While a button is held the cursor shrinks to this size, easing over these times (seconds).
    public static let cursorPressScale = 0.82
    public static let cursorPressSeconds = 0.07
    public static let cursorReleaseSeconds = 0.15
    /// Click effects: how long one lasts (finished-video seconds), its size (radius, in screen points at cursor
    /// size 1, grows with the cursor size), and its colour. A faint dark edge keeps it visible on white.
    public static let clickEffectSeconds = 0.5
    public static let clickEffectRadiusPoints = 18.0
    public static let clickEffectColor = RGBAColor(r: 1, g: 1, b: 1, a: 1)
    public static let clickEffectOpacity = 0.85
    public static let clickEffectEdgeOpacity = 0.28
    /// Colours of the cursor art: the dark and the light parts (swapped for the white style).
    public static let cursorDark = RGBAColor(hex: 0x111114)
    public static let cursorLight = RGBAColor(r: 1, g: 1, b: 1, a: 1)
    /// The cursor's soft shadow strength (0–1).
    public static let cursorShadowOpacity = 0.35
    /// Dot style: radius (screen points at size 1) and fill; a light ring a fifth of the radius wide goes round it.
    public static let cursorDotRadiusPoints = 8.0
    public static let cursorDotFill = RGBAColor(r: 0, g: 0, b: 0, a: 0.45)
    /// Pixels per side of each cursor picture the app draws (bigger = sharper when the cursor is huge).
    public static let cursorArtCellPixels = 512

    // MARK: Sound (phase 3, C1) — Claude's calls, for Mari to review
    /// Record the microphone by default (the person can switch it off on the area card).
    public static let defaultRecordMicrophone = true
    /// Record the Mac's own sound by default: off, so notification pings don't end up in the video.
    public static let defaultRecordSystemSound = false
    /// Sound is recorded and exported at this rate (samples per second).
    public static let soundSampleRate = 48_000
    /// MP4 export: AAC stereo at this bit rate.
    public static let exportAudioBitRate = 192_000
    /// Recording: AAC bit rate per channel.
    public static let recordingAudioBitRatePerChannel = 96_000
    /// Recording: pieces of sound are joined back to back as long as they stay this close (seconds) to where their time
    /// stamps say they belong; further off, the sound is put back in step (silence for a gap, a trim for an overlap).
    /// See `SoundJoiner`. Well above the stamps' wobble, well below what the eye notices as out of sync.
    public static let soundJoinToleranceSeconds = 0.02
    /// Voice level: the microphone is raised by this many dB by default (Mari's recording measured about 10 dB quieter
    /// than a comfortable voice). The slider goes from 0 to the maximum; other tracks default to 0.
    public static let defaultVoiceGainDB = 8.0
    public static let voiceGainRangeDB = 0.0...18.0
    /// Our own speech stretch (`SpeechStretch`): the length of each overlapping piece, and how far (each way) a piece may
    /// slide to line its wave up with the last one. The slide must cover at least one voice period (a deep voice, 100 Hz = 10 ms).
    public static let stretchPieceSeconds = 0.025
    public static let stretchSearchSeconds = 0.012
    /// Preview: the sound plays straight through and the picture follows it. When the picture is more than
    /// `pictureOutOfStepSeconds` behind (or ahead), it plays `pictureCatchUp` faster (slower) until it's
    /// `pictureOvershootSeconds` past the sound (going back to normal speed costs it about that much). The video player freezes for a moment on every speed change, so it changes rarely;
    /// nobody sees 10% in a screen recording.
    public static let pictureOutOfStepSeconds = 0.04
    public static let pictureOvershootSeconds = 0.02
    public static let pictureCatchUp = 0.1
    /// Further off than this (after a deleted part, whose jump freezes the picture ~0.2 s), it catches up faster.
    public static let pictureFarOutOfStepSeconds = 0.15
    public static let pictureCatchUpFast = 0.2
    /// Preview: only when sound and picture are further apart than this (a real jump) is the sound moved.
    public static let soundJumpSeconds = 0.4
    /// Preview: when the person moves the playhead while playing, the sound follows if it's this far off.
    public static let soundSeekSeconds = 0.1
    /// Preview: the sound is started (or moved) this far ahead, at an exact moment, so it starts in step.
    public static let soundStartLeadSeconds = 0.12
    /// A soft limiter on the exported sound: samples above this level (0–1) are gently rounded off instead of clipping.
    public static let soundLimiterKnee = 0.7
    /// The loudest the limiter lets a sample get (about −1 dB), leaving room for the AAC encoder's overshoot.
    public static let soundLimiterCeiling = 0.89
    /// A short fade out and in where a deleted part is skipped, so the jump doesn't click (seconds).
    public static let soundCutFadeSeconds = 0.015
    /// The sound wave in the clip bars: peaks per second of recording, and its look.
    public static let soundWavePeaksPerSecond = 50
    /// Height of the wave as a share of the clip bar's height (the loudest moment reaches this).
    public static let soundWaveHeight = 0.62
    public static let soundWaveOpacity = 0.32

    // MARK: Camera (phase 3, C2) — Claude's calls, for Mari to review
    /// The camera is off until the person picks one on the area card (then remembered).
    public static let defaultCameraOn = false
    /// The camera's own video, saved inside the project package under this name.
    public static let cameraFileName = "camera.mov"
    /// Frames per second the camera is recorded at (faster cameras are thinned out to this).
    public static let cameraFPS = 30.0
    /// Camera bitrate: bits per second per megapixel (HEVC, hardware encoder). A 1080p camera gets about 8 Mbit/s.
    public static let cameraBitsPerMegapixel = 4_000_000.0
    /// Show the camera mirrored, like a mirror. The file itself is saved as the camera sees it; this is
    /// how the bubble is shown while recording and the default for the editor's bubble (C3).
    public static let defaultCameraMirror = true
    /// The live bubble while recording: diameter (points) and distance from the screen's bottom-left corner.
    /// No ring around it (Mari removed it, 2026-12-14).
    public static let cameraBubbleDiameter: Double = 168
    public static let cameraBubbleMargin: Double = 32

    // MARK: Camera bubble in the editor (phase 3, C3) — Claude's calls, for Mari to review
    /// The bubble's shape for new projects (Mari, 2026-12-15: rounded square).
    public static let defaultCameraShape = CameraLook.Shape.roundedSquare
    /// The bubble's size: its side as a share of the picture's shorter side (0.35 = 378 px on a 1080p video; Mari, 2026-12-15).
    public static let defaultCameraBubbleSize = 0.28
    public static let cameraBubbleSizeRange: ClosedRange<Double> = 0.1...0.4
    /// Gap between the bubble and the picture's edges, as a share of the picture's shorter side.
    public static let cameraBubbleEdgeGap = 0.04
    /// Rounded square: corner radius as a share of the bubble's side.
    public static let cameraRoundedSquareRadius = 0.22
    /// Border: width in pixels on a picture whose shorter side is 1080 (0 = none, the default, like the live bubble).
    public static let defaultCameraBorderWidth = 0.0
    public static let cameraBorderWidthRange: ClosedRange<Double> = 0...12
    public static let cameraBorderColor = RGBAColor(r: 1, g: 1, b: 1, a: 1)
    /// Soft shadow under the bubble: strength (0–1), blur and how far down (pixels on a 1080 picture).
    public static let defaultCameraShadow = 0.35
    public static let cameraShadowBlur = 28.0
    public static let cameraShadowOffset = 8.0
    /// How long the bubble glides into its corner after being dropped on the preview (seconds; preview only).
    public static let cameraSnapSeconds = 0.18

}

public struct GradientPreset: Sendable {
    public let name: String
    public let start: RGBAColor, end: RGBAColor
    public let angle: Double
}

public struct EasingPreset: Sendable {
    public let name: String
    public let transition: Double
    public let bounce: Double
}

public struct WallpaperPreset: Sendable {
    public let name: String
    /// Four colours, placed at the top-left, top-right, bottom-left and bottom-right.
    public let colors: [RGBAColor]
}

/// A colour with red, green, blue and alpha from 0 to 1.
public struct RGBAColor: Codable, Equatable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double
    public init(hex: UInt32) {
        self.init(r: Double((hex >> 16) & 255) / 255, g: Double((hex >> 8) & 255) / 255,
                  b: Double(hex & 255) / 255, a: 1)
    }
    public init(r: Double, g: Double, b: Double, a: Double) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }
}
