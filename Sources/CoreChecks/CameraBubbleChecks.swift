import AppKit
import AVFoundation
import EditorCore
import Foundation

/// The camera bubble in the editor (C3): placement per shape and corner, the project file, and real exports with a
/// made-up camera video whose colour says which moment it shows (grey = frame × 4) and which side is which.
enum CameraBubbleChecks {
    static func run(tmp: URL) async throws {
        print("Camera bubble (C3)")
        func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

        // Defaults.
        let d = CameraLook()
        check(d.show && d.shape == .roundedSquare && d.corner == .bottomLeft && d.size == 0.35 && d.border == 0 && d.shadow > 0,
              "default bubble: shown, rounded square, bottom-left, 35% of the shorter side, no border, soft shadow")

        // Placement in every shape and corner.
        var placed = true, report = ""
        for shape in VideoShape.allCases {
            var p = Project(source: SourceVideo(path: "/x.mov", width: 1440, height: 900, duration: 2))
            p.output.setShape(shape)
            p.camera = CameraRecording(width: 640, height: 360, duration: 2, deviceName: "Test")
            let w = Double(p.output.width), h = Double(p.output.height), short = min(w, h)
            for corner in CameraLook.Corner.allCases {
                p.cameraLook.corner = corner
                guard let r = FrameLayout.cameraBubbleRect(project: p) else { placed = false; continue }
                let x0 = Double(r.minX) * w, y0 = Double(r.minY) * h, x1 = Double(r.maxX) * w, y1 = Double(r.maxY) * h
                let side = Settings.defaultCameraBubbleSize * short, gap = Settings.cameraBubbleEdgeGap * short
                let left = corner == .topLeft || corner == .bottomLeft, top = corner == .topLeft || corner == .topRight
                let ok = near(x1 - x0, side, 0.5) && near(y1 - y0, side, 0.5)
                    && near(left ? x0 : w - x1, gap, 0.5) && near(top ? y0 : h - y1, gap, 0.5)
                if !ok { placed = false; report += " \(shape.rawValue)/\(corner.rawValue)" }
            }
        }
        check(placed, "bubble is a 35% square, the same gap from its corner's edges, in 16:9, 1:1 and 9:16 (wrong:\(report.isEmpty ? " none" : report))")

        var p = Project(source: SourceVideo(path: "/x.mov", width: 1440, height: 900, duration: 2))
        check(FrameLayout.cameraBubbleRect(project: p) == nil && !FrameLayout.cameraUniforms(project: p, cameraSize: CGSize(width: 640, height: 360)).isVisible,
              "no camera: no bubble")
        p.camera = CameraRecording(width: 640, height: 360, duration: 2, deviceName: "Test")
        p.cameraLook.shape = .circle; p.cameraLook.size = 0.2
        let cu = FrameLayout.cameraUniforms(project: p, cameraSize: CGSize(width: 640, height: 360))
        check(cu.isVisible && near(Double(cu.source.x), 140.0 / 640, 1e-6) && near(Double(cu.source.z), 360.0 / 640, 1e-6) && cu.params.y == 1,
              "the bubble shows the camera's middle square, mirrored by default")
        check(near(Double(cu.shape.x), 108, 0.01) && cu.shape.y == 0, "a circle's corner radius is half its side; no border by default")
        var hidden = p; hidden.cameraLook.show = false
        check(FrameLayout.cameraBubbleRect(project: hidden) == nil && !FrameLayout.cameraUniforms(project: hidden, cameraSize: CGSize(width: 640, height: 360)).isVisible,
              "hidden bubble isn't drawn")
        var zoomedLayout = p
        zoomedLayout.timeline.zooms = [ZoomSegment(range: TimeRange(start: 0, end: 2), centerX: 0.2, centerY: 0.8, scale: 3, transition: 0.2, bounce: 0)]
        let zu = FrameLayout.uniforms(project: zoomedLayout, sourceSize: CGSize(width: 1440, height: 900), outputTime: 1)
        check(zu.camera.z < 0.5 && FrameLayout.cameraUniforms(project: zoomedLayout, cameraSize: CGSize(width: 640, height: 360)) == cu,
              "a zoom doesn't move or grow the bubble")
        check(CameraLook.Corner.nearest(to: CGPoint(x: 0.8, y: 0.2)) == .topRight && CameraLook.Corner.nearest(to: CGPoint(x: 0.1, y: 0.9)) == .bottomLeft,
              "a dropped bubble snaps to the nearest corner")
        let dragged = FrameLayout.cameraBubbleRect(project: p, center: CGPoint(x: 1.2, y: 0.5))!
        check(near(Double(dragged.maxX), 1, 1e-9) && near(Double(dragged.midY), 0.5, 1e-9), "while dragged, the bubble stays inside the picture")

        // The project file.
        var styled = p
        styled.cameraLook.shape = .roundedSquare; styled.cameraLook.corner = .topRight; styled.cameraLook.size = 0.3
        styled.cameraLook.border = 6; styled.cameraLook.shadow = 0.1; styled.camera?.mirrored = false
        let back = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(styled))
        check(back.cameraLook == styled.cameraLook && back.camera?.mirrored == false, "camera style survives save and reopen")
        let old = #"{"source":{"path":"/x.mov","width":10,"height":10,"duration":1},"camera":{"width":1280,"height":720}}"#
        check(try JSONDecoder().decode(Project.self, from: Data(old.utf8)).cameraLook == CameraLook(), "a C2 project (no camera style) opens with the default bubble")
        let damaged = #"{"source":{"path":"/x.mov","width":10,"height":10,"duration":1},"camera":{"width":1280,"height":720},"cameraLook":{"shape":"hexagon","size":0.25}}"#
        let dl = try JSONDecoder().decode(Project.self, from: Data(damaged.utf8)).cameraLook
        check(dl.shape == Settings.defaultCameraShape && dl.size == 0.25, "an unknown bubble shape opens as the default shape, other values kept")
        let noCam = String(decoding: try JSONEncoder().encode(Project(source: p.source)), as: UTF8.self)
        check(!noCam.contains("cameraLook"), "a project without a camera has no camera style entry")

        // Real exports. Screen: the usual 1440×900 test video; camera: 640×360, 2 s at 30 fps.
        let source = tmp.appendingPathComponent("bubble-screen.mov")
        let cameraURL = tmp.appendingPathComponent("bubble-camera.mov")
        try await TestVideo.make(at: source, width: 1440, height: 900, seconds: 2, fps: 30)
        try await TestVideo.makeCamera(at: cameraURL, width: 640, height: 360, seconds: 2, fps: 30)
        let info = try await VideoInfo.load(source)

        // The preview's camera reader: forward, backward and far jumps.
        let frames = await CameraFrames.open(cameraURL)!
        var previewOK = true, previewR = ""
        for (t, n) in [(1.0, 30), (0.3, 9), (0.31, 9), (1.9, 57), (0.0, 0)] {
            let got = await frames.frameWaiting(at: t).map { greyLevel($0.buffer) } ?? -999
            previewR += String(format: " %.0f/%d", got, n * 4)
            if abs(got - Double(n * 4)) > 6 { previewOK = false }
        }
        check(previewOK, "the preview's camera reader finds the right frame going forward, back and jumping (grey got/expected:\(previewR))")

        func export(_ p: Project, _ name: String, camera: URL? = cameraURL) async throws -> NSBitmapImageRep {
            let url = tmp.appendingPathComponent(name + ".mp4")
            try await Exporter().export(project: p, sourceURL: source, cameraURL: camera, to: url) { _ in }
            return try await frame(url, 1, name)
        }
        func frame(_ url: URL, _ t: Double, _ name: String) async throws -> NSBitmapImageRep {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
            let (img, _) = try await g.image(at: CMTime(seconds: t, preferredTimescale: 600))
            if let dir = ProcessInfo.processInfo.environment["VET_CHECK_FRAME_DIR"] {
                try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent("camera-\(name)-\(String(format: "%.2f", t)).png"))
            }
            return NSBitmapImageRep(cgImage: img)
        }
        func rgb(_ r: NSBitmapImageRep, _ x: Double, _ y: Double) -> (Double, Double, Double) {
            let c = r.colorAt(x: Int(x), y: Int(y))!.usingColorSpace(.sRGB)!
            return (c.redComponent * 255, c.greenComponent * 255, c.blueComponent * 255)
        }
        func greenSide(_ c: (Double, Double, Double)) -> Bool { c.1 > 150 && c.2 < 60 }
        func blueSide(_ c: (Double, Double, Double)) -> Bool { c.2 > 150 && c.1 < 60 }
        func magenta(_ c: (Double, Double, Double)) -> Bool { abs(c.0 - 255) + c.1 + abs(c.2 - 255) < 90 }

        var base = Project(source: info.sourceVideo)
        base.camera = CameraRecording(width: 640, height: 360, duration: 2, deviceName: "Test")
        base.cameraLook.shape = .circle; base.cameraLook.size = 0.2
        // A 20% circle on 1920×1080: 216 px, 43.2 px from the left and bottom edges.
        let (bx, by, side) = (43.2, 1080 - 43.2 - 216, 216.0)
        // Rows of the bubble: mirroring is read in its top half, the moment (grey level) in its bottom half.
        let (cy, gy) = (by + side * 0.3, by + side * 0.75)

        // Framed + zoomed: the default look with a 2× zoom; the bubble is where it always is, mirrored.
        var zoomed = base
        zoomed.timeline.zooms = [ZoomSegment(range: TimeRange(start: 0, end: 2), centerX: 0.5, centerY: 0.5, scale: 2, transition: 0.2, bounce: 0)]
        let zr = try await export(zoomed, "zoomed")
        let leftQ = rgb(zr, bx + side * 0.25, cy), rightQ = rgb(zr, bx + side * 0.75, cy)
        check(blueSide(leftQ) && greenSide(rightQ), "framed + zoomed export draws the bubble in its corner, mirrored (left \(Int(leftQ.0)),\(Int(leftQ.1)),\(Int(leftQ.2)))")
        let zoomGrey = rgb(zr, bx + side * 0.5, gy).1
        let noBubble = try await export(zoomed, "zoomed-missing", camera: nil)
        let nb = rgb(noBubble, bx + side * 0.25, cy)
        check(!blueSide(nb) && !greenSide(nb), "a missing camera file exports without a bubble")

        var unmirrored = zoomed; unmirrored.camera?.mirrored = false
        let um = try await export(unmirrored, "unmirrored")
        check(greenSide(rgb(um, bx + side * 0.25, cy)) && blueSide(rgb(um, bx + side * 0.75, cy)), "mirror off shows the camera as it filmed")

        var off = zoomed; off.cameraLook.show = false
        let offR = try await export(off, "hidden")
        let hiddenPx = rgb(offR, bx + side * 0.25, cy)
        check(!blueSide(hiddenPx) && !greenSide(hiddenPx), "hidden bubble isn't exported")

        // Shapes and border, on a plain magenta background (wide padding keeps the video away from the bubble).
        var plain = base
        plain.style.kind = .solid; plain.style.background = RGBAColor(r: 1, g: 0, b: 1, a: 1); plain.style.padding = 25
        plain.cameraLook.shadow = 0
        let circle = try await export(plain, "circle")
        let cornerPt = (bx + side * 0.08, by + side * 0.08)
        let cc = rgb(circle, cornerPt.0, cornerPt.1)
        check(magenta(cc) && blueSide(rgb(circle, bx + side * 0.25, cy)),
              "circle: round edge (its bounding box's corner shows the background: \(Int(cc.0)),\(Int(cc.1)),\(Int(cc.2)))")
        // Grey levels in the plain (unedited) export, where output time = recording time, are the reference for which
        // camera frame shows (the video's colour handling shifts greys a little, so they're compared like for like).
        let reference = tmp.appendingPathComponent("circle.mp4")
        func refGrey(_ t: Double) async throws -> Double { rgb(try await frame(reference, t, "reference"), bx + side * 0.5, gy).1 }
        let r1 = try await refGrey(1.0), r0 = try await refGrey(0.0), rNext = try await refGrey(1.0 + 1.0 / 30)
        check(r1 > r0 + 60 && rNext > r1 + 2, String(format: "the bubble's grey steps with each camera frame (start %.0f, 1 s %.0f, next frame %.0f)", r0, r1, rNext))
        check(abs(zoomGrey - r1) < 2.5, String(format: "with a zoom, the bubble shows the camera at the same moment as the screen (grey %.0f, expected %.0f)", zoomGrey, r1))
        var square = plain; square.cameraLook.shape = .roundedSquare; square.cameraLook.border = 8
        let sq = try await export(square, "square")
        let sqCorner = rgb(sq, cornerPt.0 + 4, cornerPt.1 + 4)
        check(!magenta(sqCorner), "rounded square fills its corners (except the rounding)")
        let edge = rgb(sq, bx + 3, cy)
        check(edge.0 > 220 && edge.1 > 220 && edge.2 > 220, String(format: "border: white just inside the edge (%.0f,%.0f,%.0f)", edge.0, edge.1, edge.2))
        check(magenta(rgb(sq, bx - 4, cy)), "no shadow: background right outside the bubble")

        // Timing through cuts and speed: split at 0.5 and 1.0, delete the first part, the last part at 4×.
        // Output 0.2 s → recording 0.7 s (camera frame 21); output 0.6 s → recording 1.4 s (frame 42).
        var edited = plain
        edited.timeline.split(atOutput: 0.5, sourceDuration: info.duration)
        edited.timeline.split(atOutput: 1.0, sourceDuration: info.duration)
        edited.timeline.deleteClip(0, sourceDuration: info.duration)
        edited.timeline.setRate(4, ofClip: 1, sourceDuration: info.duration)
        let editedURL = tmp.appendingPathComponent("bubble-edited.mp4")
        try await Exporter().export(project: edited, sourceURL: source, cameraURL: cameraURL, to: editedURL) { _ in }
        var timingOK = true, timingR = ""
        for (t, n) in [(0.2, 21), (0.6, 42), (0.05, 16)] {
            let r = try await frame(editedURL, t, "edited")
            let got = rgb(r, bx + side * 0.5, gy).1, want = try await refGrey(Double(n) / 30)
            timingR += String(format: " %.0f/%.0f", got, want)
            if abs(got - want) > 2.5 { timingOK = false }
        }
        check(timingOK, "the bubble follows a deleted clip and a 4× clip (grey got/expected:\(timingR))")

        // 9:16 with no background: bottom-left of the tall picture, over the black bar.
        var tall = base
        tall.output.setShape(.vertical); tall.style.kind = .none
        let tr = try await export(tall, "tall-none")
        let (tx, ty) = (43.2, 1920 - 43.2 - 216.0)
        let tallIn = rgb(tr, tx + side * 0.25, ty + side * 0.3), tallOut = rgb(tr, 600, ty + side * 0.3)
        check(blueSide(tallIn) && tallOut.0 + tallOut.1 + tallOut.2 < 40, "9:16 with no background: the bubble sits at the bottom-left over the black bar")

        // A GIF has the bubble too.
        var gif = plain; gif.output.format = .gif
        let gifURL = tmp.appendingPathComponent("bubble.gif")
        try await Exporter().export(project: gif, sourceURL: source, cameraURL: cameraURL, to: gifURL) { _ in }
        if let img = NSImage(contentsOf: gifURL), let rep = img.representations.first as? NSBitmapImageRep {
            let k = Double(rep.pixelsHigh) / 1080
            let c = rgb(rep, (bx + side * 0.25) * k, cy * k)
            check(blueSide(c), "GIF export draws the bubble too")
        } else { check(false, "GIF export draws the bubble too (couldn't read the GIF)") }

        // A demo project for the app's snapshots: VET_CAMERA_DEMO=<folder>.
        if let dir = ProcessInfo.processInfo.environment["VET_CAMERA_DEMO"] {
            let folder = URL(fileURLWithPath: dir)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let screen = folder.appendingPathComponent("camera-demo-screen.mov")
            try? FileManager.default.removeItem(at: screen)
            try FileManager.default.copyItem(at: source, to: screen)
            let package = folder.appendingPathComponent("Camera demo.\(Settings.projectExtension)")
            try? FileManager.default.removeItem(at: package)
            var demo = base; demo.source.path = screen.path
            try ProjectStore.save(demo, sourceURL: screen, to: package)
            try FileManager.default.copyItem(at: cameraURL, to: package.appendingPathComponent(Settings.cameraFileName))
            print("  (demo project with a camera: \(package.path))")
        }
    }

    /// Grey level of a BGRA camera frame in its bottom half (green channel, middle).
    static func greyLevel(_ pb: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let x = CVPixelBufferGetWidth(pb) / 2, y = CVPixelBufferGetHeight(pb) * 3 / 4
        let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
        return Double(base[y * CVPixelBufferGetBytesPerRow(pb) + x * 4 + 1])
    }
}
