import AppKit
import SwiftUI

/// Shown when nothing is open (Mari's mockup, 2026-12-17): one Start recording button and
/// "or drag and drop a video" under it. Files can also be opened with File › Open….
/// The dashed drop area only shows while a file is dragged over the window.
struct EmptyStateView: View {
    @EnvironmentObject private var recorder: RecordingController
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: Theme.emptyStateLineGap) {
            Button { recorder.showSetup() } label: {
                HStack(spacing: Theme.emptyStateIconGap) {
                    Image(systemName: "record.circle")
                    Text("Start recording")
                }
            }
            .buttonStyle(PrimaryButtonStyle(horizontalPadding: Theme.emptyStateButtonPaddingH,
                                            verticalPadding: Theme.emptyStateButtonPaddingV))
            .help("Record an area of the screen (\(GlobalHotKey.label) starts and stops it from any app)")
            Text(isTargeted ? "Drop to open" : "or drag and drop a video")
                .font(Theme.fontBody)
                .foregroundStyle(Color.primary.opacity(Theme.emptyStateLineOpacity))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: Theme.radiusLarge)
                .strokeBorder(isTargeted ? Theme.accent : Color.clear,
                              style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
                .background(RoundedRectangle(cornerRadius: Theme.radiusLarge).fill(Theme.accent.opacity(isTargeted ? 0.08 : 0)))
                .padding(EdgeInsets(top: 0, leading: Theme.s5, bottom: Theme.s5, trailing: Theme.s5))   // touches the top bar (Mari)
        )
        .animation(.easeOut(duration: 0.15), value: isTargeted)
    }
}
