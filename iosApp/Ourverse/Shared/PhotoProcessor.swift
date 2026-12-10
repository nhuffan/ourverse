import Foundation
import ImageIO
import Shared
import UniformTypeIdentifiers

/// Spec §8 photo pipeline: longest edge ≤ 1600 px, orientation applied, re-encoded as JPEG with no
/// metadata (no EXIF / GPS), aiming for ≤ 1 MB with a hard cap of 2 MB. Runs off the main actor.
struct ProcessedPhoto: Sendable {
    let fileName: String
    let width: Int
    let height: Int
    let byteSize: Int

    var local: LocalPhoto {
        LocalPhoto(fileName: fileName, width: Int32(width), height: Int32(height), byteSize: Int32(byteSize), mimeType: "image/jpeg")
    }
}

enum PhotoProcessor {
    enum Failure: Error { case unreadable, tooLarge }

    static let maxEdge = 1600
    static let targetBytes = 1_000_000
    static let maxBytes = 2 * 1024 * 1024

    static func process(_ data: Data, into directory: URL) throws -> ProcessedPhoto {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { throw Failure.unreadable }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, // bake EXIF orientation into pixels
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Failure.unreadable
        }

        var encoded: Data?
        for quality in [0.82, 0.72, 0.62, 0.52, 0.42] {
            let out = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw Failure.unreadable
            }
            // Only the compression quality is passed: no source properties, so no EXIF/GPS/TIFF metadata.
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }
            encoded = out as Data
            if out.length <= targetBytes { break }
        }
        guard let jpeg = encoded, jpeg.count <= maxBytes else { throw Failure.tooLarge }

        let name = UUID().uuidString.lowercased() + ".jpg"
        try jpeg.write(to: directory.appendingPathComponent(name),
                       options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return ProcessedPhoto(fileName: name, width: image.width, height: image.height, byteSize: jpeg.count)
    }
}
