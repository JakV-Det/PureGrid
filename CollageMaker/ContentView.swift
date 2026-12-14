import SwiftUI
import PhotosUI

// MARK: - Preview Quality Enum

enum PreviewQuality: String, CaseIterable, Identifiable {
    case low = "Niedrig"
    case medium = "Mittel"
    case high = "Hoch"

    var id: String { rawValue }

    var interpolation: Image.Interpolation {
        switch self {
        case .low: return .none
        case .medium: return .medium
        case .high: return .high
        }
    }
}

struct ContentView: View {
    @Environment(\.undoManager) private var undoManager
    @State private var viewModel = CollageViewModel()
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var isDropTargeted = false
    @State private var editingJobID: UUID? = nil

    @AppStorage("photoThumbnailSize") private var photoThumbnailSize: Double = 100
    @AppStorage("collageThumbnailSize") private var collageThumbnailSize: Double = 80

    @AppStorage("photoQuality") private var photoQuality: PreviewQuality = .medium
    @AppStorage("collageQuality") private var collageQuality: PreviewQuality = .medium

    @State private var selectedImage = 0
    @State private var compareOriginal = false
    @State private var columns = NavigationSplitViewVisibility.all

    private var editorSelection: Binding<UUID?> {
        Binding(get: { editingJobID }, set: { id in
            guard id != editingJobID else { return }
            if editingJobID == nil, id != nil { columns = .all }
            selectedImage = 0
            compareOriginal = false
            editingJobID = id
        })
    }

    private var activeJob: CollageJob? {
        viewModel.jobs.first { $0.id == editingJobID }
    }

    private var locked: Bool { viewModel.busy || viewModel.isProcessing }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Group {
                if let job = activeJob {
                    EditorSettings(job: viewModel.binding(for: job), selection: selectedImage,
                                   compareOriginal: $compareOriginal, applyToAll: viewModel.applyToAll)
                } else {
                    ExportSettingsView(viewModel: viewModel)
                }
            }
            .navigationSplitViewColumnWidth(min: 270, ideal: 310, max: 400)
            .disabled(locked)
        } detail: {
            VStack(spacing: 0) {
                if let result = viewModel.lastImportResult, result.hasSkippedFiles {
                    importResultBanner(result).padding(10)
                }
                if viewModel.jobs.isEmpty {
                    imageBrowser
                } else {
                    VSplitView {
                        // A stable split pane preserves the user's divider position.
                        ZStack {
                            if let job = activeJob {
                                CollageEditorView(job: viewModel.binding(for: job),
                                                  selectedImageIndex: $selectedImage,
                                                  compareOriginal: compareOriginal)
                            } else {
                                imageBrowser
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 230, idealHeight: 440, maxHeight: .infinity)
                        VStack(spacing: 0) {
                            PreviewBar(title: "Collagen", count: viewModel.jobs.count,
                                       size: $collageThumbnailSize, quality: $collageQuality) {
                                if viewModel.completedCount > 0 {
                                    Button("Fertige entfernen") { viewModel.clearCompleted() }
                                }
                            }
                            CollageGrid(viewModel: viewModel, editingJobID: editorSelection,
                                        thumbnailSize: collageThumbnailSize, interpolation: collageQuality.interpolation)
                        }
                        .frame(minHeight: 145, idealHeight: 210)
                    }
                }
            }
            .disabled(locked)
            .navigationTitle("CollageMaker")
            .navigationSubtitle(subtitle)
            .toolbar { actions }
        }
        .frame(minWidth: 820, minHeight: 520)
        .onAppear {
            viewModel.undoManager = undoManager
            undoManager?.levelsOfUndo = 40
        }
        .onChange(of: viewModel.jobs.map(\.id)) { _, ids in
            if let editingJobID, !ids.contains(editingJobID) { self.editingJobID = nil }
        }

        .onChange(of: selectedImage) { compareOriginal = false }
        .alert("CollageMaker", isPresented: Binding(get: { viewModel.message != nil }, set: { _ in viewModel.message = nil })) {
            Button("OK") { viewModel.message = nil }
        } message: { Text(viewModel.message ?? "") }
    }

    private var subtitle: String {
        if let index = viewModel.jobs.firstIndex(where: { $0.id == editingJobID }) {
            return "Collage \(index + 1) bearbeiten"
        }
        if viewModel.jobs.isEmpty { return "" }
        return "\(viewModel.pendingCount) wartend · \(viewModel.completedCount) fertig"
    }

    private var imageBrowser: some View {
        VStack(spacing: 0) {
            if !viewModel.jobs.isEmpty {
                PreviewBar(title: "Bilder", count: viewModel.allImages.count,
                           size: $photoThumbnailSize, quality: $photoQuality) {
                    Button("Alle entfernen", role: .destructive) { viewModel.clearAll() }
                }
            }
            ImageDropZoneView(viewModel: viewModel, isTargeted: $isDropTargeted,
                              thumbnailSize: photoThumbnailSize, interpolation: photoQuality.interpolation,
                              onDrop: { sources in Task { await viewModel.addImages(from: sources) } }) {
                ContentUnavailableView {
                    Label("Bilder hier ablegen", systemImage: isDropTargeted ? "arrow.down.circle.fill" : "photo.on.rectangle.angled")
                        .symbolEffect(.bounce, value: isDropTargeted)
                } description: {
                    Text("Du kannst auch Bilder aus Dateien oder Fotos auswählen.")
                } actions: {
                    HStack { importButtons }.controlSize(.large).labelStyle(.titleAndIcon)
                }
            }
                .padding(viewModel.jobs.isEmpty ? 24 : 0)
        }
    }

    @ViewBuilder private var importButtons: some View {
        Button {
            Task { await viewModel.chooseImages() }
        } label: { Label("Dateien …", systemImage: "folder.badge.plus") }
        .keyboardShortcut("i")
        .help("Bilder aus Dateien hinzufügen")

        PhotosPicker(selection: $selectedPhotos, maxSelectionCount: nil,
                     selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current) {
            Label("Fotos …", systemImage: "photo.on.rectangle")
        }
        .keyboardShortcut("i", modifiers: [.command, .shift])
        .help("Aus der Fotomediathek hinzufügen")
        .onChange(of: selectedPhotos) { _, selection in
            guard !selection.isEmpty else { return }
            selectedPhotos = []
            let sources = selection.enumerated().map { index, photo in
                ImportSource.photo("Foto \(index + 1)") {
                    try await photo.loadTransferable(type: Data.self)
                }
            }
            Task { await viewModel.addImages(from: sources) }
        }
    }

    @ToolbarContentBuilder private var actions: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Menu {
                if viewModel.completedCount > 0 {
                    Button("Alle erneut exportieren …") {
                        Task { await viewModel.processAllJobs(includeCompleted: true) }
                    }
                    Divider()
                }
                Button("Projekt öffnen …") { Task { await viewModel.projectFile(save: false) } }
                    .keyboardShortcut("o")
                Button("Projekt sichern …") { Task { await viewModel.projectFile(save: true) } }
                    .keyboardShortcut("s")
            } label: { Label("Projekt", systemImage: "doc") }
            .help("Projekt öffnen oder sichern")
            .disabled(locked)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if viewModel.isProcessing {
                ProgressView(value: Double(viewModel.processedCount), total: Double(max(1, viewModel.totalToProcess)))
                    .progressViewStyle(.linear).frame(width: 100)
                Text("\(viewModel.processedCount) / \(viewModel.totalToProcess)").monospacedDigit()
                Button("Abbrechen") { viewModel.cancel() }
            } else if viewModel.busy {
                ProgressView().controlSize(.small)
            } else {
                if activeJob != nil {
                    Button("Fertig") { editingJobID = nil }.keyboardShortcut(.cancelAction)
                }
                if !viewModel.jobs.isEmpty { importButtons }
                if #available(macOS 26, *) {
                    exportButton.buttonStyle(.glassProminent)
                } else {
                    exportButton.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var exportButton: some View {
        Button {
            Task { await viewModel.processAllJobs() }
        } label: {
            Label(viewModel.hasPendingJobs || viewModel.jobs.isEmpty ? "Exportieren" : "Erneut exportieren", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon)
        }
        .keyboardShortcut("e")
        .help(viewModel.hasPendingJobs ? "Wartende Collagen exportieren" : "Alle Collagen erneut exportieren")
        .disabled(viewModel.jobs.isEmpty)
    }

    private func importResultBanner(_ result: ImportResult) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)

            VStack(alignment: .leading, spacing: 4) {
                Text("\(result.skippedFiles.count) Datei(en) übersprungen:")
                    .font(.subheadline)
                    .fontWeight(.medium)

                Text(result.skippedFiles.prefix(3).joined(separator: ", "))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)

                if result.skippedFiles.count > 3 {
                    Text("... und \(result.skippedFiles.count - 3) weitere")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Button {
                withAnimation {
                    viewModel.dismissImportResult()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.orange.opacity(0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.orange.opacity(0.3), lineWidth: 1)
                )
        )
        .transition(.move(edge: .top).combined(with: .opacity))
    }

}

private struct PreviewBar<Actions: View>: View {
    let title: String
    let count: Int
    @Binding var size: Double
    @Binding var quality: PreviewQuality
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.headline)
            Text(count.formatted()).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Slider(value: $size, in: 60...150, step: 10) {
                Text("Vorschaugröße")
            } minimumValueLabel: { Image(systemName: "square.grid.3x3") }
              maximumValueLabel: { Image(systemName: "square.grid.2x2") }
                .labelsHidden().frame(width: 140).controlSize(.small)
            Menu {
                Picker("Vorschauqualität", selection: $quality) {
                    ForEach(PreviewQuality.allCases) { Text($0.rawValue).tag($0) }
                }
                Divider()
                actions()
            } label: { Label("Darstellung und Aktionen", systemImage: "ellipsis.circle") }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        Divider()
    }
}
