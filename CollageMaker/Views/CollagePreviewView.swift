import SwiftUI

struct CollagePreviewView: View {
    let job: CollageJob
    let size: CGFloat
    var interpolation: Image.Interpolation = .medium

    var body: some View {
        let aspectSize = job.aspectRatio.size(forWidth: size)

        let frames = CollageEngine.calculateFrames(
            layout: job.layout,
            width: Int(aspectSize.width),
            height: Int(aspectSize.height)
        )

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.1))

            ForEach(0..<min(frames.count, job.layout.capacity), id: \.self) { index in
                let frame = frames[index]
                let width = frame.width
                let height = frame.height

                let y = aspectSize.height - frame.origin.y - height
                let x = frame.origin.x

                imageCell(index: index, size: CGSize(width: width, height: height))
                    .frame(width: width, height: height)
                    .position(x: x + width / 2, y: y + height / 2)
            }
        }
        .frame(width: aspectSize.width, height: aspectSize.height)
    }

    @ViewBuilder
    private func imageCell(index: Int, size: CGSize) -> some View {
        if job.images.indices.contains(index) {
            PreviewImage(item: job.images[index], autoRotate: job.autoRotate, limit: PreviewKey.thumbnail, interpolation: interpolation)
                .id(job.images[index].id)
        } else {
            Color.white
        }
    }
}

#Preview {
    HStack {
        CollagePreviewView(
            job: CollageJob(
                images: [],
                aspectRatio: .ratio3x2
            ),
            size: 300
        )

        CollagePreviewView(
            job: CollageJob(
                images: [],
                aspectRatio: .ratio16x9
            ),
            size: 300
        )

        CollagePreviewView(
            job: CollageJob(
                images: [],
                aspectRatio: .ratio1x1
            ),
            size: 300
        )
    }
    .padding()
}
