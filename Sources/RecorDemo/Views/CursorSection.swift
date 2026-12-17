import EditorCore
import SwiftUI

/// The Style panel's Cursor tab: only for recordings made in the app (imported videos have no cursor log).
struct CursorSection: View {
    @EnvironmentObject private var model: EditorModel
    private var look: CursorLook { model.project?.cursorLook ?? CursorLook() }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s4) {
            VStack(alignment: .leading, spacing: Theme.s2) {
            Text("Style").font(Theme.fontCallout).foregroundStyle(Theme.secondaryText)
            ChoiceButtons(choices: CursorLook.Style.allCases, isSelected: { look.style == $0 },
                          label: { s in
                              switch s {
                              case .black: "Black"
                              case .white: "White"
                              case .dot: "Dot"
                              }
                          }) { s in model.updateCursorLook { $0.style = s } }
            }
            SliderRow(title: "Size", valueText: "\(Int((look.size * 100).rounded()))%",
                      value: binding(\.size), range: Settings.cursorSizeRange)
            SliderRow(title: "Smoothing", valueText: "\(Int((look.smoothing * 100).rounded()))%",
                      value: binding(\.smoothing), range: 0...1)
            SliderRow(title: "Motion blur", valueText: "\(Int((look.motionBlur * 100).rounded()))%",
                      value: binding(\.motionBlur), range: 0...1)
            VStack(alignment: .leading, spacing: Theme.s2) {
                Text("Clicks").font(Theme.fontCallout).foregroundStyle(Theme.secondaryText)
                ChoiceButtons(choices: CursorLook.ClickEffect.allCases, isSelected: { look.clickEffect == $0 },
                              label: { e in
                                  switch e {
                                  case .none: "None"
                                  case .circle: "Circle"
                                  case .ripple: "Ripple"
                                  }
                              }) { e in model.updateCursorLook { $0.clickEffect = e } }
            }
            PanelOnOff(title: "Hide when still", isOn: Binding(get: { look.hideWhenIdle }, set: { v in model.updateCursorLook { $0.hideWhenIdle = v } }),
                       onWord: "Hide", offWord: "Show")
            .help("Fade the cursor out after \(Int(Settings.cursorIdleSeconds)) seconds without moving; it fades back in just before it moves")
        }
    }

    private func binding(_ path: WritableKeyPath<CursorLook, Double>) -> Binding<Double> {
        Binding(get: { look[keyPath: path] }, set: { v in model.updateCursorLook { $0[keyPath: path] = v } })
    }
}

/// An on/off choice written as a small joined control, like Clicks: the label above, two words below
/// (e.g. Hide / Show). `onWord` is the one that means the setting is on.
struct PanelOnOff: View {
    let title: String
    var icon: String? = nil
    @Binding var isOn: Bool
    let onWord: String
    let offWord: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s2) {
            HStack(spacing: Theme.s2) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .light)).frame(width: 16)
                }
                Text(title).font(Theme.fontCallout)
            }
            .foregroundStyle(Theme.secondaryText)
            ChoiceButtons(choices: [true, false], isSelected: { isOn == $0 },
                          label: { $0 ? onWord : offWord }) { isOn = $0 }
        }
    }
}

/// Tabs under a panel's title (General / Cursor): the chosen one in the main text colour with a line
/// under it, the others in the secondary colour, all on a thin full-width line.
struct PanelTabs<Value: Hashable>: View {
    let tabs: [Value]
    @Binding var selected: Value
    let label: (Value) -> String

    var body: some View {
        HStack(alignment: .bottom, spacing: tabs.count > 3 ? Theme.s4 : Theme.s5) {
            ForEach(tabs, id: \.self) { t in
                let on = t == selected
                Button { selected = t } label: {
                    Text(label(t)).font(Theme.fontBody).lineLimit(1).fixedSize()
                        .foregroundStyle(on ? Color.primary : Theme.secondaryText)
                        .padding(.bottom, 10)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(on ? Color.primary : Color.clear).frame(height: 1.5)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .background(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}
