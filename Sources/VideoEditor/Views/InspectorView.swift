import EditorCore
import SwiftUI

/// The panel on the right: background, padding, corners and shadow. Every change shows in the preview at once.
struct InspectorView: View {
    @EnvironmentObject private var model: EditorModel

    private var style: FrameStyle { model.project?.style ?? FrameStyle() }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Title and tabs stay put; only what's under them scrolls.
            VStack(alignment: .leading, spacing: Theme.s5) {
                PanelHeader(title: "Style")
                if tabs.count > 1 {
                    PanelTabs(tabs: tabs, selected: $model.styleTab) { t in
                        switch t {
                        case .general: "General"
                        case .cursor: "Cursor"
                        case .camera: "Camera"
                        case .sound: "Sound"
                        }
                    }
                }
            }
            .padding([.horizontal, .top], Theme.panelPadding)
            .frame(width: Theme.panelWidth, alignment: .leading)
            if model.hasCursorData && model.styleTab == .cursor {
                PanelScaffold {
                    CursorSection()
                } footer: {
                    Button("Reset cursor style") { model.updateCursorLook { $0 = CursorLook() } }
                        .buttonStyle(QuietButtonStyle(fullWidth: true))
                }
            } else if !model.soundTracks.isEmpty && model.styleTab == .sound {
                PanelScaffold { SoundSection() }
            } else if model.hasCamera && model.styleTab == .camera {
                PanelScaffold {
                    CameraSection()
                } footer: {
                    Button("Reset camera style") { model.resetCameraLook() }
                        .buttonStyle(QuietButtonStyle(fullWidth: true))
                }
            } else {
                general
            }
        }
    }

    /// General, then Camera (recordings with a camera), Sound (videos with sound) and Cursor (recordings made in the app).
    private var tabs: [EditorModel.StyleTab] {
        [.general] + (model.hasCamera ? [.camera] : []) + (model.soundTracks.isEmpty ? [] : [.sound]) + (model.hasCursorData ? [.cursor] : [])
    }

    private var general: some View {
        PanelScaffold {
            PanelSection("Background") { backgroundControls }
            // With no background there's no frame, so its padding, corners and shadow don't apply.
            if style.drawsFrame {
                PanelSection("Frame") {
                    slider("Padding", value: \.padding, range: Settings.paddingRange, unit: "%")
                    slider("Corners", value: \.cornerRadius, range: Settings.cornerRadiusRange, unit: " px")
                }
                PanelSection("Shadow") {
                    slider("Opacity", value: \.shadowOpacity, range: Settings.shadowOpacityRange, unit: "", scale: 100, suffix: "%")
                    slider("Blur", value: \.shadowBlur, range: Settings.shadowBlurRange, unit: " px")
                    slider("Distance", value: \.shadowOffset, range: Settings.shadowOffsetRange, unit: " px")
                }
            }
            Button("Reset style") { model.updateStyle { $0 = FrameStyle() } }
                .buttonStyle(QuietButtonStyle(fullWidth: true))
        }
    }

    // MARK: Background

    @ViewBuilder private var backgroundControls: some View {
        ChoiceButtons(choices: [BackgroundKind.gradient, .wallpaper, .solid, .image, .none],
                      isSelected: { style.kind == $0 },
                      label: { k in
                          switch k {
                          case .wallpaper: "Wallpaper"
                          case .gradient: "Gradient"
                          case .solid: "Color"
                          case .image: "Image"
                          case .none: "None"
                          }
                      }) { k in model.updateStyle { $0.kind = k } }

        switch style.kind {
        case .wallpaper:
            swatchGrid(columns: 4) {
                ForEach(Array(Settings.wallpapers.enumerated()), id: \.offset) { i, w in
                    swatch(selected: style.wallpaper == i, name: w.name,
                           fill: AnyShapeStyle(Color.clear), image: WallpaperSwatch.image(w)) {
                        model.updateStyle { $0.wallpaper = i }
                    }
                }
            }
        case .gradient:
            swatchGrid {
                ForEach(Array(Settings.gradients.enumerated()), id: \.offset) { _, g in
                    swatch(selected: style.gradientStart == g.start && style.gradientEnd == g.end, name: g.name,
                           fill: AnyShapeStyle(LinearGradient(colors: [Color(rgba: g.start), Color(rgba: g.end)],
                                                              startPoint: .topLeading, endPoint: .bottomTrailing))) {
                        model.updateStyle { $0.gradientStart = g.start; $0.gradientEnd = g.end; $0.gradientAngle = g.angle }
                    }
                }
            }
            HStack {
                ColorPicker("From", selection: colorBinding(\.gradientStart))
                ColorPicker("To", selection: colorBinding(\.gradientEnd))
            }
            slider("Angle", value: \.gradientAngle, range: 0...360, unit: "°")
        case .solid:
            ColorPicker("Color", selection: colorBinding(\.background))
        case .image:
            Button(style.imagePath == nil ? "Choose picture…" : "Change picture…") {
                if let url = FilePanels.chooseBackgroundImage() {
                    model.updateStyle { $0.imagePath = url.path }
                }
            }
            .buttonStyle(QuietButtonStyle())
            if let path = style.imagePath {
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .font(Theme.fontCaption).foregroundStyle(Theme.secondaryText).lineLimit(1).truncationMode(.middle)
            }
        case .none:
            PanelNote("The recording fills the video. If its shape doesn't match, black bars fill the rest.")
        }
    }

    private func swatchGrid<C: View>(columns: Int = 3, @ViewBuilder _ content: () -> C) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.s3), count: columns), spacing: Theme.s3, content: content)
    }

    private func swatch(selected: Bool, name: String, fill: AnyShapeStyle, image: CGImage? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(fill)
                .overlay { if let image { Image(decorative: image, scale: 1).resizable() } }
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .frame(height: 36)
                // Chosen: a 2 pt accent ring just outside the swatch.
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: Theme.radius + 1).stroke(Theme.accent, lineWidth: 2).padding(-1)
                    }
                }
        }
        .buttonStyle(.plain)
        .help(name)
    }

    // MARK: Helpers

    private func slider(_ title: String, value: WritableKeyPath<FrameStyle, Double>, range: ClosedRange<Double>,
                        unit: String, scale: Double = 1, suffix: String? = nil) -> some View {
        SliderRow(title: title, valueText: "\(Int((style[keyPath: value] * scale).rounded()))\(suffix ?? unit)",
                  value: Binding(get: { style[keyPath: value] }, set: { v in model.updateStyle { $0[keyPath: value] = v } }),
                  range: range)
    }

    private func colorBinding(_ path: WritableKeyPath<FrameStyle, RGBAColor>) -> Binding<Color> {
        Binding(get: { Color(rgba: style[keyPath: path]) }, set: { new in
            let c = NSColor(new).usingColorSpace(.sRGB) ?? .black
            model.updateStyle { $0[keyPath: path] = RGBAColor(r: c.redComponent, g: c.greenComponent, b: c.blueComponent, a: 1) }
        })
    }
}
