import EditorCore
import SwiftUI

/// The Style panel's Sound tab (C1): one switch per sound track (Microphone / Mac sound, or "Video sound"
/// for an imported video). Muted = silent in the preview and the export. Undoable. Only shown when the video has sound.
struct SoundSection: View {
    @EnvironmentObject private var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s4) {
            ForEach(model.soundTracks, id: \.index) { track in
                PanelOnOff(title: track.name, icon: icon(track),
                           isOn: Binding(get: { !track.muted }, set: { on in model.setMuted(!on, track: track.index) }),
                           onWord: "On", offWord: "Muted")
                    .help(track.muted ? "\(track.name) is muted: it isn't heard in the preview or the export"
                                      : "Choose Muted to silence \(track.name.lowercased()) in the preview and the export")
            }
            if let mic = model.soundTracks.first(where: { $0.kind == .microphone }) {
                SliderRow(title: "Voice level", valueText: String(format: "%+.0f dB", mic.effectiveGainDB),
                          value: Binding(get: { mic.effectiveGainDB }, set: { model.setGain($0.rounded(), track: mic.index) }),
                          range: Settings.voiceGainRangeDB)
                    .disabled(mic.muted).opacity(mic.muted ? 0.45 : 1)
                    .help("Makes your voice louder or quieter in the preview and the export")
            }
        }
    }

    private func icon(_ t: AudioTrack) -> String {
        switch t.kind {
        case .microphone: return t.muted ? "mic.slash" : "mic"
        case .system: return t.muted ? "speaker.slash" : "speaker.wave.2"
        case .video: return t.muted ? "speaker.slash" : "speaker.wave.2"
        }
    }
}
