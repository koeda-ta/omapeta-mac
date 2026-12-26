import Foundation

/// 色の読み取りと形式の変換。各成分は 0〜1 で持つ。
public struct ColorValue: Equatable, Sendable {
    public enum Format: String, CaseIterable, Sendable {
        case hex = "HEX", rgb = "RGB", hsl = "HSL", oklch = "OKLCH"
    }

    public var red, green, blue, alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }

    // MARK: 読み取り

    public init?(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.count <= 64 else { return nil }
        guard let color = Self.hex(value) ?? Self.function(value) else { return nil }
        self = color
    }

    private static func hex(_ value: String) -> ColorValue? {
        guard value.hasPrefix("#") else { return nil }
        var digits = String(value.dropFirst())
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }

        if digits.count <= 4 { digits = digits.map { "\($0)\($0)" }.joined() }
        let parts = stride(from: 0, to: digits.count, by: 2).map { start in
            Double(Int(digits.dropFirst(start).prefix(2), radix: 16)!) / 255
        }
        return ColorValue(red: parts[0], green: parts[1], blue: parts[2], alpha: parts.count > 3 ? parts[3] : 1)
    }

    /// 数値と、% や deg の単位。
    private struct Argument {
        let number: Double
        let isPercent: Bool

        init?(_ text: Substring) {
            guard let match = text.wholeMatch(of: #/([+-]?(?:\d+\.?\d*|\.\d+))(%|deg)?/#), let number = Double(match.1) else { return nil }
            self.number = number
            isPercent = match.2 == "%"
        }

        func scaled(_ whole: Double) -> Double { isPercent ? number / 100 * whole : number }
    }

    private static func function(_ value: String) -> ColorValue? {
        guard let match = value.wholeMatch(of: #/(rgb|hsl|oklch)a?\(([^()]+)\)/#) else { return nil }
        let texts = match.2.split { $0.isWhitespace || $0 == "," || $0 == "/" }
        let arguments = texts.compactMap(Argument.init)
        guard arguments.count == texts.count, (3...4).contains(arguments.count) else { return nil }

        let alpha = arguments.count > 3 ? unit(arguments[3].scaled(1)) : 1
        switch match.1 {
        case "rgb":
            let parts = arguments.prefix(3).map { unit($0.scaled(255) / 255) }
            return ColorValue(red: parts[0], green: parts[1], blue: parts[2], alpha: alpha)
        case "hsl":
            return ColorValue(hue: arguments[0].number, saturation: unit(arguments[1].number / 100),
                              lightness: unit(arguments[2].number / 100), alpha: alpha)
        default:
            return ColorValue(okLightness: unit(arguments[0].scaled(1)), chroma: max(0, arguments[1].scaled(0.4)),
                              hue: arguments[2].number, alpha: alpha)
        }
    }

    private static func unit(_ value: Double) -> Double { max(0, min(1, value)) }

    // MARK: HSL

    public init(hue: Double, saturation: Double, lightness: Double, alpha: Double = 1) {
        let turned = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        func channel(_ n: Double) -> Double {
            let k = (n + turned / 30).truncatingRemainder(dividingBy: 12)
            return lightness - saturation * min(lightness, 1 - lightness) * max(-1, min(k - 3, 9 - k, 1))
        }
        self.init(red: channel(0), green: channel(8), blue: channel(4), alpha: alpha)
    }

    public var hsl: (hue: Double, saturation: Double, lightness: Double) {
        let high = max(red, green, blue), low = min(red, green, blue)
        let light = (high + low) / 2, delta = high - low
        guard delta > 1e-9 else { return (0, 0, light) }

        let sector = high == red ? (green - blue) / delta + (green < blue ? 6 : 0)
            : high == green ? (blue - red) / delta + 2 : (red - green) / delta + 4
        return (sector * 60, delta / (1 - abs(2 * light - 1)), light)
    }

    // MARK: OKLCH

    private init(okLightness: Double, chroma: Double, hue: Double, alpha: Double) {
        let a = chroma * cos(hue * .pi / 180), b = chroma * sin(hue * .pi / 180)
        let l = pow(okLightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(okLightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(okLightness - 0.0894841775 * a - 1.291485548 * b, 3)
        func encoded(_ v: Double) -> Double {
            Self.unit(v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055)
        }
        self.init(red: encoded(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                  green: encoded(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                  blue: encoded(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s), alpha: alpha)
    }

    private var oklch: (lightness: Double, chroma: Double, hue: Double) {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = linear(red), g = linear(green), b = linear(blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let A = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
        let chroma = hypot(A, B)
        let hue = chroma < 1e-4 ? 0 : (atan2(B, A) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return (0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, chroma, hue)
    }

    // MARK: 書き出し

    public func text(_ format: Format) -> String {
        let bytes = [red, green, blue].map { Int(($0 * 255).rounded()) }
        let tail = alpha < 1 ? " / " + Self.short(alpha, 2) : ""

        switch format {
        case .hex:
            let all = alpha < 1 ? bytes + [Int((alpha * 255).rounded())] : bytes
            return "#" + all.map { String(format: "%02x", $0) }.joined()
        case .rgb:
            return "rgb(" + bytes.map(String.init).joined(separator: " ") + tail + ")"
        case .hsl:
            let (h, s, l) = hsl
            return "hsl(\(Self.short(h, 0)) \(Self.short(s * 100, 0))% \(Self.short(l * 100, 0))%\(tail))"
        case .oklch:
            let (l, c, h) = oklch
            return "oklch(\(Self.short(l * 100, 1))% \(Self.short(c, 3)) \(Self.short(h, 1))\(tail))"
        }
    }

    /// 末尾の 0 を付けない小数。
    private static func short(_ value: Double, _ digits: Int) -> String {
        let scale = pow(10, Double(digits))
        let rounded = (value * scale).rounded() / scale
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}
