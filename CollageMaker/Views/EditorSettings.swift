import SwiftUI

struct EditorSettings: View {
    @Binding var job: CollageJob
    let selection: Int
    @Binding var compareOriginal: Bool
    let applyToAll: (ImageAdjustment) -> Void

    var body: some View {
        Form {
            Section("Diese Collage") {
                Picker("Layout", selection: $job.layout) {
                    ForEach(CollageLayout.allCases.filter { $0.capacity == job.layout.capacity }) {
                        Text($0.rawValue).tag($0)
                    }
                }
                Picker("Format", selection: $job.aspectRatio) {
                    ForEach(AspectRatio.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            if job.images.indices.contains(selection) {
                let item = $job.images[selection]
                Section("Bild \(selection + 1)") {
                    Toggle("Original ansehen", isOn: $compareOriginal)
                    HStack {
                        Button {
                            item.crop.rotation.wrappedValue = (item.wrappedValue.crop.rotation + 90) % 360
                        } label: { Label("Drehen", systemImage: "rotate.right") }
                        Spacer()
                        Button("Zurücksetzen") { item.crop.wrappedValue = .center }
                            .disabled(item.wrappedValue.crop == .center)
                    }
                    .disabled(compareOriginal)
                    slider("Zoom", item.crop.zoom, standard: CropOffset.center.zoom, 1...2)
                    slider("Horizontal", item.crop.x, standard: CropOffset.center.x, 0...1)
                    slider("Vertikal", item.crop.y, standard: CropOffset.center.y, 0...1)
                }
                Section("Licht und Farbe") {
                    slider("Helligkeit", item.adjustment.brightness, standard: ImageAdjustment.standard.brightness, -0.5...0.5)
                    slider("Kontrast", item.adjustment.contrast, standard: ImageAdjustment.standard.contrast, 0.5...1.5)
                    slider("Sättigung", item.adjustment.saturation, standard: ImageAdjustment.standard.saturation, 0...2)
                    slider("Belichtung", item.adjustment.exposure, standard: ImageAdjustment.standard.exposure, -1...1)
                    slider("Schärfe", item.adjustment.sharpen, standard: ImageAdjustment.standard.sharpen, 0...2)
                    HStack {
                        Toggle("Schwarz-Weiß", isOn: item.adjustment.isGrayscale)
                        Toggle("Sepia", isOn: item.adjustment.isSepia)
                    }
                    .toggleStyle(.button)
                    Menu("Filter übertragen") {
                        Button("Auf diese Collage") {
                            var updated = job
                            let effects = item.wrappedValue.adjustment
                            for i in updated.images.indices { updated.images[i].adjustment = effects }
                            job = updated
                        }
                        Button("Auf alle Bilder im Projekt") { applyToAll(item.wrappedValue.adjustment) }
                    }
                    Button("Filter zurücksetzen") { item.adjustment.wrappedValue = .standard }
                        .disabled(item.wrappedValue.adjustment == .standard)
                }
                .disabled(compareOriginal)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private func slider<T: BinaryFloatingPoint>(
        _ title: String, _ value: Binding<T>, standard: T, _ range: ClosedRange<T>
    ) -> some View {
        let resetLabel = "\(title) zurücksetzen"
        let reset = {
            if value.wrappedValue != standard { value.wrappedValue = standard }
        }
        return VStack(spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(Double(value.wrappedValue).formatted(.number.precision(.fractionLength(2))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button(action: reset) {
                    Label(resetLabel, systemImage: "arrow.counterclockwise")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help(resetLabel)
                .disabled(value.wrappedValue == standard)
            }
            AdjustmentSlider(title: title, value: value, range: range, reset: reset)
                .frame(maxWidth: .infinity)
                .help("Doppelklick zum Zurücksetzen")
        }
        .disabled(compareOriginal)
    }
}

// Handle the second mouse-down before NSSlider starts tracking the thumb again.
private struct AdjustmentSlider<T: BinaryFloatingPoint>: NSViewRepresentable {
    let title: String
    @Binding var value: T
    let range: ClosedRange<T>
    let reset: () -> Void

    func makeNSView(context: Context) -> ResetSlider {
        let slider = ResetSlider()
        slider.minValue = Double(range.lowerBound)
        slider.maxValue = Double(range.upperBound)
        slider.isContinuous = true
        slider.target = slider
        slider.action = #selector(ResetSlider.changed)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return slider
    }

    func updateNSView(_ slider: ResetSlider, context: Context) {
        slider.isEnabled = context.environment.isEnabled
        slider.setAccessibilityLabel(title)
        slider.doubleValue = Double(value)
        slider.onChange = { value = T($0) }
        slider.onReset = reset
    }
}

final class ResetSlider: NSSlider {
    var onChange: ((Double) -> Void)?
    var onReset: (() -> Void)?

    @objc func changed() { onChange?(doubleValue) }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.clickCount == 2 {
            onReset?()
        } else {
            super.mouseDown(with: event)
        }
    }
}
