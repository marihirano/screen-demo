import AppKit
import SwiftUI
import EditorCore

/// For Claude's checks: launched with VET_SNAPSHOT=/path.png (and a video to open), the app
/// saves a picture of its window, logs whether the preview drew video, and quits.
/// The Metal preview itself shows as blank in this picture; only the layout around it is captured.
@MainActor
enum DebugSnapshot {
    private static let debugHighlight = RecordingHighlight()
    static func runIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["VET_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let model = EditorModel.shared
            // VET_SNAPSHOT_APPEARANCE=light|dark|system forces the look for this run only (nothing is saved).
            if let mode = ProcessInfo.processInfo.environment["VET_SNAPSHOT_APPEARANCE"] { Theme.AppearanceMode.apply(mode) }
            // VET_SNAPSHOT_SHAPE=wide|square|vertical picks the video's shape (same path as the Style panel's choice).
            if let raw = ProcessInfo.processInfo.environment["VET_SNAPSHOT_SHAPE"], let shape = VideoShape(rawValue: raw) {
                model.setOutput { $0.setShape(shape) }
            }
            // VET_SNAPSHOT_SPLIT=1 cuts once with the scissors tool at a third of the way and pins the blue line there.
            if ProcessInfo.processInfo.environment["VET_SNAPSHOT_SPLIT"] != nil, let map = model.timeMap {
                model.startCutMode()                       // same path as the scissors button
                model.cut(atOutput: map.outputDuration / 3)
                model.endCutMode()
                model.selectedClip = 1
            }
            // VET_SNAPSHOT_ZOOM=1 adds two zooms by the same path as dragging on the zoom track, and selects the second.
            let env = ProcessInfo.processInfo.environment
            if env["VET_SNAPSHOT_ZOOM"] != nil, let map = model.timeMap {
                let d = map.outputDuration
                model.addZoom(from: d * 0.08, to: d * 0.3)
                model.addZoom(from: d * 0.62, to: d * 0.45)
                model.updateZoom(1, group: "point") { $0.centerX = 0.7; $0.centerY = 0.35; $0.scale = 2 }
                model.setEditPoint(d * 0.5)
            }
            // VET_SNAPSHOT_CROP=1 crops to the middle and shows the crop handles.
            if env["VET_SNAPSHOT_CROP"] != nil {
                model.setCrop(CGRect(x: 0.15, y: 0.1, width: 0.6, height: 0.7))
                model.startCropMode()
            }
            // VET_SNAPSHOT_EXPORT=gif (or mp4) opens the export window with that format; it is saved as `…-sheet.png`.
            if let format = env["VET_SNAPSHOT_EXPORT"] {
                model.setOutput { $0.format = format == "gif" ? .gif : .mp4 }
                model.startExport()
            }
            // VET_SNAPSHOT_RECORD=hint|area|corner draws the area picker (`…-overlay.png`; corner = a 64 pt area
            // in the top-left corner, for QA's N1), shows the floating recording control (`…-panel.png`) as if
            // recording for 12 s, and draws the empty camera bubble (`…-bubble.png`).
            // VET_SNAPSHOT_DEVICES=1 lists two made-up cameras and microphones, with the first camera chosen.
            var panelView: NSView?
            var overlayView: NSView?
            var bubbleLayer: CALayer?
            if let kind = env["VET_SNAPSHOT_RECORD"] {   // "hint" = the drag hint, anything else = an area chosen
                let rec = RecordingController.shared
                rec.refreshDevices()
                if env["VET_SNAPSHOT_DEVICES"] != nil { rec.cameraID = "cam1"; rec.microphoneID = "mic2" }
                let area = kind == "corner" ? CGRect(x: 6, y: 30, width: 64, height: 64) : CGRect(x: 200, y: 150, width: 1280, height: 720)
                bubbleLayer = CameraBubble(session: nil).contentView?.layer
                rec.area = (CGMainDisplayID(), area)
                panelView = rec.debugControlPanelView()
                let size = NSScreen.main?.frame.size ?? CGSize(width: 1728, height: 1117)
                let v = AreaPicker.debugView(size: size, area: kind == "hint" ? nil : area)
                let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: 0), size: size), styleMask: .borderless, backing: .buffered, defer: false)
                w.contentView = v; w.orderBack(nil)
                overlayView = v
            }
            // VET_SNAPSHOT_CURSOR=1 opens the Style panel's Cursor tab and also draws the panel on its own
            // (`…-cursor.png`), at a fixed height so the pinned Reset button shows.
            var cursorView: NSView?
            var cameraView: NSView?
            if env["VET_SNAPSHOT_CURSOR"] != nil {
                model.styleTab = .cursor
                let host = NSHostingView(rootView: InspectorView().frame(width: Theme.panelWidth, height: 520)
                    .background(Theme.panelFill).environmentObject(model))
                let w = NSWindow(contentRect: NSRect(x: -2000, y: 0, width: Theme.panelWidth, height: 520), styleMask: .borderless, backing: .buffered, defer: false)
                w.contentView = host; w.orderBack(nil)
                cursorView = host
            }
            // VET_SNAPSHOT_CAMERA=1 opens the Style panel's Camera tab and draws the panel on its own (`…-camera.png`,
            // 640 pt tall so the pinned Reset button shows); =hidden switches the bubble off first, =square picks
            // the rounded square at the top right with a border. The .txt logs how many preview frames drew the bubble.
            if let cam = env["VET_SNAPSHOT_CAMERA"] {
                if cam == "hidden" { model.updateCameraLook { $0.show = false } }
                if cam == "square" { model.updateCameraLook { $0.shape = .roundedSquare; $0.corner = .topRight; $0.border = 4 } }
                model.styleTab = .camera
                let host = NSHostingView(rootView: InspectorView().frame(width: Theme.panelWidth, height: 640)
                    .background(Theme.panelFill).environmentObject(model))
                let w = NSWindow(contentRect: NSRect(x: -2600, y: 0, width: Theme.panelWidth, height: 640), styleMask: .borderless, backing: .buffered, defer: false)
                w.contentView = host; w.orderBack(nil)
                cameraView = host
            }
            // VET_SNAPSHOT_SOUND=1 draws the Style panel's General tab on its own, tall enough to show the Sound
            // section (`…-style.png`); VET_SNAPSHOT_SOUND=muted mutes the first track first.
            var styleView: NSView?
            if let sound = env["VET_SNAPSHOT_SOUND"] {
                if sound == "muted" { model.setMuted(true, track: 0) }
                model.styleTab = .general
                let host = NSHostingView(rootView: InspectorView().frame(width: Theme.panelWidth, height: 980)
                    .background(Theme.panelFill).environmentObject(model))
                let w = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: Theme.panelWidth, height: 980), styleMask: .borderless, backing: .buffered, defer: false)
                w.contentView = host; w.orderBack(nil)
                styleView = host
            }
            let busy = env["VET_SNAPSHOT_ZOOM"] != nil || env["VET_SNAPSHOT_CROP"] != nil || env["VET_SNAPSHOT_EXPORT"] != nil || env["VET_SNAPSHOT_RECORD"] != nil
            if !busy { model.playback.play() }
            DispatchQueue.main.asyncAfter(deadline: .now() + (env["VET_SNAPSHOT_EXPORT"] != nil || env["VET_SNAPSHOT_RECORD"] != nil ? 5 : 1)) {
                if let sheet = NSApp.windows.first(where: { $0.isSheet && $0.isVisible })?.contentView?.superview,
                   let rep = sheet.bitmapImageRepForCachingDisplay(in: sheet.bounds) {
                    sheet.cacheDisplay(in: sheet.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-sheet.png"))
                }
                if let v = overlayView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-overlay.png"))
                }
                if let v = cursorView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-cursor.png"))
                }
                if let v = cameraView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-camera.png"))
                }
                if let v = styleView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-style.png"))
                }
                if let l = bubbleLayer, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(l.bounds.width * 2), pixelsHigh: Int(l.bounds.height * 2),
                                                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                   let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext {
                    ctx.setFillColor(NSColor(white: 0.55, alpha: 1).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
                    ctx.scaleBy(x: 2, y: 2)
                    l.render(in: ctx)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-bubble.png"))
                }
                if let v = panelView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-panel.png"))
                }
                // The window content, plus the top bar on its own (`…-top.png`).
                let content = NSApp.windows.first(where: { $0.isVisible && !$0.isSheet })?.contentView
                for (view, file) in [(content, path), (content?.superview, path + "-top.png")] {
                    guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
                }
                let win = NSApp.windows.first(where: { $0.isVisible && !$0.isSheet })
                let radius: Any = (win?.responds(to: Selector(("_cornerRadius"))) ?? false) ? (win?.value(forKey: "_cornerRadius") ?? "nil") : "n/a"
                let line = "radius=\(radius) tbstyle=\(win?.toolbarStyle.rawValue ?? -1) toolbar=\(String(describing: win?.toolbar.map { $0.items.count })) style=\(String(describing: win?.styleMask.rawValue)) shape=\(model.project?.output.shape.rawValue ?? "-") zooms=\(model.zooms.count) crop=\(String(describing: model.project?.crop)) project=\(model.project != nil) playing=\(model.playback.isPlaying) soundTracks=\(model.soundWave.trackCount) muted=\(model.project?.timeline.audioTracks.filter(\.muted).count ?? 0) time=\(model.playback.currentTime) videoFramesDrawn=\(model.drawer?.videoFramesDrawn ?? -1) camera=\(model.hasCamera) cameraFile=\(model.cameraFileURL != nil) cameraFramesDrawn=\(model.drawer?.cameraFramesDrawn ?? -1)\n"
                try? line.write(toFile: path + ".txt", atomically: true, encoding: .utf8)
                exit(0)   // quit without the save prompt (the snapshot may have made edits)
            }
        }
    }
}
