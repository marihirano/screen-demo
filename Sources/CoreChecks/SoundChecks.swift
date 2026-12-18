import AVFoundation
import EditorCore
import Foundation

/// Sound (C1): a generated 6 s test video whose sound has beeps at known moments, edited with a deleted
/// clip and a 4× clip, then exported and listened to (sample by sample).
enum SoundChecks {
    static let rate = 48_000.0

    /// 1 kHz beeps (0.2 s) at 0.5, 2.5 and 4.5 s; a 440 Hz tone on both sides of the cut at 3.0–3.6;
    /// a beep inside the part that gets deleted.
    static func sound(_ t: Double) -> Double {
        func beep(_ at: Double) -> Bool { t >= at && t < at + 0.2 }
        if beep(0.5) || beep(2.5) || beep(4.5) || (t >= 3.2 && t < 3.4) { return 0.5 * sin(2 * .pi * 1000 * t) }
        if (t >= 2.8 && t < 3.05) || (t >= 3.55 && t < 3.9) { return 0.5 * sin(2 * .pi * 440 * t) }
        return 0
    }

    /// The whole sound track of a file as mono samples at 48 kHz.
    static func samples(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(out)
        reader.startReading()
        var all: [Float] = []
        while let b = out.copyNextSampleBuffer(), let block = b.dataBuffer {
            let n = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: n / 4)
            chunk.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }
            all += chunk
        }
        return all
    }

    static func rms(_ s: [Float], _ a: Double, _ b: Double) -> Double {
        let i = max(0, Int(a * rate)), j = min(s.count, Int(b * rate))
        guard j > i else { return 0 }
        return sqrt(s[i..<j].reduce(0) { $0 + Double($1 * $1) } / Double(j - i))
    }

    /// First moment after `from` where the sound gets loud.
    static func onset(_ s: [Float], after from: Double) -> Double? {
        let i = max(0, Int(from * rate))
        guard i < s.count, let k = s[i...].firstIndex(where: { abs($0) > 0.1 }) else { return nil }
        return Double(k) / rate
    }

    /// Pitch from zero crossings, in Hz.
    static func pitch(_ s: [Float], _ a: Double, _ b: Double) -> Double {
        let i = Int(a * rate), j = min(s.count, Int(b * rate))
        guard j > i + 1 else { return 0 }
        var crossings = 0
        for k in (i + 1)..<j where (s[k - 1] < 0) != (s[k] < 0) { crossings += 1 }
        return Double(crossings) / 2 / (b - a)
    }

    static func duration(_ url: URL, _ type: AVMediaType) async throws -> Double? {
        guard let t = try await AVURLAsset(url: url).loadTracks(withMediaType: type).first else { return nil }
        return try await t.load(.timeRange).duration.seconds
    }

    static func run(tmp: URL) async throws {
        StretchChecks.run()
        try await SoundJoinChecks.run(tmp: tmp)
        print("Sound (C1)")
        // Project file: the sound tracks' mute switches, and older files.
        do {
            let json = #"{"source":{"path":"/x.mov","width":10,"height":10,"duration":1},"timeline":{"clips":[],"audioTracks":[{"name":"Voice"}]}}"#
            let old = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
            check(old.timeline.audioTracks == [AudioTrack(index: 0, kind: .video)], "older files' sound slot opens (as an unmuted track)")
            let none = try JSONDecoder().decode(Project.self, from: Data(#"{"source":{"path":"/x.mov","width":10,"height":10,"duration":1}}"#.utf8))
            check(none.timeline.audioTracks.isEmpty && !none.timeline.isMuted(0), "files without sound settings play every track")
            var p = none
            p.timeline.audioTracks = [AudioTrack(index: 0, kind: .microphone), AudioTrack(index: 1, kind: .system)]
            p.timeline.setMuted(true, track: 1)
            let back = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(p))
            check(back.timeline.audioTracks == p.timeline.audioTracks && back.timeline.isMuted(1) && !back.timeline.isMuted(0),
                  "microphone / Mac sound tracks and mutes survive save and reopen")
            check(back.timeline.audioTrack(0).name == "Microphone" && back.timeline.audioTrack(1).name == "Mac sound", "tracks are named Microphone and Mac sound")
        }

        // Recording clock: sound that arrives late is still placed (or cut) by the moment it was recorded.
        do {
            var c = CaptureClock()
            c.begin(at: 10); c.pause(at: 12); c.resume(at: 13); c.pause(at: 15); c.resume(at: 15.5)
            check(c.pausedBefore(9) == nil && c.pausedBefore(11) == 0, "sound before the first frame is dropped; before a pause it isn't moved")
            check(c.pausedBefore(12.5) == nil && c.pausedBefore(15.2) == nil, "sound recorded during a pause is cut out")
            check(c.pausedBefore(13.5) == 1 && c.pausedBefore(16) == 1.5, "sound after pauses moves back by the paused time")
            c.pause(at: 17)
            check(c.pausedBefore(17.5) == nil && c.pausedBefore(16.9) == 1.5, "sound during the current pause is cut out")
        }

        let source = tmp.appendingPathComponent("sound.mov")
        try await TestVideo.make(at: source, width: 640, height: 360, seconds: 6, fps: 30, sound: sound)
        let info = try await VideoInfo.load(source)

        // Edits: clips 0–1.5, 1.5–3, [3–3.6 deleted], 3.6–5 at 4×, 5–6 → 1.5 + 1.5 + 0.35 + 1 = 4.35 s.
        var edited = Project(source: info.sourceVideo)
        edited.output.setMP4Height(720); edited.output.fps = 30
        for at in [1.5, 3.0, 3.6, 5.0] { edited.timeline.split(atOutput: at, sourceDuration: info.duration) }
        edited.timeline.deleteClip(2, sourceDuration: info.duration)
        edited.timeline.setRate(4, ofClip: 2, sourceDuration: info.duration)
        let map = TimeMap(project: edited, sourceDuration: info.duration)
        check(abs(map.outputDuration - 4.35) < 1e-6, "sound test edit is 4.35 s long")
        let joins = SoundMix.junctions(map).map { [$0.fadeIn, $0.fadeOut] }
        check(joins == [[false, false], [false, true], [true, false], [false, false]],
              "fades only where the video jumps (at the deleted part), not where a clip was only split")

        // Wave for the clip bars.
        let wave = try await SoundWave.load(source)
        check(wave.trackCount == 1, "sound wave reads the video's one sound track")
        let loud = wave.columns(from: 0.52, to: 0.68, count: 4, muted: { _ in false })
        let quiet = wave.columns(from: 1.0, to: 1.4, count: 4, muted: { _ in false })
        check(loud.allSatisfy { $0 > 0.7 } && quiet.allSatisfy { $0 == 0 }, "sound wave is high at a beep and flat in silence (\(loud), \(quiet))")
        check(wave.columns(from: 0, to: 1, count: 4, muted: { _ in true }).isEmpty, "a muted track draws no wave")

        // The rendered sound (what the preview plays and the export encodes): in the finished video's time.
        let asset = AVURLAsset(url: source)
        let decoded = try await SoundRender.decode(asset: asset)
        check(decoded.count == 1 && decoded[0].count > 280_000, "the sound track is read into memory")
        let rendered = SoundRender.render(tracks: decoded, timeline: edited.timeline, map: map, offset: info.start)
        check(rendered != nil && rendered![0].count == Int((4.35 * 48_000).rounded()) && rendered!.count == 2, "rendered sound is exactly as long as the finished video, in stereo")
        if let r = rendered {
            var report = "", ok = true
            for want in [0.5, 2.5, 3.225] {
                let got = onset(r[0], after: want - 0.06) ?? -1
                report += String(format: " %.3f→%.3f", want, got)
                if abs(got - want) > 0.02 { ok = false }
            }
            check(ok, "rendered beeps land at the right moments after a deleted clip and in a 4× clip (want→got:\(report))")
            let p4r = pitch(r[0], 3.25, 3.28)
            check(abs(p4r - 1000) < 150, "rendered 4× clip keeps the pitch (\(Int(p4r)) Hz)")
            check(r[0] == r[1], "a mono recording plays the same on both sides")
            // The preview plays this through a file: it must come back with the same length and sound.
            let previewFile = tmp.appendingPathComponent("preview-sound.caf")
            try SoundRender.writeFile(r, to: previewFile)
            let back = try await samples(previewFile)
            let backLen = try await duration(previewFile, .audio)
            check(backLen.map { abs($0 - 4.35) < 0.01 } == true && rms(back, 2.5, 2.7) > 0.2 && rms(back, 2.0, 2.4) < 0.01 && (onset(back, after: 2.44).map { abs($0 - 2.5) < 0.005 } ?? false),
                  "the preview's sound file reads back as long as the render, with the beep in the same place (\(backLen ?? -1) s)")
        }
        var mutedTL = edited.timeline; mutedTL.audioTracks = [AudioTrack(index: 0, kind: .microphone, muted: true)]
        check(SoundRender.render(tracks: decoded, timeline: mutedTL, map: map, offset: info.start) == nil, "a muted track renders nothing")
        // A sped-up FIRST clip used to be left unstretched in the export (an empty track's end time is invalid, not 0).
        var firstFast = Project(source: info.sourceVideo)
        firstFast.timeline.split(atOutput: 3.0, sourceDuration: info.duration)
        firstFast.timeline.setRate(2, ofClip: 0, sourceDuration: info.duration)
        let fastMap = TimeMap(project: firstFast, sourceDuration: info.duration)
        let fastSound = SoundRender.render(tracks: decoded, timeline: firstFast.timeline, map: fastMap, offset: info.start)
        check(fastSound.map { abs(Double($0[0].count) / 48_000 - 4.5) < 0.001 } == true, "a sped-up first clip is stretched too (3 s at 2× + 3 s = 4.5 s)")
        check(fastSound.flatMap { onset($0[0], after: 0.19) }.map { abs($0 - 0.25) < 0.02 } == true, "…and its beep (0.5 s) lands at 0.25 s")

        // Export.
        let out = tmp.appendingPathComponent("sound-edited.mp4")
        try await Exporter().export(project: edited, sourceURL: source, to: out) { _ in }
        let audioLen = try await duration(out, .audio), videoLen = try await duration(out, .video)
        check(audioLen.map { abs($0 - 4.35) < 0.05 } == true && videoLen.map { abs($0 - 4.35) < 0.05 } == true,
              "edited export has a sound track as long as the video (sound \(audioLen ?? -1), video \(videoLen ?? -1))")
        let s = try await samples(out)
        var syncReport = "", inSync = true
        for (src, want) in [(0.5, 0.5), (2.5, 2.5), (4.5, 3.225)] {
            let got = onset(s, after: want - 0.06) ?? -1
            syncReport += String(format: " %.3f→%.3f", want, got)
            if abs(got - want) > 0.02 || rms(s, want - 0.04, want - 0.012) > 0.03 { inSync = false }
            _ = src
        }
        check(inSync, "beeps land at the right moments after a deleted clip and in a 4× clip (want→got:\(syncReport))")
        let p4 = pitch(s, 3.25, 3.28)
        if false { print("   pitch windows:", [3.226, 3.232, 3.238, 3.244, 3.25].map { Int(pitch(s, $0, $0 + 0.012)) }, "rms", [3.22,3.23,3.24,3.25,3.26,3.27].map { String(format: "%.2f", rms(s, $0, $0 + 0.01)) }) }
        check(abs(p4 - 1000) < 150, "4× clip keeps the pitch: a 1 kHz beep is still ~1 kHz (\(Int(p4)) Hz)")
        let tone = rms(s, 2.88, 2.97)
        var dip = 1.0
        for k in 0..<40 { let a = 2.99 + Double(k) * 0.0005; dip = min(dip, rms(s, a, a + 0.002)) }
        check(tone > 0.2 && dip < 0.35 * tone, String(format: "a short fade at the cut, so it doesn't click (tone %.2f, lowest %.2f)", tone, dip))

        // Unedited: in sync and full length.
        let plain = tmp.appendingPathComponent("sound-plain.mp4")
        var pp = Project(source: info.sourceVideo); pp.output.setMP4Height(720); pp.output.fps = 30
        try await Exporter().export(project: pp, sourceURL: source, to: plain) { _ in }
        let ps = try await samples(plain)
        let plainLen = try await duration(plain, .audio)
        check(plainLen.map { abs($0 - 6) < 0.05 } == true && onset(ps, after: 4.44).map { abs($0 - 4.5) < 0.02 } == true,
              "unedited export: 6 s of sound, beeps where they were")

        // Voice level: the microphone defaults to +8 dB, others to 0; a set value wins; old files read fine.
        check(abs(AudioTrack(index: 0, kind: .microphone).effectiveGainDB - 8) < 1e-9 && AudioTrack(index: 1, kind: .system).effectiveGainDB == 0,
              "voice level defaults to +8 dB for the microphone only")
        let oldJSON = Data(#"{"index":0,"kind":"microphone","muted":false}"#.utf8)
        let oldTrack = try JSONDecoder().decode(AudioTrack.self, from: oldJSON)
        check(oldTrack.gainDB == nil && abs(oldTrack.gain - pow(10, 0.4)) < 1e-9, "a project saved before voice level opens with the default boost")
        var loudP = pp; loudP.timeline.audioTracks = [AudioTrack(index: 0, kind: .microphone, gainDB: 2)]
        let loudOut = tmp.appendingPathComponent("sound-loud.mp4")
        try await Exporter().export(project: loudP, sourceURL: source, to: loudOut) { _ in }
        let ls = try await samples(loudOut)
        let ratio = rms(ls, 4.52, 4.68) / max(rms(ps, 4.52, 4.68), 1e-9)
        check(abs(ratio - pow(10, 0.1)) < 0.05, String(format: "+2 dB voice level makes the export 1.26× louder (got %.2f×)", ratio))
        var boostP = pp; boostP.timeline.audioTracks = [AudioTrack(index: 0, kind: .microphone)]
        let boostOut = tmp.appendingPathComponent("sound-boost.mp4")
        try await Exporter().export(project: boostP, sourceURL: source, to: boostOut) { _ in }
        let bs = try await samples(boostOut)
        let peak = bs.map { abs($0) }.max() ?? 0
        check(peak < 0.8 * 2.512 * (ps.map { abs($0) }.max() ?? 1) && rms(bs, 4.52, 4.68) > 1.5 * rms(ps, 4.52, 4.68), String(format: "default +8 dB boost is louder and the limiter limiter holds the peaks well below a plain +8 dB (the encoder overshoots hard-gated test beeps; peak %.2f)", peak))
        check(SoundMix.limit(0.3) == 0.3 && SoundMix.limit(1.26) < 0.89 && SoundMix.limit(5) <= 0.89
              && SoundMix.limit(-1.26) == -SoundMix.limit(1.26) && SoundMix.limit(0.9) < SoundMix.limit(1.26), "soft limiter leaves quiet sound alone and rounds off loud peaks")

        // Muted: no sound track at all. GIF: never sound.
        var muted = pp; muted.timeline.setMuted(true, track: 0)
        let mutedOut = tmp.appendingPathComponent("sound-muted.mp4")
        try await Exporter().export(project: muted, sourceURL: source, to: mutedOut) { _ in }
        let mutedLen = try await duration(mutedOut, .audio)
        check(mutedLen == nil, "muting the only track exports a silent MP4")

        // A video with no sound still opens, draws no wave and exports silently (also checked under Export).
        let silent = tmp.appendingPathComponent("silent.mov")
        try await TestVideo.make(at: silent, width: 320, height: 180, seconds: 1, fps: 30)
        let silentWave = try await SoundWave.load(silent)
        let silentOut = tmp.appendingPathComponent("silent.mp4")
        let si = try await VideoInfo.load(silent)
        try await Exporter().export(project: Project(source: si.sourceVideo), sourceURL: silent, to: silentOut) { _ in }
        let silentLen = try await duration(silentOut, .audio)
        check(silentWave.trackCount == 0 && silentLen == nil, "a video without sound: no wave, silent export")
    }
}
