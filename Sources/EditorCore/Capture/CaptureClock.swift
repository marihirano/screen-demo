import Foundation

/// The recording's clock: host time (seconds) → seconds of the recorded video, with pauses cut out.
/// The video's frames and the cursor log both use it, so they line up exactly.
public struct CaptureClock: Equatable, Sendable {
    /// Host time of the first video frame (video time 0). Nil until the first frame arrives.
    public private(set) var start: Double?
    /// Time spent paused so far.
    public private(set) var pausedTotal: Double = 0
    /// Host time the current pause began, if paused.
    public private(set) var pausedAt: Double?
    /// Every finished pause (host times), so sound stamped just before a pause but delivered after it
    /// still lands in the right place (C1).
    public private(set) var pauses: [ClosedRange<Double>] = []

    public init() {}

    public var isPaused: Bool { pausedAt != nil }
    public var hasStarted: Bool { start != nil }

    /// Called with the first frame's time.
    public mutating func begin(at hostTime: Double) { if start == nil { start = hostTime } }

    public mutating func pause(at hostTime: Double) { if pausedAt == nil { pausedAt = hostTime } }

    public mutating func resume(at hostTime: Double) {
        guard let p = pausedAt else { return }
        pausedTotal += max(hostTime - p, 0)
        if hostTime > p { pauses.append(p...hostTime) }
        pausedAt = nil
    }

    /// Video time for a host time, or nil before the first frame or while paused.
    public func videoTime(_ hostTime: Double) -> Double? {
        guard let start, pausedAt == nil else { return nil }
        return max(hostTime - start - pausedTotal, 0)
    }

    /// For a sample stamped at `hostTime` (sound, which can arrive late): how much paused time comes before it,
    /// so its place in the video is `hostTime - start - that`. Nil before the first frame or inside a pause,
    /// so paused sound is cut exactly like paused video.
    public func pausedBefore(_ hostTime: Double) -> Double? {
        guard let start, hostTime >= start else { return nil }
        if let p = pausedAt, hostTime >= p { return nil }
        var total = 0.0
        for r in pauses {
            if r.contains(hostTime) { return nil }
            if r.upperBound <= hostTime { total += r.upperBound - r.lowerBound }
        }
        return total
    }

    /// Recording time for a sample stamped at `hostTime` (sound or a camera frame, which can arrive late),
    /// or nil if it falls before the first frame or inside a pause.
    public func sampleTime(_ hostTime: Double) -> Double? {
        guard let start, let paused = pausedBefore(hostTime) else { return nil }
        return hostTime - start - paused
    }

    /// Length of the recording so far (for the timer), counting up to `hostTime`.
    public func elapsed(_ hostTime: Double) -> Double {
        guard let start else { return 0 }
        let end = pausedAt ?? hostTime
        return max(end - start - pausedTotal, 0)
    }
}
