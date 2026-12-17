import Foundation

/// One sound track of the recording (C1). The sound itself stays in the video file; this only says
/// what the track is and whether it's muted. `index` = its place among the file's audio tracks (0 = first).
public struct AudioTrack: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Recorded in the app from the microphone.
        case microphone
        /// Recorded in the app from the Mac's own sound (ScreenCaptureKit).
        case system
        /// Sound that came with an imported video.
        case video
    }
    public var index: Int
    public var kind: Kind
    public var muted: Bool
    /// Volume change in dB; nil = the default for this kind (`Settings.defaultVoiceGainDB` for the microphone, else 0).
    public var gainDB: Double?

    public init(index: Int, kind: Kind, muted: Bool = false, gainDB: Double? = nil) {
        self.index = index; self.kind = kind; self.muted = muted; self.gainDB = gainDB
    }

    /// The gain in dB that is actually applied.
    public var effectiveGainDB: Double { gainDB ?? (kind == .microphone ? Settings.defaultVoiceGainDB : 0) }
    /// The same as a volume multiplier.
    public var gain: Double { pow(10, effectiveGainDB / 20) }

    /// What the panel calls it.
    public var name: String {
        switch kind {
        case .microphone: return "Microphone"
        case .system: return "Mac sound"
        case .video: return index == 0 ? "Video sound" : "Video sound \(index + 1)"
        }
    }

    enum CodingKeys: String, CodingKey { case index, kind, muted, gainDB }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
        kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? .video
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        gainDB = try? c.decodeIfPresent(Double.self, forKey: .gainDB)
    }
}

extension Timeline {
    /// The entry for the file's audio track `index`, or a plain unmuted one if the project has none.
    public func audioTrack(_ index: Int) -> AudioTrack {
        audioTracks.first { $0.index == index } ?? AudioTrack(index: index, kind: .video)
    }

    public func isMuted(_ index: Int) -> Bool { audioTrack(index).muted }

    /// The volume multiplier for the file's audio track `index`.
    public func gain(_ index: Int) -> Double { audioTrack(index).gain }

    /// Sets the file's audio track `index` to `db` decibels (adds an entry if there isn't one).
    public mutating func setGain(_ db: Double, track index: Int) {
        if let i = audioTracks.firstIndex(where: { $0.index == index }) { audioTracks[i].gainDB = db }
        else { audioTracks.append(AudioTrack(index: index, kind: .video, gainDB: db)); audioTracks.sort { $0.index < $1.index } }
    }

    /// Mutes or unmutes the file's audio track `index` (adds an entry if there isn't one).
    public mutating func setMuted(_ muted: Bool, track index: Int) {
        if let i = audioTracks.firstIndex(where: { $0.index == index }) { audioTracks[i].muted = muted }
        else { audioTracks.append(AudioTrack(index: index, kind: .video, muted: muted)); audioTracks.sort { $0.index < $1.index } }
    }
}
