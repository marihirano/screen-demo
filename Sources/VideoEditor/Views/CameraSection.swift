import EditorCore
import SwiftUI

/// The Style panel's Camera tab (C3): only for recordings made with a camera. How the camera's bubble looks
/// and where it sits; the bubble can also be dragged on the preview (it snaps to the nearest corner).
struct CameraSection: View {
    @EnvironmentObject private var model: EditorModel
    private var look: CameraLook { model.project?.cameraLook ?? CameraLook() }
    private var mirrored: Bool { model.project?.camera?.mirrored ?? Settings.defaultCameraMirror }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s4) {
            if model.cameraFileURL == nil {
                HStack(alignment: .top, spacing: Theme.s2) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 12, weight: .light)).frame(width: 16).foregroundStyle(Theme.secondaryText)
                    PanelNote("The camera's video is missing from this project, so its bubble can't be shown.")
                }
            }
            PanelOnOff(title: "Show camera", isOn: Binding(get: { look.show }, set: { v in model.updateCameraLook { $0.show = v } }), onWord: "Show", offWord: "Hide")
            Group {
                VStack(alignment: .leading, spacing: Theme.s2) {
                    label("Shape")
                    ChoiceButtons(choices: CameraLook.Shape.allCases, isSelected: { look.shape == $0 },
                                  label: { $0 == .circle ? "Circle" : "Rounded square" }) { s in model.updateCameraLook { $0.shape = s } }
                }
                SliderRow(title: "Size", valueText: "\(Int((look.size * 100).rounded()))%",
                          value: binding(\.size), range: Settings.cameraBubbleSizeRange)
                VStack(alignment: .leading, spacing: Theme.s2) {
                    label("Position")
                    CornerPicker(selected: look.corner, aspect: aspect) { c in model.updateCameraLook { $0.corner = c } }
                }
                SliderRow(title: "Border", valueText: look.border < 0.5 ? "None" : "\(Int(look.border.rounded())) px",
                          value: binding(\.border), range: Settings.cameraBorderWidthRange)
                SliderRow(title: "Shadow", valueText: "\(Int((look.shadow * 100).rounded()))%",
                          value: binding(\.shadow), range: 0...1)
                PanelOnOff(title: "Mirror", isOn: Binding(get: { mirrored }, set: { model.setCameraMirrored($0) }), onWord: "On", offWord: "Off")
                    .help("Show the camera like a mirror (the recorded file isn't changed)")
            }
            .disabled(!look.show)
            .opacity(look.show ? 1 : 0.45)
        }
    }

    /// The video's own shape, so the position picker looks like the picture.
    private var aspect: CGFloat {
        guard let o = model.project?.output, o.height > 0 else { return 16 / 9 }
        return CGFloat(o.width) / CGFloat(o.height)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Theme.fontCallout).foregroundStyle(Theme.secondaryText)
    }

    private func binding(_ path: WritableKeyPath<CameraLook, Double>) -> Binding<Double> {
        Binding(get: { look[keyPath: path] }, set: { v in model.updateCameraLook { $0[keyPath: path] = v } })
    }
}

/// A small picture of the video with a dot in each corner: click one to put the bubble there.
/// The chosen corner shows a filled accent dot.
struct CornerPicker: View {
    let selected: CameraLook.Corner
    let aspect: CGFloat
    let pick: (CameraLook.Corner) -> Void
    @State private var hovered: CameraLook.Corner?

    var body: some View {
        // Full panel width, as tall as the video's shape asks for (capped for 9:16).
        FitPicture(aspect: aspect, maxHeight: Theme.cornerPickerMaxHeight) { picture }
    }

    private var picture: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.controlFill)
            RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline)
            ForEach(CameraLook.Corner.allCases, id: \.self) { c in
                let on = c == selected
                Button { pick(c) } label: {
                    Circle()
                        .fill(on ? Theme.accent : (hovered == c ? Theme.secondaryText : Theme.tertiaryText.opacity(0.6)))
                        .frame(width: on ? 14 : 10, height: on ? 14 : 10)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? c : (hovered == c ? nil : hovered) }
                .help(name(c))
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: Alignment(horizontal: isLeft(c) ? .leading : .trailing, vertical: isTop(c) ? .top : .bottom))
                .padding(Theme.s1)
            }
        }
    }

    private func isLeft(_ c: CameraLook.Corner) -> Bool { c == .topLeft || c == .bottomLeft }
    private func isTop(_ c: CameraLook.Corner) -> Bool { c == .topLeft || c == .topRight }
    private func name(_ c: CameraLook.Corner) -> String {
        switch c {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }
}

/// Gives its one child the video's shape: as wide as the panel allows, as tall as the shape asks for
/// (never above `maxHeight`; then it gets narrower and sits in the middle).
private struct FitPicture: Layout {
    let aspect: CGFloat
    let maxHeight: CGFloat

    private func fitted(_ width: CGFloat) -> CGSize {
        let h = min(width / aspect, maxHeight)
        return CGSize(width: h * aspect, height: h)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 200
        return CGSize(width: w, height: fitted(w).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = fitted(bounds.width)
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                              proposal: ProposedViewSize(size))
    }
}
