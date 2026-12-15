import AppKit
import AVFoundation
import EditorCore

/// The live camera bubble while recording (C2): a mirrored view of the camera, in the editor's default bubble shape
/// (rounded square, Mari 2026-12-15), with a soft shadow and no ring (Mari, 2026-12-14), at the bottom-left of the recorded display. Drag it anywhere. It's this app's window,
/// so it's left out of the screen recording; the editor draws the real bubble from the camera file (C3).
@MainActor
final class CameraBubble {
    private let panel: NSPanel
    /// Room around the bubble for its shadow.
    static let shadowPad: CGFloat = 20

    /// Corner radius for a bubble of side `d`: the same shape as the editor's default bubble.
    static func cornerRadius(_ d: CGFloat) -> CGFloat {
        Settings.defaultCameraShape == .circle ? d / 2 : d * CGFloat(Settings.cameraRoundedSquareRadius)
    }

    /// `session` nil shows the empty bubble (debug snapshot).
    init(session: AVCaptureSession?) {
        let d = CGFloat(Settings.cameraBubbleDiameter)
        let side = d + Self.shadowPad * 2
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar                 // above the area dimming, like the recording control
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false                  // the view draws its own shadow
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = BubbleView(frame: NSRect(x: 0, y: 0, width: side, height: side), diameter: d, session: session)
    }

    /// Bottom-left of the screen, above the Dock.
    func show(on screen: NSScreen) {
        let v = screen.visibleFrame
        let m = CGFloat(Settings.cameraBubbleMargin) - Self.shadowPad
        panel.setFrameOrigin(NSPoint(x: v.minX + m, y: v.minY + m))
        panel.orderFrontRegardless()
    }

    func close() { panel.orderOut(nil) }
    var contentView: NSView? { panel.contentView }
}

private final class BubbleView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    init(frame: NSRect, diameter d: CGFloat, session: AVCaptureSession?) {
        super.init(frame: frame)
        wantsLayer = true
        let circle = CGRect(x: (frame.width - d) / 2, y: (frame.height - d) / 2, width: d, height: d)

        let shadow = CALayer()
        shadow.frame = circle
        let radius = CameraBubble.cornerRadius(d)
        shadow.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: circle.size), cornerWidth: radius, cornerHeight: radius, transform: nil)
        shadow.shadowColor = NSColor.black.cgColor
        shadow.shadowOpacity = 0.35
        shadow.shadowRadius = 12
        shadow.shadowOffset = CGSize(width: 0, height: -5)
        layer?.addSublayer(shadow)

        // The picture, clipped to the bubble's shape. Empty (dark grey with a camera icon) until the camera's first frame.
        let clip = CALayer()
        clip.frame = circle
        clip.cornerRadius = radius
        clip.masksToBounds = true
        clip.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        if let icon = NSImage(systemSymbolName: "video.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 28, weight: .light)) {
            let tinted = NSImage(size: icon.size, flipped: false) { r in
                icon.draw(in: r); NSColor(white: 1, alpha: 0.35).set(); r.fill(using: .sourceAtop); return true
            }
            let iconLayer = CALayer()
            iconLayer.contents = tinted
            iconLayer.frame = CGRect(x: (d - icon.size.width) / 2, y: (d - icon.size.height) / 2, width: icon.size.width, height: icon.size.height)
            clip.addSublayer(iconLayer)
        }
        if let session {
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            preview.frame = CGRect(origin: .zero, size: circle.size)
            if Settings.defaultCameraMirror { preview.transform = CATransform3DMakeScale(-1, 1, 1) }   // like a mirror
            clip.addSublayer(preview)
        }
        layer?.addSublayer(clip)

        toolTip = "Drag to move. Only you see this bubble; the editor adds the camera to the video."
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Clicks outside the bubble go to whatever is underneath.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        let d = CGFloat(Settings.cameraBubbleDiameter), radius = CameraBubble.cornerRadius(d)
        let shape = CGRect(x: (bounds.width - d) / 2, y: (bounds.height - d) / 2, width: d, height: d)
        return CGPath(roundedRect: shape, cornerWidth: radius, cornerHeight: radius, transform: nil).contains(p) ? self : nil
    }
}
