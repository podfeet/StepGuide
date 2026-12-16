import SwiftUI

/// Style controls above the canvas for the selected annotation, or, when nothing is selected,
/// for the next annotation the current tool draws. Changes also become that kind's default,
/// so the next arrow (box, text…) looks like the last one, as in most drawing apps.
struct FormatBar: View {
    @Bindable var editor: EditorState
    private var presets: PresetStore { PresetStore.shared }

    /// The annotation kind being styled, and the selected annotation if there is one.
    private var target: (kind: AnnotationKind, annotation: Annotation?)? {
        if let a = editor.selectedAnnotation { return (a.kind, a) }
        if let k = editor.tool.kind { return (k, nil) }
        return nil
    }

    private func style<T>(_ kp: WritableKeyPath<AnnotationStyle, T>) -> Binding<T> {
        Binding(
            get: {
                guard let t = target else { return AnnotationStyle()[keyPath: kp] }
                return (t.annotation?.style ?? presets.style(for: t.kind))[keyPath: kp]
            },
            set: { v in
                guard let t = target else { return }
                if let a = t.annotation { editor.updateAnnotation(a.id) { $0.style[keyPath: kp] = v } }
                var d = presets.style(for: t.kind)
                d[keyPath: kp] = v
                presets.setDefault(d, for: t.kind)
            })
    }

    private func color(_ kp: WritableKeyPath<AnnotationStyle, RGBA>) -> Binding<Color> {
        let b = style(kp)
        return Binding(get: { b.wrappedValue.color }, set: { b.wrappedValue = RGBA($0) })
    }

    var body: some View {
        // Always present, so selecting something doesn't shift the canvas under the pointer.
        // Scrolls sideways when a narrow window can't fit every control.
        ScrollView(.horizontal, showsIndicators: false) { bar }
            .controlSize(.small)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(target.map { $0.annotation == nil ? "Style for new \($0.kind.displayName)" : "\($0.kind.displayName) style" } ?? "Style")
    }

    private var bar: some View {
        HStack(spacing: 14) {
            if let t = target {
                Label(t.annotation == nil ? "New \(t.kind.displayName)" : t.kind.displayName, systemImage: t.kind.symbol)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                controls(for: t.kind)
            } else if editor.tool == .crop {
                Label(editor.selectedImageID != nil && (editor.currentStep?.canvas.images.count ?? 0) > 1
                      ? "Drag across the selected image to crop just that image."
                      : "Drag to crop the whole canvas. To crop one image, select it first.",
                      systemImage: "crop")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            } else {
                Text("Choose a tool or select an annotation to change its color, size and style.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 24)
    }

    @ViewBuilder
    private func controls(for kind: AnnotationKind) -> some View {
        switch kind {
        case .arrow:
            ColorPicker("Color", selection: color(\.stroke), supportsOpacity: false)
            slider("Thickness", style(\.lineWidth), 1...24)
            slider("Head", style(\.size), 6...60)
            Picker("Ends", selection: style(\.arrowHeads)) {
                ForEach(ArrowHeads.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .fixedSize()
            shadowControls
        case .rectangle, .ellipse:
            ColorPicker("Border", selection: color(\.stroke), supportsOpacity: true)
            slider("Thickness", style(\.lineWidth), 0...20)
            Toggle("Fill", isOn: style(\.filled))
            if style(\.filled).wrappedValue {
                ColorPicker("Fill color", selection: color(\.fill), supportsOpacity: true).labelsHidden()
                    .accessibilityLabel("Fill color")
            }
            shadowControls
        case .highlight:
            ColorPicker("Color", selection: color(\.fill), supportsOpacity: true)
        case .text:
            ColorPicker("Text", selection: color(\.textColor), supportsOpacity: false)
            slider("Size", style(\.fontSize), 9...48)
            Toggle("Background", isOn: style(\.filled))
            if style(\.filled).wrappedValue {
                ColorPicker("Background color", selection: color(\.fill), supportsOpacity: true).labelsHidden()
                    .accessibilityLabel("Background color")
            }
            shadowControls
        case .counter:
            ColorPicker("Color", selection: color(\.fill), supportsOpacity: false)
            slider("Size", style(\.size), 8...48)
            shadowControls
        case .blur:
            slider("Amount", style(\.size), 4...40)
        }
    }

    @ViewBuilder
    private var shadowControls: some View {
        Toggle("Shadow", isOn: style(\.shadow))
        if style(\.shadow).wrappedValue {
            slider("Shadow size", style(\.shadowSize), 1...20)
            Picker("Shadow direction", selection: style(\.shadowDirection)) {
                ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel("Shadow direction")
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Slider(value: value, in: range)
                .frame(width: 80)
                .accessibilityLabel(title)
                .accessibilityValue("\(Int(value.wrappedValue))")
            Text("\(Int(value.wrappedValue))").monospacedDigit().frame(width: 22, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .fixedSize()
    }
}
