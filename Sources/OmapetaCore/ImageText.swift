import CoreImage
import Foundation
import Vision

/// 画像から読み取った文字。
struct ImageText: Codable, Equatable {
    let image: String
    let text: String
    /// 読み取り方。変えたら TextReader.method を増やすと、前の方法で読んだ画像を読み直す。
    let method: Int
}

/// macOS の Vision で、画像に写った文字を読む。画像は外部に送らない。
public enum TextReader {
    public enum Failure: Error {
        case notAnImage
    }

    static let method = 1
    private static let maxScale = 3.0
    private static let maxPixels = 16_000_000.0

    public static func read(_ image: Data) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP", "en-US"]

        try VNImageRequestHandler(ciImage: enlarged(image)).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// 小さい文字を読めるように拡大する。大きな画像は拡大を控える。
    private static func enlarged(_ data: Data) throws -> CIImage {
        guard let image = CIImage(data: data), !image.extent.isEmpty else { throw Failure.notAnImage }

        let pixels = image.extent.width * image.extent.height
        let scale = min(maxScale, max(1, (maxPixels / pixels).squareRoot()))
        return image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
    }
}
