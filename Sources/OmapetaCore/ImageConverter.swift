import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 画像の大きさと形式を変える。
public enum ImageConverter {
    public enum Format: String, CaseIterable, Sendable {
        case png, jpeg, heic, avif

        public var type: UTType {
            switch self {
            case .png: .png
            case .jpeg: .jpeg
            case .heic: .heic
            case .avif: UTType("public.avif")!
            }
        }

        public var fileExtension: String { self == .jpeg ? "jpg" : rawValue }

        /// この Mac で書き出せる形式。
        public static let available: [Format] = {
            let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
            return allCases.filter { writable.contains($0.type.identifier) }
        }()
    }

    public struct Options: Equatable, Sendable {
        public var width: Int
        public var height: Int
        public var format = Format.png
        /// 10〜100。PNG では使わない。
        public var quality = 80.0

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    public enum Failure: Error {
        case notAnImage, cannotWrite
    }

    /// 向きを直した後の大きさ。
    public static func size(of data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? (height, width) : (width, height)
    }

    /// 撮影場所などの付加情報は残さない。
    public static func convert(_ data: Data, _ options: Options) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let size = size(of: data) else { throw Failure.notAnImage }
        let upright: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, upright as CFDictionary) else { throw Failure.notAnImage }

        let resized = try draw(image, options)
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, options.format.type.identifier as CFString, 1, nil) else {
            throw Failure.cannotWrite
        }
        let quality = [kCGImageDestinationLossyCompressionQuality: options.quality / 100]
        CGImageDestinationAddImage(destination, resized, quality as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotWrite }
        return output as Data
    }

    private static func draw(_ image: CGImage, _ options: Options) throws -> CGImage {
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: options.width, height: options.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.cannotWrite }
        let bounds = CGRect(x: 0, y: 0, width: options.width, height: options.height)
        // JPEG は透明を持てず、そのままだと黒くなる。
        if options.format == .jpeg {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(bounds)
        }
        context.interpolationQuality = .high
        context.draw(image, in: bounds)
        guard let result = context.makeImage() else { throw Failure.cannotWrite }
        return result
    }
}
