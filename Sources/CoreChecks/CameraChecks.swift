import AVFoundation
import EditorCore
import Foundation

/// Camera recording (C2), without a camera: made-up frame times go through the same gate and file writer the
/// app uses, with a pause in the middle, and the file is read back. Plus the project file with and without a camera.
enum CameraChecks {
    static func run(tmp: URL) async throws {
        print("Camera (C2)")
        func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

        // A recording that starts at host time 100 s, is paused from 102 to 103.5 and runs to 106:
        // 4.5 s of recording. The clock as it is at a given host time.
        func clock(at h: Double) -> CaptureClock {
            var c = CaptureClock()
            c.begin(at: 100)
            if h >= 102 { c.pause(at: 102) }
            if h >= 103.5 { c.resume(at: 103.5) }
            return c
        }
        let camHosts = stride(from: 99.9, to: 106, by: 1.0 / 30).map { $0 }

        // The gate alone.
        do {
            var gate = CameraFrameGate()
            var kept: [(host: Double, t: Double)] = []
            for h in camHosts { if let t = gate.accept(hostTime: h, clock: clock(at: h)) { kept.append((h, t)) } }
            check(kept.allSatisfy { $0.host >= 100 }, "camera frames before the first screen frame are dropped")
            check(!kept.contains { $0.host > 102 && $0.host < 103.5 }, "camera frames inside the pause are dropped")
            check(kept.first.map { $0.t >= 0 && $0.t < 1.0 / 30 } ?? false, "the first camera frame is at the recording's start")
            let gaps = zip(kept.dropFirst(), kept).map { $0.t - $1.t }
            check(gaps.allSatisfy { $0 > 0 && $0 <= 2.05 / 30 }, String(format: "camera time runs on across the pause, at most one frame skipped (largest step %.3f s)", gaps.max() ?? 0))
            check(near(Double(kept.count), 4.5 * 30, 2), "4.5 s of recording keeps about 135 camera frames (\(kept.count))")
            // The screen's frames use the same clock: host time − start − paused time so far.
            let after = kept.first { $0.host > 104 }!
            check(near(after.t, after.host - 100 - 1.5, 1e-9), "after the pause, a camera frame's time = the screen's time for that moment")
            let screenTime = clock(at: 105).videoTime(105)!
            check(near(clock(at: 105).sampleTime(105)!, screenTime, 1e-9), "camera and screen clocks agree at the same moment")

            // A frame filmed just before the pause but delivered after it began is still kept, in its place.
            var late = CameraFrameGate()
            var paused = clock(at: 101.5); paused.pause(at: 101.98)
            check(near(late.accept(hostTime: 101.97, clock: paused) ?? -1, 1.97, 1e-9), "a camera frame delivered late, after the pause began, keeps its place")
            check(late.accept(hostTime: 101.99, clock: paused) == nil, "a camera frame filmed during the pause is dropped")

            // A 60 fps camera is thinned to about 30.
            var fast = CameraFrameGate()
            var c = CaptureClock(); c.begin(at: 0)
            let fastKept = stride(from: 0.0, to: 2.0, by: 1.0 / 60).compactMap { fast.accept(hostTime: $0, clock: c) }
            check(near(Double(fastKept.count), 60, 2), "a 60 fps camera is recorded at about 30 fps (\(fastKept.count) frames in 2 s)")
        }

        // The file writer: made-up 640×360 frames at the same times, then read back.
        do {
            let url = tmp.appendingPathComponent("camera-check.mov")
            let writer = CameraFileWriter(fileURL: url)
            let pixels = try makePixels(width: 640, height: 360)
            var expected: [Double] = []
            for h in camHosts {
                if let t = writer.append(pixels, hostTime: h, clock: clock(at: h)) { expected.append(t) }
                try await Task.sleep(nanoseconds: 8_000_000)   // frames arrive over time, like a camera's (the encoder drops what it can't take)
            }
            // A crash mid-recording: the pieces written so far still open.
            let crashed = tmp.appendingPathComponent("camera-crashed.mov")
            try FileManager.default.copyItem(at: url, to: crashed)
            let partial = try? await AVURLAsset(url: crashed).load(.duration).seconds
            check((partial ?? 0) >= 2, String(format: "an unfinished camera file still opens (%.1f of 4.5 s kept)", partial ?? 0))

            writer.close()
            let take = await writer.finish(duration: 4.5, deviceName: "Test Camera")
            check(take?.width == 640 && take?.height == 360 && take?.file == "camera-check.mov" && take?.deviceName == "Test Camera",
                  "camera file keeps the camera's own size (640×360) and name")
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            check(near(duration, 4.5, 0.05) && near(take?.duration ?? 0, 4.5, 0.001), String(format: "camera file is as long as the recording (%.2f of 4.5 s)", duration))
            let track = try await asset.loadTracks(withMediaType: .video).first!
            let format = try await track.load(.formatDescriptions).first
            check(format.map { CMFormatDescriptionGetMediaSubType($0) == kCMVideoCodecType_HEVC } ?? false, "camera file is HEVC")
            let reader = try AVAssetReader(asset: asset)
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(out); reader.startReading()
            var times: [Double] = []
            while let b = out.copyNextSampleBuffer() { if b.numSamples > 0 { times.append(b.presentationTimeStamp.seconds) } }
            check(times.count == expected.count && expected.count >= 125, "every kept camera frame is in the file (\(times.count) of \(expected.count), of about 134)")
            check(zip(times, expected).allSatisfy { near($0, $1, 0.001) }, "camera frames are at their recording times in the file")

            // No frames at all (e.g. the camera never started): no file.
            let empty = CameraFileWriter(fileURL: tmp.appendingPathComponent("camera-empty.mov"))
            let none = await empty.finish(duration: 3, deviceName: "x")
            check(none == nil && !FileManager.default.fileExists(atPath: empty.fileURL.path), "a take with no camera frames leaves no camera file")
        }

        // The project file.
        do {
            let source = tmp.appendingPathComponent("cam-source.mov")
            try Data("x".utf8).write(to: source)
            var p = Project(source: SourceVideo(path: source.path, width: 1440, height: 900, duration: 4.5))
            p.camera = CameraRecording(width: 1920, height: 1080, duration: 4.5, deviceName: "FaceTime HD Camera")
            let package = tmp.appendingPathComponent("Cam.\(Settings.projectExtension)")
            try ProjectStore.save(p, sourceURL: source, to: package)
            try Data("camera".utf8).write(to: package.appendingPathComponent(Settings.cameraFileName))
            let back = try ProjectStore.load(from: package).project
            check(back.camera == p.camera && back.camera?.mirrored == true, "project with a camera survives save and reopen (mirrored by default)")
            check(ProjectStore.cameraURL(for: back, packageURL: package)?.lastPathComponent == Settings.cameraFileName, "the camera file is found inside the project")

            // Save As carries the camera file along.
            let moved = tmp.appendingPathComponent("Cam copy.\(Settings.projectExtension)")
            try ProjectStore.save(back, sourceURL: source, to: moved, carryingFilesFrom: package)
            check(ProjectStore.cameraURL(for: back, packageURL: moved) != nil, "Save As copies the camera file to the new project")

            // Missing camera file: the project still opens, only the camera is gone.
            try FileManager.default.removeItem(at: package.appendingPathComponent(Settings.cameraFileName))
            let missing = try? ProjectStore.load(from: package)
            check(missing?.project.camera != nil && ProjectStore.cameraURL(for: missing!.project, packageURL: package) == nil,
                  "a project whose camera file is missing still opens (camera reported missing)")
            var sneaky = back; sneaky.camera?.file = "../cam-source.mov"
            check(ProjectStore.cameraURL(for: sneaky, packageURL: package) == nil, "a camera file outside the project isn't used")

            // Without a camera: no "camera" entry at all.
            var plain = p; plain.camera = nil
            let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
            check(!json.contains("\"camera\""), "a project without a camera has no camera entry")
            let reopened = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
            check(reopened.camera == nil && reopened == plain, "a project without a camera survives save and reopen")

            // Older projects and damaged entries.
            let old = #"{"source":{"path":"/x.mov","width":10,"height":10,"duration":1},"cursor":{"version":1,"samples":[]}}"#
            check(try JSONDecoder().decode(Project.self, from: Data(old.utf8)).camera == nil, "older project (before C2) opens with no camera")
            let damaged = #"{"source":{"path":"/x.mov","width":10,"height":10,"duration":1},"camera":"oops"}"#
            check((try? JSONDecoder().decode(Project.self, from: Data(damaged.utf8)))?.camera == nil, "a damaged camera entry opens as no camera")
            let partial = #"{"source":{"path":"/x.mov","width":10,"height":10,"duration":1},"camera":{"width":1280,"height":720}}"#
            let pc = try JSONDecoder().decode(Project.self, from: Data(partial.utf8)).camera
            check(pc?.file == Settings.cameraFileName && pc?.width == 1280 && pc?.mirrored == true, "a camera entry with missing fields gets defaults")
        }

        // Settings for the encoder.
        let s = CameraFileWriter.videoSettings(width: 1920, height: 1080)
        let rate = (s[AVVideoCompressionPropertiesKey] as? [String: Any])?[AVVideoAverageBitRateKey] as? Int ?? 0
        check(s[AVVideoCodecKey] as? AVVideoCodecType == .hevc && rate > 6_000_000 && rate < 12_000_000,
              "a 1080p camera is recorded as HEVC at about 8 Mbit/s (\(rate / 1_000_000) Mbit/s)")
    }

    /// One grey 4:2:0 frame (IOSurface-backed, like a camera's).
    static func makePixels(width: Int, height: Int) throws -> CVPixelBuffer {
        var pb: CVPixelBuffer?
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs as CFDictionary, &pb)
        guard let pb else { throw CocoaError(.featureUnsupported) }
        CVPixelBufferLockBaseAddress(pb, [])
        for plane in 0..<CVPixelBufferGetPlaneCount(pb) {
            memset(CVPixelBufferGetBaseAddressOfPlane(pb, plane), 128, CVPixelBufferGetBytesPerRowOfPlane(pb, plane) * CVPixelBufferGetHeightOfPlane(pb, plane))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])
        return pb
    }
}
