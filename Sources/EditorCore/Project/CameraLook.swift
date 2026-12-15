import CoreGraphics
import Foundation

/// How the camera's bubble is drawn over the finished picture (C3). Saved as `cameraLook` in project.json;
/// every field has a default, so older projects open with the default bubble. Mirroring is kept with the
/// camera itself (`CameraRecording.mirrored`). Only used when the project has a camera.
public struct CameraLook: Codable, Equatable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable { case circle, roundedSquare }
    /// Which corner of the picture the bubble sits in.
    public enum Corner: String, Codable, CaseIterable, Sendable {
        case topLeft, topRight, bottomLeft, bottomRight
        var isLeft: Bool { self == .topLeft || self == .bottomLeft }
        var isTop: Bool { self == .topLeft || self == .topRight }

        /// The corner a point (fractions of the picture, from the top-left) is nearest to.
        public static func nearest(to p: CGPoint) -> Corner {
            switch (p.x < 0.5, p.y < 0.5) {
            case (true, true): return .topLeft
            case (false, true): return .topRight
            case (true, false): return .bottomLeft
            case (false, false): return .bottomRight
            }
        }
    }

    /// Draw the bubble at all.
    public var show: Bool = true
    public var shape: Shape = Settings.defaultCameraShape
    /// The bubble's side as a share of the picture's shorter side.
    public var size: Double = Settings.defaultCameraBubbleSize
    public var corner: Corner = .bottomLeft
    /// White border width, pixels on a picture whose shorter side is 1080 (0 = none).
    public var border: Double = Settings.defaultCameraBorderWidth
    /// Strength of the soft shadow under it (0–1).
    public var shadow: Double = Settings.defaultCameraShadow

    public init() {}

    enum CodingKeys: String, CodingKey { case show, shape, size, corner, border, shadow }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CameraLook()
        show = (try? c.decodeIfPresent(Bool.self, forKey: .show)) ?? d.show
        shape = (try? c.decodeIfPresent(Shape.self, forKey: .shape)) ?? d.shape
        size = (try? c.decodeIfPresent(Double.self, forKey: .size)) ?? d.size
        corner = (try? c.decodeIfPresent(Corner.self, forKey: .corner)) ?? d.corner
        border = (try? c.decodeIfPresent(Double.self, forKey: .border)) ?? d.border
        shadow = (try? c.decodeIfPresent(Double.self, forKey: .shadow)) ?? d.shadow
    }
}
