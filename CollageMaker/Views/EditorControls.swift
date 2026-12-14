import SwiftUI

struct EditorPanningImageCell: View {
    let cgImage: CGImage
    let cellSize: CGSize
    @Binding var cropOffset: CropOffset

    @State private var dragStartOffset: CropOffset?

    var body: some View {
        let rect = CollageEngine.placement(cgImage, in: CGRect(origin: .zero, size: cellSize), crop: cropOffset)
        let overflowX = max(0, rect.width - cellSize.width)
        let overflowY = max(0, rect.height - cellSize.height)

        FastCroppedImageView(cgImage: cgImage, targetSize: cellSize, offset: cropOffset)
        .contentShape(Rectangle()) // Capture touches on entire area
        .gesture(
            DragGesture()
                .onChanged { value in
                    if dragStartOffset == nil {
                        dragStartOffset = cropOffset
                    }
                    guard let start = dragStartOffset else { return }

                    // Logic for 1:1 movement
                    // If overflow is 0, we can't pan (div by zero check)

                    if overflowX > 1 {
                        // Moving mouse RIGHT (width > 0) should move image RIGHT
                        // offsetX decreases to move image right
                        let deltaX = value.translation.width / overflowX
                        cropOffset.x = max(0, min(1, start.x - deltaX))
                    }

                    if overflowY > 1 {
                        // Moving mouse DOWN (height > 0) should move image DOWN
                        // offsetY increases to move image down
                        let deltaY = value.translation.height / overflowY
                        cropOffset.y = max(0, min(1, start.y + deltaY))
                    }
                }
                .onEnded { _ in
                    dragStartOffset = nil
                }
        )
    }
}
