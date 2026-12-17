import EditorCore
import SwiftUI

/// The Style panel's Sound section (C1): one switch per sound track (Microphone / Mac sound, or "Video sound"
/// for an imported video). Off = muted in the preview and the export. Undoable. Only shown when the video has sound.
struct SoundSection: View {
    @EnvironmentObject private var model: EditorModel

    var body: some View {
        PanelSection("Sound") {
            ForEach(model.soundTracks, id: \.index) { track in
                HStack(spacing: Theme.s2) {
                    Image(systemName: icon(track)).font(.system(size: 12, weight: .light)).frame(width: 16)
                        .foregroundStyle(Theme.secondaryText)
                    Text(track.name).font(Theme.fontCallout).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    PanelSwitch(isOn: Binding(get: { !track.muted }, set: { on in model.setMuted(!on, track: track.index) }))
                        .accessibilityLabel(track.name)
                }
                .help(track.muted ? "\(track.name) is muted: it isn't heard in the preview or the export"
                                  : "Switch off to mute \(track.name.lowercased()) in the preview and the export")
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
