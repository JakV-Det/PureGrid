import SwiftUI

struct CollageGrid: View {
    @Bindable var viewModel: CollageViewModel
    @Binding var editingJobID: UUID?
    var thumbnailSize: CGFloat = 80
    var interpolation: Image.Interpolation = .medium

    @FocusState private var isGridFocused: Bool

    private let groupColors: [Color] = [.blue, .green, .purple, .orange, .pink, .teal]

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: thumbnailSize + 20, maximum: thumbnailSize + 40), spacing: 8)]
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(Array(viewModel.jobs.enumerated()), id: \.element.id) { index, job in
                        collageItemView(job: job, index: index).id(job.id)
                    }
                }
                .padding(16)
            }
            .focusable()
            .focusEffectDisabled()
            .focused($isGridFocused)
            .onAppear { isGridFocused = true }
            .onKeyPress(.leftArrow) {
                navigate(-1, reader: reader)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                navigate(1, reader: reader)
                return .handled
            }
        }
    }

    private func navigate(_ delta: Int, reader: ScrollViewProxy) {
        let ids = viewModel.jobs.filter { $0.status == .pending }.map(\.id)
        guard !ids.isEmpty else { return }
        let current = editingJobID.flatMap { ids.firstIndex(of: $0) } ?? (delta > 0 ? -1 : ids.count)
        let next = ids[max(0, min(ids.count - 1, current + delta))]
        guard next != editingJobID else { return }
        editingJobID = next
        reader.scrollTo(next)
    }

    private func collageItemView(job: CollageJob, index: Int) -> some View {
        let isEditing = editingJobID == job.id
        let groupColor = groupColors[index % groupColors.count]

        return VStack(spacing: 7) {
            CollagePreviewView(job: job, size: thumbnailSize, interpolation: interpolation)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isEditing ? Color.accentColor : Color.secondary.opacity(0.3),
                                      lineWidth: isEditing ? 3 : 1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if job.status == .pending {
                        isGridFocused = true
                        editingJobID = job.id
                    }
                }
                .help(job.errorMessage ?? "Collage")
                .contextMenu {
                    if job.status == .pending {
                        Button("Bearbeiten") {
                            editingJobID = job.id
                        }
                    }

                    if job.status == .completed || job.status == .failed {
                        Button("Erneut bearbeiten") {
                            viewModel.prepareForExport(job.id)
                            editingJobID = job.id
                        }
                    }

                    if job.status == .completed, let url = job.outputURL {
                        Button("Im Finder zeigen") {
                            NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: url.deletingLastPathComponent().path)
                        }
                    }

                    Button("Entfernen", role: .destructive) {
                        viewModel.removeJob(job)
                    }
                }

            HStack(spacing: 4) {
                Circle().fill(groupColor).frame(width: 7, height: 7)
                Text("C\(index + 1)").fontWeight(.medium)
                Text(job.aspectRatio.rawValue).foregroundStyle(.secondary)
                if job.isIncomplete {
                    Text("\(job.images.count)/\(job.layout.capacity)").foregroundStyle(.orange)
                }
                switch job.status {
                case .completed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                case .processing: ProgressView().controlSize(.mini)
                case .pending: EmptyView()
                }
            }
            .font(.caption)
            .help(job.errorMessage ?? job.status.rawValue)
        }
    }
}
