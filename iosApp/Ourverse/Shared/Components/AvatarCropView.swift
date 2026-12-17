import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Square crop for the profile photo: drag and pinch inside a circle, then export a 512 × 512 JPEG.
/// The JPEG is drawn from pixels only, so it carries no EXIF / GPS metadata.
struct AvatarCropView: View {
    let image: UIImage
    let onDone: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private static let output: CGFloat = 512
    private static let maxBytes = 1_000_000

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height) - 32
                ZStack {
                    Color.black.ignoresSafeArea()
                    imageLayer(side: side)
                        .frame(width: side, height: side)
                        .clipped()
                        .overlay {
                            // Dim the corners outside the circle.
                            Path { p in
                                let rect = CGRect(x: 0, y: 0, width: side, height: side)
                                p.addRect(rect)
                                p.addEllipse(in: rect)
                            }
                            .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                            .allowsHitTesting(false)
                            Circle().stroke(.white.opacity(0.9), lineWidth: 1)
                        }
                        .contentShape(Rectangle())
                        .gesture(dragGesture(side: side).simultaneously(with: pinchGesture(side: side)))
                        .accessibilityLabel(Text("Kéo và chụm để căn ảnh trong vòng tròn"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear { cropSide = side }
                .onChange(of: side) { _, new in cropSide = new }
            }
            .navigationTitle("Ảnh đại diện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Dùng ảnh") {
                        if let data = render() { onDone(data) }
                        dismiss()
                    }
                }
            }
        }
    }

    @State private var cropSide: CGFloat = 300

    private func displaySize(side: CGFloat) -> CGSize {
        let w = image.size.width, h = image.size.height
        let fill = side / max(min(w, h), 1)
        return CGSize(width: w * fill * scale, height: h * fill * scale)
    }

    private func imageLayer(side: CGFloat) -> some View {
        let size = displaySize(side: side)
        return Image(uiImage: image)
            .resizable()
            .frame(width: size.width, height: size.height)
            .offset(offset)
    }

    /// Keeps the image covering the whole square.
    private func clamped(_ proposed: CGSize, side: CGFloat) -> CGSize {
        let size = displaySize(side: side)
        let maxX = max((size.width - side) / 2, 0), maxY = max((size.height - side) / 2, 0)
        return CGSize(width: min(max(proposed.width, -maxX), maxX), height: min(max(proposed.height, -maxY), maxY))
    }

    private func dragGesture(side: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                offset = clamped(CGSize(width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height), side: side)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private func pinchGesture(side: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(lastScale * value.magnification, 1), 5)
                offset = clamped(offset, side: side)
            }
            .onEnded { _ in
                lastScale = scale
                lastOffset = offset
            }
    }

    private func render() -> Data? {
        let side = cropSide
        let k = Self.output / side
        let size = displaySize(side: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: CGSize(width: Self.output, height: Self.output), format: format).image { _ in
            let rect = CGRect(x: (Self.output - size.width * k) / 2 + offset.width * k,
                              y: (Self.output - size.height * k) / 2 + offset.height * k,
                              width: size.width * k, height: size.height * k)
            image.draw(in: rect)
        }
        guard let cg = rendered.cgImage else { return nil }
        for quality in [0.85, 0.75, 0.6] {
            let out = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if out.length <= Self.maxBytes { return out as Data }
        }
        return nil
    }

    /// Picked photo, downsampled with its orientation applied so the crop sees upright pixels.
    nonisolated static func loadImage(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
