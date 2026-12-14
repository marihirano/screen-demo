import EditorCore
import SwiftUI

/// The sound wave inside a clip bar (C1): one thin bar per couple of points, mirrored around the middle,
/// in the label colour at low opacity, so you can see where someone talks and cut the silences.
/// Shows the clip's own part of the recording (its source moments), so it stays right after cuts and speed changes.
struct ClipWaveform: View {
    let wave: SoundWave
    let from: Double
    let to: Double
    let muted: (Int) -> Bool

    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 3, barW: CGFloat = 1.5
            let inset: CGFloat = 4
            let count = Int((size.width - 2 * inset) / step)
            let levels = wave.columns(from: from, to: to, count: count, muted: muted)
            guard !levels.isEmpty else { return }
            let mid = size.height / 2, maxH = size.height * Settings.soundWaveHeight / 2
            var path = Path()
            for (i, v) in levels.enumerated() where v > 0.01 {
                let h = max(0.5, CGFloat(v) * maxH)
                path.addRoundedRect(in: CGRect(x: inset + CGFloat(i) * step, y: mid - h, width: barW, height: 2 * h),
                                    cornerSize: CGSize(width: barW / 2, height: barW / 2))
            }
            ctx.fill(path, with: .color(Theme.clipLabel.opacity(Settings.soundWaveOpacity)))
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .allowsHitTesting(false)
    }
}
