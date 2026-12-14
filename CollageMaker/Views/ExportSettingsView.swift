import SwiftUI

struct ExportSettingsView: View {
    @Bindable var viewModel: CollageViewModel

    private var widths: [Int] {
        let options = [1600, 1800, 1920, 2000, 3000, 4000, 5000, 6000]
        return options.contains(viewModel.settings.width) ? options : (options + [viewModel.settings.width]).sorted()
    }

    var body: some View {
        Form {
            Section("Collagen") {
                Picker("Layout", selection: $viewModel.selectedLayout) {
                    ForEach(CollageLayout.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Format", selection: $viewModel.selectedAspectRatio) {
                    ForEach(AspectRatio.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Hochformat automatisch drehen", isOn: $viewModel.autoRotate)
            }
            Section("Export") {
                Picker("Dateityp", selection: $viewModel.settings.format) {
                    ForEach(ExportFormat.allCases, id: \.self) { format in
                        Text(format.rawValue.uppercased()).tag(format)
                    }
                }
                if !viewModel.jobs.isEmpty {
                    PhotoRecommendationView(jobs: viewModel.jobs, settings: $viewModel.settings)
                }
                Picker("Vorgabe", selection: $viewModel.settings.preset) {
                    ForEach(ExportPreset.allCases, id: \.self) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                if viewModel.settings.preset == .expert {
                    Picker("Breite", selection: $viewModel.settings.width) {
                        ForEach(widths, id: \.self) { width in
                            Text("\(width) px").tag(width)
                        }
                    }
                    if viewModel.settings.format != .png {
                        VStack {
                            LabeledContent("Qualität", value: viewModel.settings.quality.formatted(.percent))
                            Slider(value: $viewModel.settings.quality, in: 0...1, step: 0.01)
                                .accessibilityLabel("Qualität")
                        }
                    }
                } else {
                    LabeledContent("Breite", value: "\(viewModel.settings.width) px")
                    if viewModel.settings.format != .png {
                        LabeledContent("Qualität", value: viewModel.settings.quality.formatted(.percent))
                    }
                }
                if viewModel.settings.format == .png {
                    Text("PNG wird verlustfrei gespeichert. Die Vorgabe bestimmt nur die Breite.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                TextField("Dateiname", text: $viewModel.settings.prefix)
            }
            if !viewModel.jobs.isEmpty && !viewModel.isProcessing {
                SizeEstimateView(estimate: ExportEstimate(jobs: viewModel.exportCandidates, settings: viewModel.settings))
            }
            Section("Speicherort") {
                Button {
                    Task { await viewModel.selectOutputDirectory() }
                } label: {
                    Label(viewModel.outputDirectory?.lastPathComponent ?? "Ordner wählen …", systemImage: "folder")
                        .lineLimit(1).truncationMode(.middle)
                }
                .help(viewModel.outputDirectory?.path ?? "Zielordner auswählen")
                if viewModel.jobs.contains(where: { $0.status == .failed }) {
                    Button("Fehlgeschlagene erneut versuchen") { Task { await viewModel.retry() } }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

private struct PhotoRecommendationView: View {
    let jobs: [CollageJob]
    @Binding var settings: ExportSettings
    @State private var result: (input: ExportRecommendation.Input, value: ExportRecommendation?)?

    var body: some View {
        let input = ExportRecommendation.Input(jobs, format: settings.format)
        VStack(alignment: .leading, spacing: 6) {
            Label("Für deine Fotos empfohlen", systemImage: "wand.and.stars")
                .font(.subheadline.weight(.semibold))
            if let result, result.input == input {
                if let suggestion = result.value {
                    let matches = suggestion.matches(settings)
                    HStack {
                        Text("\(suggestion.width) px")
                        if let quality = suggestion.quality {
                            Text("· \(quality.formatted(.percent))")
                        }
                        Spacer()
                        Button(matches ? "Aktiv" : "Übernehmen") {
                            settings = suggestion.applying(to: settings)
                        }
                        .disabled(matches)
                        .controlSize(.small)
                    }
                    if let filename = suggestion.limitingImage {
                        Text("Begrenzend: \(filename)").lineLimit(1).truncationMode(.middle)
                            .font(.caption).foregroundStyle(.secondary).help(filename)
                    }
                } else {
                    Text("Keine Empfehlung verfügbar").foregroundStyle(.secondary)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .help("Gemeinsame Breite für alle Collagen ohne Hochskalieren, bis 6.000 px. Die Qualität richtet sich nach den Bilddetails.")
        .task(id: input) {
            let value = try? await RecommendationWorker.shared.recommend(jobs, format: input.format)
            guard !Task.isCancelled else { return }
            result = (input, value)
        }
    }
}

private struct SizeEstimateView: View {
    let estimate: ExportEstimate
    @State private var result: (key: ExportEstimate.Key, bytes: Int64?)?

    var body: some View {
        Section("Geschätzte Dateigröße") {
            if let result, result.key == estimate.key {
                if let bytes = result.bytes {
                    let count = estimate.key.count
                    LabeledContent(count == 1 ? "Eine Collage" : "Ø pro Collage", value: size(bytes / Int64(count)))
                    if count > 1 {
                        LabeledContent("Gesamt (\(count))", value: size(bytes))
                    }
                } else {
                    Text("Schätzung nicht verfügbar").foregroundStyle(.secondary)
                }
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Wird berechnet …").foregroundStyle(.secondary)
                }
            }
        }
        .task(id: estimate.key) {
            do {
                try await Task.sleep(for: .milliseconds(400))
                let bytes = try await EstimateWorker.shared.calculate(estimate)
                guard !Task.isCancelled else { return }
                result = (estimate.key, bytes)
            } catch {
                if !Task.isCancelled { result = (estimate.key, nil) }
            }
        }
    }

    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
