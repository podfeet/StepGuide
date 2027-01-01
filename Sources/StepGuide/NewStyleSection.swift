import SwiftUI

/// In the inspector while a drawing tool is chosen and nothing is selected: the style the next
/// annotation of that kind will be drawn with. Changes are saved as that kind's default.
struct NewAnnotationStyleSection: View {
    let kind: AnnotationKind
    let editor: EditorState
    private var presets: PresetStore { PresetStore.shared }

    private func style<T>(_ kp: WritableKeyPath<AnnotationStyle, T>) -> Binding<T> {
        Binding(
            get: { presets.style(for: kind)[keyPath: kp] },
            set: { v in
                var d = presets.style(for: kind)
                d[keyPath: kp] = v
                presets.setDefault(d, for: kind)
            })
    }

    private func color(_ kp: WritableKeyPath<AnnotationStyle, RGBA>) -> Binding<Color> {
        let b = style(kp)
        return Binding(get: { b.wrappedValue.color }, set: { b.wrappedValue = RGBA($0) })
    }

    var body: some View {
        Section {
            switch kind {
            case .arrow:
                ColorPicker("Color", selection: color(\.stroke), supportsOpacity: false)
                Picker("Arrow style", selection: style(\.arrowStyle)) {
                    ForEach(ArrowStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                LabeledSlider(title: "Thickness", value: style(\.lineWidth), range: 1...24)
                LabeledSlider(title: "Head size", value: style(\.size), range: 6...60)
                if style(\.arrowStyle).wrappedValue == .standard {
                    Picker("Heads", selection: style(\.arrowHeads)) {
                        ForEach(ArrowHeads.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
                shadowControls
            case .rectangle, .ellipse:
                ColorPicker("Border", selection: color(\.stroke), supportsOpacity: true)
                LabeledSlider(title: "Thickness", value: style(\.lineWidth), range: 0...20)
                Picker("Line", selection: style(\.lineStyle)) {
                    ForEach(LineStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                if kind == .rectangle { LabeledSlider(title: "Corner radius", value: style(\.cornerRadius), range: 0...40) }
                Toggle("Fill", isOn: style(\.filled))
                if style(\.filled).wrappedValue {
                    ColorPicker("Fill color", selection: color(\.fill), supportsOpacity: true)
                }
                shadowControls
            case .highlight:
                ColorPicker("Color", selection: color(\.fill), supportsOpacity: true)
            case .text:
                ColorPicker("Text color", selection: color(\.textColor), supportsOpacity: false)
                LabeledSlider(title: "Font size", value: style(\.fontSize), range: 9...48)
                Toggle("Background", isOn: style(\.filled))
                if style(\.filled).wrappedValue {
                    ColorPicker("Background color", selection: color(\.fill), supportsOpacity: true)
                }
                shadowControls
            case .counter:
                ColorPicker("Fill", selection: color(\.fill), supportsOpacity: false)
                ColorPicker("Number", selection: color(\.textColor), supportsOpacity: false)
                LabeledSlider(title: "Size", value: style(\.size), range: 8...48)
                shadowControls
            case .blur:
                LabeledSlider(title: "Block size", value: style(\.size), range: 4...40)
            case .spotlight:
                DimmingSlider(editor: editor)
                SpotlightBorderControls(style: style(\.self))
            case .magnifier:
                MagnificationSlider(value: style(\.magnification))
                ColorPicker("Line color", selection: color(\.stroke), supportsOpacity: false)
                LabeledSlider(title: "Thickness", value: style(\.lineWidth), range: 0...20)
                Picker("Line", selection: style(\.lineStyle)) {
                    ForEach(LineStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                shadowControls
            }
        } header: {
            Label("New \(kind.displayName)", systemImage: kind.symbol)
        } footer: {
            Text("The next \(kind.displayName.lowercased()) you draw uses this style. Select an annotation to change it instead.")
        }
    }

    @ViewBuilder
    private var shadowControls: some View {
        Toggle("Shadow", isOn: style(\.shadow))
        if style(\.shadow).wrappedValue {
            LabeledSlider(title: "Shadow size", value: style(\.shadowSize), range: 1...20)
            Picker("Shadow direction", selection: style(\.shadowDirection)) {
                ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
        }
    }
}

/// A spotlight's border: the same choices as a rectangle's. It has none until this is turned on.
struct SpotlightBorderControls: View {
    @Binding var style: AnnotationStyle
    var body: some View {
        Toggle("Border", isOn: Binding(get: { style.lineWidth > 0 }, set: { style.lineWidth = $0 ? 4 : 0 }))
        if style.lineWidth > 0 {
            ColorPicker("Border color", selection: Binding(get: { style.stroke.color }, set: { style.stroke = RGBA($0) }), supportsOpacity: true)
            LabeledSlider(title: "Thickness", value: $style.lineWidth, range: 1...20)
            Picker("Line", selection: $style.lineStyle) {
                ForEach(LineStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            LabeledSlider(title: "Corner radius", value: $style.cornerRadius, range: 0...40)
            Toggle("Shadow", isOn: $style.shadow)
            if style.shadow {
                LabeledSlider(title: "Shadow size", value: $style.shadowSize, range: 1...20)
                Picker("Shadow direction", selection: $style.shadowDirection) {
                    ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            }
        }
    }
}

/// How dark the step's spotlights make the rest of the picture.
struct DimmingSlider: View {
    let editor: EditorState
    var body: some View {
        LabeledSlider(title: "Dimming", value: Binding(
            get: { Double(editor.dimming) },
            set: { let n = Int($0.rounded()); if n != editor.dimming { editor.setDimming(n) } }), range: 1...9)
        Text("Or press 1 (slight) to 9 (dark). All spotlights in a step share this.")
            .font(.caption).foregroundStyle(.secondary)
    }
}
