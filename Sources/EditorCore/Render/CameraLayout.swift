import CoreGraphics
import simd

/// Numbers the shader needs to draw the camera bubble (C3). Layout must match `CameraUniforms` in Shaders.swift.
/// Positions and sizes are in pixels of the finished picture: the bubble sits on top of everything,
/// outside the zoom, so a zoom never moves or grows it.
public struct CameraUniforms: Equatable {
    public var rect: SIMD4<Float> = .zero      // xy = centre, zw = half width and height (picture pixels)
    public var shape: SIMD4<Float> = .zero     // corner radius, border width, shadow strength, shadow blur
    public var params: SIMD4<Float> = .zero    // x = drawn (1) or not (0), y = mirrored, z = shadow offset down
    public var source: SIMD4<Float> = .zero    // the part of the camera's picture shown (0–1, from the top-left)
    public var border: SIMD4<Float> = .zero    // border colour

    /// Nothing to draw (no camera, hidden, or its file is missing).
    public static let hidden = CameraUniforms()
    public init() {}

    public var isVisible: Bool { params.x > 0.5 }
}

extension FrameLayout {

    /// Where the bubble sits, as fractions of the picture (origin top-left), or nil when the project has no
    /// camera or the bubble is hidden. `center` (fractions) overrides the corner while it's being dragged.
    public static func cameraBubbleRect(project: Project, center: CGPoint? = nil) -> CGRect? {
        guard project.camera != nil, project.cameraLook.show else { return nil }
        let look = project.cameraLook
        let w = Double(project.output.width), h = Double(project.output.height)
        guard w > 0, h > 0 else { return nil }
        let short = min(w, h)
        let side = min(max(look.size, 0.02), 0.9) * short
        let gap = Settings.cameraBubbleEdgeGap * short
        var x: Double, y: Double
        if let center {
            // Kept fully inside the picture while dragging.
            x = min(max(Double(center.x) * w - side / 2, 0), w - side)
            y = min(max(Double(center.y) * h - side / 2, 0), h - side)
        } else {
            x = look.corner.isLeft ? gap : w - gap - side
            y = look.corner.isTop ? gap : h - gap - side
        }
        return CGRect(x: x / w, y: y / h, width: side / w, height: side / h)
    }

    /// Shader numbers for the bubble. `cameraSize` is the camera frame's size in pixels; the middle square of it
    /// is shown (a 16:9 camera loses its sides). `.hidden` when there's nothing to draw.
    public static func cameraUniforms(project: Project, cameraSize: CGSize, center: CGPoint? = nil) -> CameraUniforms {
        guard let r = cameraBubbleRect(project: project, center: center), let camera = project.camera,
              cameraSize.width > 0, cameraSize.height > 0 else { return .hidden }
        let look = project.cameraLook
        let w = Double(project.output.width), h = Double(project.output.height)
        let k = min(w, h) / 1080   // border and shadow sizes are written for a picture whose shorter side is 1080
        let side = Double(r.width) * w
        var u = CameraUniforms()
        u.rect = SIMD4(Float((Double(r.midX)) * w), Float(Double(r.midY) * h), Float(side / 2), Float(side / 2))
        let radius = look.shape == .circle ? side / 2 : side * Settings.cameraRoundedSquareRadius
        u.shape = SIMD4(Float(radius), Float(max(look.border, 0) * k), Float(min(max(look.shadow, 0), 1)), Float(Settings.cameraShadowBlur * k))
        u.params = SIMD4(1, camera.mirrored ? 1 : 0, Float(Settings.cameraShadowOffset * k), 0)
        let cw = Double(cameraSize.width), ch = Double(cameraSize.height)
        if cw >= ch {
            let f = ch / cw
            u.source = SIMD4(Float((1 - f) / 2), 0, Float(f), 1)
        } else {
            let f = cw / ch
            u.source = SIMD4(0, Float((1 - f) / 2), 1, Float(f))
        }
        let b = Settings.cameraBorderColor
        u.border = SIMD4(Float(b.r), Float(b.g), Float(b.b), Float(b.a))
        return u
    }
}
