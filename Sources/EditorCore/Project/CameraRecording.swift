import Foundation

/// The camera's own video (C2), recorded beside the screen. It lives inside the project package
/// (`file`, normally "camera.mov"), so it moves with the project. Its clock is the screen recording's:
/// a frame at camera-file time t was filmed at recording time t (pauses removed from both the same way).
/// The editor draws it as a bubble from C3 on; until then the project only knows it's there.
public struct CameraRecording: Codable, Equatable, Sendable {
    /// File name inside the project package.
    public var file: String
    /// The camera's own picture size (pixels) and the file's length (seconds; the same as the recording's).
    public var width: Int
    public var height: Int
    public var duration: Double
    /// The camera's name, e.g. "FaceTime HD Camera".
    public var deviceName: String
    /// Show it mirrored (the file is saved as the camera sees it). For the bubble in C3.
    public var mirrored: Bool

    public init(file: String = Settings.cameraFileName, width: Int, height: Int, duration: Double,
                deviceName: String, mirrored: Bool = Settings.defaultCameraMirror) {
        self.file = file; self.width = width; self.height = height; self.duration = duration
        self.deviceName = deviceName; self.mirrored = mirrored
    }

    enum CodingKeys: String, CodingKey { case file, width, height, duration, deviceName, mirrored }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        file = try c.decodeIfPresent(String.self, forKey: .file) ?? Settings.cameraFileName
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? "Camera"
        mirrored = try c.decodeIfPresent(Bool.self, forKey: .mirrored) ?? Settings.defaultCameraMirror
    }
}
