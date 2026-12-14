import SwiftUI

struct CollageEditorView: View {
    @Binding var job: CollageJob
    @Binding var selectedImageIndex: Int
    let compareOriginal: Bool

    @State private var swapSourceIndex: Int?

    var body: some View {
        GeometryReader { proxy in
            let aspect = job.aspectRatio.widthRatio / job.aspectRatio.heightRatio
            let height = min(proxy.size.height, proxy.size.width / aspect)
            let size = CGSize(width: (height * aspect).rounded(), height: height.rounded())
            let frames = CollageEngine.calculateFrames(layout: job.layout, width: Int(size.width), height: Int(size.height))
            ZStack(alignment: .topLeading) {
                Color.white
                ForEach(Array(job.images.enumerated()), id: \.element.id) { index, _ in
                    let rect = frames[index]
                    imageCell(index: index, size: rect.size)
                        .position(x: rect.midX, y: size.height - rect.midY)
                }
            }
            .frame(width: size.width, height: size.height)
            .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: job.id) { swapSourceIndex = nil }
        .padding(20)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    @ViewBuilder
    private func imageCell(index: Int, size: CGSize) -> some View {
        let item = job.images[index]
        let preview = compareOriginal && selectedImageIndex == index ? item.original : item
        let key = PreviewKey(preview, autoRotate: job.autoRotate && !(compareOriginal && selectedImageIndex == index), limit: PreviewKey.editor)
        ZStack(alignment: .topLeading) {
            CachedPreview(item: preview, key: key) { cgImage in
                EditorPanningImageCell(
                    cgImage: cgImage,
                    cellSize: size,
                    cropOffset: compareOriginal && selectedImageIndex == index ? .constant(.center) : $job.images[index].crop
                )
            }

            HStack {
                Text("\(index + 1)")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .padding(4)
                    .background(Circle().fill(Color.black.opacity(0.5)))

                Spacer()

                Button {
                    withAnimation {
                        if swapSourceIndex == index {
                            swapSourceIndex = nil
                        } else if let source = swapSourceIndex {
                            job.swap(source, index)
                            swapSourceIndex = nil

                        } else {
                            swapSourceIndex = index
                        }
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                        .foregroundColor(.white)
                        .padding(4)
                        .background(Circle().fill(swapSourceIndex == index ? Color.blue : Color.black.opacity(0.5)))
                }
                .buttonStyle(.plain)
                .help("Mit einem anderen Bild tauschen")
                .disabled(job.images.count < 2)
            }
            .padding(4)

            if selectedImageIndex == index {
                RoundedRectangle(cornerRadius: 0)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .allowsHitTesting(false)
            }

            if let source = swapSourceIndex, source != index {
                Color.black.opacity(0.3)
                    .contentShape(Rectangle())
                    .overlay(
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.largeTitle)
                            .foregroundColor(.white)
                    )
                    .onTapGesture {
                        withAnimation {
                            job.swap(source, index)
                            swapSourceIndex = nil

                        }
                    }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .onTapGesture {
            if swapSourceIndex == nil {
                selectedImageIndex = index
            } else if swapSourceIndex == index {
                 swapSourceIndex = nil
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .stroke(Color.blue, lineWidth: swapSourceIndex == index ? 4 : 0)
        )
    }
}
