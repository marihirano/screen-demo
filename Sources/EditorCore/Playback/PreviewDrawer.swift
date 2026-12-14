import MetalKit

/// Draws the preview: each screen refresh it takes the current video frame and runs it
/// through the shared FrameRenderer into the on-screen view.
@MainActor
public final class PreviewDrawer: NSObject, MTKViewDelegate {
    private let renderer: FrameRenderer
    private let playback: PlaybackController
    /// Read every frame, so edits show up immediately.
    public var project: Project?
    /// What to leave out while editing on the preview (crop handles, aiming a zoom).
    /// While playing, aiming a zoom shows the real zoom.
    public var mode: LayoutMode = .normal
    /// How many preview frames showed real video (used by the debug snapshot).
    public private(set) var videoFramesDrawn = 0
    /// The camera's video (C3), or nil when the project has none or its file is missing.
    public var cameraFrames: CameraFrames?
    /// While the bubble is dragged on the preview: its centre (fractions of the picture).
    public var cameraDragCenter: CGPoint? {
        didSet { if cameraDragCenter != nil { cameraSnap = nil } }
    }
    /// After a drop: where the bubble glides from, and when it started (preview only; export has no glide).
    private var cameraSnap: (from: CGPoint, start: CFTimeInterval)?
    /// How many preview frames drew the camera bubble (used by the debug snapshot).
    public private(set) var cameraFramesDrawn = 0

    public init(renderer: FrameRenderer, playback: PlaybackController) {
        self.renderer = renderer
        self.playback = playback
    }

    public func configure(_ view: MTKView) {
        view.device = renderer.context.device
        view.colorPixelFormat = MetalContext.pixelFormat
        view.framebufferOnly = true
        view.preferredFramesPerSecond = Settings.previewMaxFPS
        view.delegate = self
    }

    /// The bubble was dropped at `center`: it glides from there into its (newly set) corner.
    public func releaseCameraDrag(from center: CGPoint) {
        cameraDragCenter = nil
        cameraSnap = (center, CACurrentMediaTime())
    }

    /// The bubble's centre override for this frame: the drag, or the glide after a drop.
    private func cameraCenter(project: Project) -> CGPoint? {
        if let cameraDragCenter { return cameraDragCenter }
        guard let snap = cameraSnap, let target = FrameLayout.cameraBubbleRect(project: project) else { cameraSnap = nil; return nil }
        let f = (CACurrentMediaTime() - snap.start) / Settings.cameraSnapSeconds
        if f >= 1 { cameraSnap = nil; return nil }
        let e = 1 - pow(1 - f, 3)
        return CGPoint(x: snap.from.x + (target.midX - snap.from.x) * e, y: snap.from.y + (target.midY - snap.from.y) * e)
    }

    public nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { drawFrame(in: view) }
    }

    private func drawFrame(in view: MTKView) {
        guard let drawable = view.currentDrawable, let cb = renderer.makeCommandBuffer() else { return }
        if let project, let frame = playback.frameForDisplay() {
            let size = CGSize(width: CVPixelBufferGetWidth(frame.buffer), height: CVPixelBufferGetHeight(frame.buffer))
            // Animations (zoom) follow the playback clock, not the frame's own time: a 30 fps recording
            // would otherwise move the zoom in uneven steps on a 60 Hz screen. Export does the same (frame n / fps).
            let clock = playback.isPlaying && playback.displayClock.isFinite ? playback.displayClock : frame.time
            let outputTime = playback.timeMap?.outputTime(forSource: clock) ?? clock
            let m: LayoutMode = (mode == .withoutZoom && playback.isPlaying) ? .normal : mode
            let u = FrameLayout.uniforms(project: project, sourceSize: size, outputTime: outputTime,
                                         timeMap: playback.timeMap, mode: m)
            let cursor = FrameLayout.cursorUniforms(project: project, outputTime: outputTime, timeMap: playback.timeMap)
            // Camera step (C3): the camera frame for the same moment of the recording (camera time = recording time).
            var camera: (frame: CVPixelBuffer, uniforms: CameraUniforms)?
            if m != .wholeFrame, project.cameraLook.show, let frames = cameraFrames {
                let sourceNow = playback.timeMap?.sourceTime(forOutput: outputTime) ?? clock
                if let cf = frames.frame(at: sourceNow) {
                    let size = CGSize(width: CVPixelBufferGetWidth(cf), height: CVPixelBufferGetHeight(cf))
                    let ku = FrameLayout.cameraUniforms(project: project, cameraSize: size, center: cameraCenter(project: project))
                    if ku.isVisible { camera = (cf, ku); cameraFramesDrawn += 1 }
                }
            }
            renderer.encode(frame: frame.buffer, uniforms: u, cursor: cursor, camera: camera, backgroundImagePath: project.style.kind == .image ? project.style.imagePath : nil, into: drawable.texture, commandBuffer: cb)
            videoFramesDrawn += 1
        } else {
            renderer.encodeClear(Settings.previewSurround, into: drawable.texture, commandBuffer: cb)
        }
        cb.present(drawable)
        cb.commit()
    }
}
