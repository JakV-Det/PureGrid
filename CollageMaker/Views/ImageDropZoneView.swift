import SwiftUI
import UniformTypeIdentifiers

struct ImageDropZoneView<Placeholder: View>: View {
    @Bindable var viewModel: CollageViewModel
    @Binding var isTargeted: Bool
    var thumbnailSize: CGFloat = 100
    var interpolation: Image.Interpolation = .medium
    let onDrop: ([ImportSource]) -> Void

    @ViewBuilder var placeholder: () -> Placeholder

    @State private var draggingItemId: UUID?
    @State private var insertionIndex: Int?
    @State private var swapTargetIndex: Int?

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: thumbnailSize + 30, maximum: thumbnailSize + 60), spacing: 4)]
    }

    var body: some View {
        ZStack {
            if viewModel.jobs.isEmpty {
                placeholder()
            } else {
                imageGridView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .overlay {
            if isTargeted || viewModel.jobs.isEmpty {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4),
                                  style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                    .background(isTargeted ? Color.accentColor.opacity(0.08) : .clear)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.image, .fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
            return true
        }
    }

    private var imageGridView: some View {
        let items = viewModel.allImages
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 0) {
                        InsertionZone(
                            isActive: insertionIndex == index,
                            isDragging: draggingItemId != nil
                        )
                        .onDrop(of: [.text], delegate: InsertDropDelegate(
                            insertIndex: index,
                            items: items,
                            draggedItemId: $draggingItemId,
                            insertionIndex: $insertionIndex,
                            onInsert: { from, to in
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    viewModel.moveImage(from: from, to: to)
                                }
                            }
                        ))

                        DropZoneImageCell(
                            item: item,
                            index: index,
                            capacity: viewModel.selectedLayout.capacity,
                            size: thumbnailSize,
                            isDragging: draggingItemId == item.id,
                            isSwapTarget: swapTargetIndex == index,
                            onRemove: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    viewModel.removeImage(at: index)
                                }
                            },
                            interpolation: interpolation
                        )
                        .onDrag {
                            self.draggingItemId = item.id
                            return NSItemProvider(object: item.id.uuidString as NSString)
                        }
                        .onDrop(of: [.text], delegate: SwapDropDelegate(
                            targetIndex: index,
                            items: items,
                            draggedItemId: $draggingItemId,
                            swapTargetIndex: $swapTargetIndex,
                            onSwap: { from, to in
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    viewModel.swapImages(from: from, to: to)
                                }
                            }
                        ))

                        if index == items.count - 1 {
                            InsertionZone(
                                isActive: insertionIndex == index + 1,
                                isDragging: draggingItemId != nil
                            )
                            .onDrop(of: [.text], delegate: InsertDropDelegate(
                                insertIndex: index + 1,
                                items: items,
                                draggedItemId: $draggingItemId,
                                insertionIndex: $insertionIndex,
                                onInsert: { from, to in
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        viewModel.moveImage(from: from, to: to)
                                    }
                                }
                            ))
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) {
        let streams = providers.map { provider in
            AsyncStream<ImportSource> { continuation in
                let file = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                let name = provider.suggestedName ?? "Bild"
                let type = file ? UTType.fileURL : UTType.image
                provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                    defer { continuation.finish() }
                    guard let data else { return }
                    if file {
                        if let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                            continuation.yield(.file(url))
                        }
                    } else {
                        continuation.yield(.bytes(data, name))
                    }
                }
            }
        }
        Task {
            var sources: [ImportSource] = []
            for stream in streams {
                for await source in stream { sources.append(source) }
            }
            if sources.count < streams.count {
                viewModel.message = "Einige Bilder konnten nicht übernommen werden."
            }
            onDrop(sources)
        }
    }
}

// MARK: - Insertion Zone

struct InsertionZone: View {
    let isActive: Bool
    let isDragging: Bool

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.clear)
                .frame(width: 20)
                .contentShape(Rectangle())

            if isActive {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor)
                    .frame(width: 4)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 20, height: 110)
        .animation(.easeInOut(duration: 0.15), value: isActive)
    }
}

// MARK: - Draggable Image Cell

struct DropZoneImageCell: View {
    let item: ImageItem
    let index: Int
    let capacity: Int
    var size: CGFloat = 100
    let isDragging: Bool
    let isSwapTarget: Bool
    let onRemove: () -> Void
    var interpolation: Image.Interpolation = .medium

    private var groupIndex: Int { index / capacity }
    private var positionInGroup: Int { index % capacity }

    private var groupColor: Color {
        let colors: [Color] = [.blue, .green, .purple, .orange, .pink, .teal]
        return colors[groupIndex % colors.count]
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                PreviewImage(item: item.original, autoRotate: false, limit: 360, interpolation: interpolation)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isSwapTarget ? Color.accentColor : groupColor.opacity(0.65), lineWidth: isSwapTarget ? 3 : 1)
                )
                .shadow(color: .black.opacity(0.1), radius: 2, y: 1)

                if isSwapTarget {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.orange.opacity(0.3))

                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: size * 0.3))
                        .foregroundColor(.white)
                        .frame(width: size, height: size)
                }

                HStack {
                    Text("C\(groupIndex + 1) · \(positionInGroup + 1)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.black.opacity(0.65), in: Capsule())
                    Spacer(minLength: 0)
                }
                .padding(4)
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body).foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("Bild entfernen")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(4)
            }
            .frame(width: size, height: size)

            Text(item.filename)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: size)
                .foregroundColor(.secondary)
        }
        .opacity(isDragging ? 0.4 : 1.0)
        .scaleEffect(isDragging ? 0.95 : (isSwapTarget ? 1.05 : 1.0))
        .animation(.easeInOut(duration: 0.15), value: isDragging)
        .animation(.easeInOut(duration: 0.15), value: isSwapTarget)
    }
}

// MARK: - Insert Drop Delegate

struct InsertDropDelegate: DropDelegate {
    let insertIndex: Int
    let items: [ImageItem]
    @Binding var draggedItemId: UUID?
    @Binding var insertionIndex: Int?
    let onInsert: (Int, Int) -> Void

    func dropEntered(info: DropInfo) {
        withAnimation(.easeInOut(duration: 0.15)) {
            insertionIndex = insertIndex
        }
    }

    func dropExited(info: DropInfo) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if insertionIndex == insertIndex {
                insertionIndex = nil
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        insertionIndex = nil

        guard let draggedId = draggedItemId,
              let fromIndex = items.firstIndex(where: { $0.id == draggedId }) else {
            draggedItemId = nil
            return false
        }

        var toIndex = insertIndex
        if fromIndex < insertIndex {
            toIndex -= 1
        }

        if fromIndex != toIndex {
            onInsert(fromIndex, toIndex)
        }

        draggedItemId = nil
        return true
    }
}

// MARK: - Swap Drop Delegate

struct SwapDropDelegate: DropDelegate {
    let targetIndex: Int
    let items: [ImageItem]
    @Binding var draggedItemId: UUID?
    @Binding var swapTargetIndex: Int?
    let onSwap: (Int, Int) -> Void

    func dropEntered(info: DropInfo) {
        guard let draggedId = draggedItemId,
              let fromIndex = items.firstIndex(where: { $0.id == draggedId }),
              fromIndex != targetIndex else {
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            swapTargetIndex = targetIndex
        }
    }

    func dropExited(info: DropInfo) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if swapTargetIndex == targetIndex {
                swapTargetIndex = nil
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        swapTargetIndex = nil

        guard let draggedId = draggedItemId,
              let fromIndex = items.firstIndex(where: { $0.id == draggedId }),
              fromIndex != targetIndex else {
            draggedItemId = nil
            return false
        }

        onSwap(fromIndex, targetIndex)
        draggedItemId = nil
        return true
    }
}
