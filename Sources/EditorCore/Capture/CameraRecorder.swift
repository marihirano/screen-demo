import AVFoundation
import CoreMedia

/// Decides which camera frames are kept and where they go in the recording (C2). Pure maths, so it's checked
/// with made-up times. A frame is kept if it falls after the first screen frame and outside every pause, and
/// at least ¾ of a frame interval after the last kept one (a 60 fps camera is thinned to about 30).
/// Its time is the recording's time, so the camera file lines up with the screen file exactly.
public struct CameraFrameGate: Sendable {
    public let minInterval: Double
    public private(set) var last: Double?

    public init(fps: Double = Settings.cameraFPS) { minInterval = 1 / fps }

    /// The recording time for a frame stamped at `hostTime`, or nil to drop it.
    public mutating func accept(hostTime: Double, clock: CaptureClock) -> Double? {
        guard let t = clock.sampleTime(hostTime) else { return nil }
        if let last, t - last < minInterval * 0.75 { return nil }
        last = t
        return t
    }
}

/// Writes the camera's movie (C2): HEVC on the hardware encoder at the camera's own picture size, about 30 fps,
/// in short pieces like the screen file, so a crash keeps what was written. Each frame is put on the screen
/// recording's clock by `CameraFrameGate`, so camera-file time t = recording time t, pauses cut out the same way.
/// Not thread-safe: call from one queue. Kept apart from the camera itself so the checks can feed it made-up frames.
public final class CameraFileWriter: @unchecked Sendable {
    public let fileURL: URL
    public private(set) var gate = CameraFrameGate()
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    public private(set) var size: (width: Int, height: Int)?
    public private(set) var framesWritten = 0
    private var closed = false

    public init(fileURL: URL) { self.fileURL = fileURL }

    /// Adds a frame filmed at `hostTime` if the gate keeps it. Returns its recording time, or nil if dropped.
    @discardableResult
    public func append(_ pixels: CVPixelBuffer, hostTime: Double, clock: CaptureClock) -> Double? {
        guard !closed, let t = gate.accept(hostTime: hostTime, clock: clock) else { return nil }
        if writer == nil {
            do { try makeWriter(width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels)) }
            catch { closed = true; return nil }
        }
        guard let writer, writer.status == .writing, let input, let adaptor, input.isReadyForMoreMediaData,
              adaptor.append(pixels, withPresentationTime: CMTime(seconds: t, preferredTimescale: 6000)) else { return nil }
        framesWritten += 1
        return t
    }

    /// Made when the first frame arrives, so it has the camera's real size. Time 0 = the recording's start.
    private func makeWriter(width: Int, height: Int) throws {
        try? FileManager.default.removeItem(at: fileURL)
        let writer = try AVAssetWriter(outputURL: fileURL, fileType: .mov)
        writer.movieFragmentInterval = CMTime(seconds: Settings.recordingFragmentSeconds, preferredTimescale: 600)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: Self.videoSettings(width: width, height: height))
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw ScreenRecorder.RecorderError.writerFailed("The camera's encoder refused the settings.") }
        writer.add(input)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)   // before startWriting
        guard writer.startWriting() else { throw ScreenRecorder.RecorderError.writerFailed(writer.error?.localizedDescription ?? "") }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer; self.input = input; self.adaptor = adaptor
        size = (width, height)
    }

    /// HEVC at the camera's own size, ~30 fps.
    public static func videoSettings(width: Int, height: Int) -> [String: Any] {
        let megapixels = Double(width * height) / 1_000_000
        return [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(megapixels * Settings.cameraBitsPerMegapixel),
                AVVideoExpectedSourceFrameRateKey: Settings.cameraFPS,
                AVVideoMaxKeyFrameIntervalDurationKey: Settings.recordingFragmentSeconds,
                AVVideoAllowFrameReorderingKey: false,
            ] as [String: Any],
        ]
    }

    /// Stops taking frames (call on the writing queue), then `finish` finishes the file.
    public func close() { closed = true }

    /// Finishes the file as long as the screen recording (`duration` seconds). Nil if no frame was written
    /// (the file is removed then). Call after `close()`.
    public func finish(duration: Double, deviceName: String) async -> CameraRecording? {
        closed = true
        guard let writer, let input, let size, framesWritten > 0, writer.status == .writing else {
            writer?.cancelWriting()
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        input.markAsFinished()
        let end = max(duration, (gate.last ?? 0) + gate.minInterval)
        writer.endSession(atSourceTime: CMTime(seconds: end, preferredTimescale: 6000))
        await writer.finishWriting()
        guard writer.status == .completed else { return nil }
        return CameraRecording(file: fileURL.lastPathComponent, width: size.width, height: size.height,
                               duration: end, deviceName: deviceName)
    }

    public func discard() {
        closed = true
        writer?.cancelWriting()
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Records one camera (C2) through `CameraFileWriter`. `session` also feeds the live bubble on screen; it starts
/// during the countdown, but frames are only kept from the first screen frame on.
public final class CameraRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    public let session = AVCaptureSession()
    public let deviceName: String
    public var fileURL: URL { file.fileURL }

    private let queue = DispatchQueue(label: "video-editor.camera")
    private let clock: @Sendable () -> CaptureClock
    private let file: CameraFileWriter

    /// Nil if the camera isn't allowed, isn't connected, or can't be opened (the take then has no camera).
    public init?(deviceID: String, fileURL: URL, clock: @escaping @Sendable () -> CaptureClock) {
        guard CameraPermission.isGranted, let device = AVCaptureDevice(uniqueID: deviceID),
              let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        self.file = CameraFileWriter(fileURL: fileURL)
        self.clock = clock
        self.deviceName = device.localizedName
        super.init()
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else { session.commitConfiguration(); return nil }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        Self.preferFrameRate(Settings.cameraFPS, on: device)
    }

    /// Asks the camera for ~30 fps if it can do it (after the session has picked its format). Otherwise the
    /// gate thins faster cameras out, and slower ones keep their own rate.
    private static func preferFrameRate(_ fps: Double, on device: AVCaptureDevice) {
        guard device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= fps && fps <= $0.maxFrameRate }),
              (try? device.lockForConfiguration()) != nil else { return }
        let d = CMTime(value: 1, timescale: CMTimeScale(fps))
        device.activeVideoMinFrameDuration = d
        device.activeVideoMaxFrameDuration = d
        device.unlockForConfiguration()
    }

    /// Starts the camera (blocks for a moment, so it runs off the main thread).
    public func start() async { session.startRunning() }

    /// On `queue`. Stamps are on the capture session's clock; converted to host time like the microphone's.
    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard sampleBuffer.isValid, let pixels = sampleBuffer.imageBuffer else { return }
        var pts = sampleBuffer.presentationTimeStamp
        if let c = session.synchronizationClock { pts = CMSyncConvertTime(pts, from: c, to: CMClockGetHostTimeClock()) }
        file.append(pixels, hostTime: pts.seconds, clock: clock())
    }

    /// Stops the camera and finishes the file, as long as the screen recording. Nil if no frame was recorded.
    public func finish(duration: Double) async -> CameraRecording? {
        session.stopRunning()
        queue.sync { file.close() }
        return await file.finish(duration: duration, deviceName: deviceName)
    }

    /// Stops without keeping anything.
    public func discard() async {
        session.stopRunning()
        queue.sync { file.discard() }
    }
}

/// A camera or microphone the person can pick on the area card.
public struct CaptureDeviceChoice: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

/// The cameras and microphones connected now. Listing them needs no permission.
public enum CaptureDevices {
    public static func cameras() -> [CaptureDeviceChoice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
                                         mediaType: .video, position: .unspecified)
            .devices.map { CaptureDeviceChoice(id: $0.uniqueID, name: $0.localizedName) }
    }

    public static func microphones() -> [CaptureDeviceChoice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices.map { CaptureDeviceChoice(id: $0.uniqueID, name: $0.localizedName) }
    }

    /// The Mac's chosen input (System Settings › Sound › Input).
    public static var defaultMicrophoneID: String? { AVCaptureDevice.default(for: .audio)?.uniqueID }
}

/// Camera permission (System Settings › Privacy & Security › Camera).
public enum CameraPermission {
    public static var isGranted: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }
    /// True until the person has answered macOS's question once.
    public static var notAsked: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined }
    /// Shows macOS's own question the first time; later it just answers.
    public static func request() async -> Bool { await AVCaptureDevice.requestAccess(for: .video) }
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!
}
