import AVFoundation
import Metal

/// Hands out the source frame to show at a given moment while reading a video forward:
/// the latest frame at or before that moment.
final class FrameFeeder {
    private let output: AVAssetReaderTrackOutput
    private var current: CMSampleBuffer?
    private var next: CMSampleBuffer?

    init(output: AVAssetReaderTrackOutput) {
        self.output = output
        current = output.copyNextSampleBuffer()
        next = output.copyNextSampleBuffer()
    }

    var hasFrames: Bool { current != nil }

    func frame(atSource time: Double, tolerance: Double) -> CVImageBuffer? {
        while let candidate = next, candidate.presentationTimeStamp.seconds <= time + tolerance {
            current = candidate
            next = output.copyNextSampleBuffer()
        }
        return current?.imageBuffer
    }
}

/// What both exports share: the project at its final size, a way to read source frames,
/// and a way to draw one finished frame into a pixel buffer with the preview's renderer.
final class RenderJob {
    let project: Project
    let info: VideoInfo
    let asset: AVAsset
    let track: AVAssetTrack
    let renderer: FrameRenderer
    let timeMap: TimeMap
    /// The edited sound for an MP4 (nil = silent).
    var sound: (AVComposition, AVAudioMix)?
    /// The camera's video (C3), when the project has a camera, its bubble is shown and its file was found.
    var camera: (asset: AVAsset, track: AVAssetTrack)?

    init(project: Project, info: VideoInfo, asset: AVAsset, track: AVAssetTrack) throws {
        guard let context = MetalContext.shared else { throw Exporter.ExportError.noGPU }
        self.project = project; self.info = info; self.asset = asset; self.track = track
        renderer = FrameRenderer(context: context)
        timeMap = TimeMap(project: project, sourceDuration: info.duration)
    }

    var fps: Double { Double(project.output.fps) }
    var frameCount: Int { max(1, Int((timeMap.outputDuration * fps).rounded())) }

    func makeReader(timeRange: CMTimeRange? = nil) throws -> (AVAssetReader, FrameFeeder) {
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw Exporter.ExportError.cannotRead(error.localizedDescription) }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: VideoInfo.decodeSettings)
        out.alwaysCopiesSampleData = false
        reader.add(out)
        if let timeRange { reader.timeRange = timeRange }
        guard reader.startReading() else { throw Exporter.ExportError.cannotRead(reader.error?.localizedDescription ?? "") }
        return (reader, FrameFeeder(output: out))
    }

    /// A reader for the camera's video (nil = no bubble). Camera-file time = recording time, so its range is
    /// the screen's range without the video track's own start.
    func makeCameraReader(timeRange: CMTimeRange? = nil) throws -> (AVAssetReader, FrameFeeder)? {
        guard let camera else { return nil }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: camera.asset) } catch { throw Exporter.ExportError.cannotRead(error.localizedDescription) }
        let out = AVAssetReaderTrackOutput(track: camera.track, outputSettings: VideoInfo.decodeSettings)
        out.alwaysCopiesSampleData = false
        reader.add(out)
        if let timeRange {
            reader.timeRange = CMTimeRange(start: CMTimeMaximum(.zero, timeRange.start - CMTime(seconds: info.start + 0.1, preferredTimescale: 600)),
                                           duration: timeRange.duration + CMTime(seconds: 0.2, preferredTimescale: 600))
        }
        guard reader.startReading() else { throw Exporter.ExportError.cannotRead(reader.error?.localizedDescription ?? "") }
        return (reader, FrameFeeder(output: out))
    }

    func sourceTime(forOutput t: Double) -> Double { info.start + timeMap.sourceTime(forOutput: t) }

    /// The camera frame for an output moment (the latest one at or before it; the first one before it starts).
    func cameraFrame(_ feeder: FrameFeeder?, outputTime t: Double) -> CVImageBuffer? {
        guard let feeder else { return nil }
        return feeder.frame(atSource: timeMap.sourceTime(forOutput: t), tolerance: 0.5 / fps)
    }

    /// Draws the frame for `outputTime` into `buffer` and starts the GPU. Wait on the returned command buffer.
    func render(frame: CVImageBuffer, camera cameraFrame: CVImageBuffer? = nil, outputTime: Double, into buffer: CVPixelBuffer) throws -> MTLCommandBuffer {
        guard let (target, targetRef) = renderer.texture(for: buffer, asTarget: true),
              let cb = renderer.makeCommandBuffer() else { throw Exporter.ExportError.cannotWrite("Couldn't prepare a frame.") }
        let size = CGSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
        let uniforms = FrameLayout.uniforms(project: project, sourceSize: size, outputTime: outputTime, timeMap: timeMap)
        let cursor = FrameLayout.cursorUniforms(project: project, outputTime: outputTime, timeMap: timeMap)
        let camera = cameraFrame.map { f in
            (f, FrameLayout.cameraUniforms(project: project, cameraSize: CGSize(width: CVPixelBufferGetWidth(f), height: CVPixelBufferGetHeight(f))))
        }
        renderer.encode(frame: frame, uniforms: uniforms, cursor: cursor, camera: camera,
                        backgroundImagePath: project.style.kind == .image ? project.style.imagePath : nil,
                        into: target, commandBuffer: cb)
        cb.addCompletedHandler { _ in _ = targetRef }
        cb.commit()
        return cb
    }
}
