import AppKit
import AVFoundation
import EditorCore

/// The live camera bubble while recording (C2): a round, mirrored view of the camera with a thin white ring
/// and a soft shadow, at the bottom-left of the recorded display. Drag it anywhere. It's this app's window,
/// so it's left out of the screen recording; the editor draws the real bubble from the camera file (C3).
@MainActor
final class CameraBubble {
    private let panel: NSPanel
    /// Room around the circle for its shadow.
    static let shadowPad: CGFloat = 20

    /// `session` nil shows the empty bubble (debug snapshot).
    init(session: AVCaptureSession?) {
        let d = CGFloat(Settings.cameraBubbleDiameter)
        let side = d + Self.shadowPad * 2
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar                 // above the area dimming, like the recording control
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false                  // the view draws its own round shadow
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
        shadow.shadowPath = CGPath(ellipseIn: CGRect(origin: .zero, size: circle.size), transform: nil)
        shadow.shadowColor = NSColor.black.cgColor
        shadow.shadowOpacity = 0.35
        shadow.shadowRadius = 12
        shadow.shadowOffset = CGSize(width: 0, height: -5)
        layer?.addSublayer(shadow)

        // The picture, clipped to a circle. Empty (dark grey with a camera icon) until the camera's first frame.
        let clip = CALayer()
        clip.frame = circle
        clip.cornerRadius = d / 2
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

        let ring = CAShapeLayer()
        let w = CGFloat(Settings.cameraBubbleRingWidth)
        ring.path = CGPath(ellipseIn: circle.insetBy(dx: w / 2, dy: w / 2), transform: nil)
        ring.fillColor = nil
        ring.strokeColor = NSColor(white: 1, alpha: 0.9).cgColor
        ring.lineWidth = w
        layer?.addSublayer(ring)
        toolTip = "Drag to move. Only you see this bubble; the editor adds the camera to the video."
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Clicks outside the circle go to whatever is underneath.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        let c = CGPoint(x: bounds.midX, y: bounds.midY), r = CGFloat(Settings.cameraBubbleDiameter) / 2
        return hypot(p.x - c.x, p.y - c.y) <= r ? self : nil
    }
}
