import Foundation

private let usesJapanese = Locale.preferredLanguages.first?.hasPrefix("ja") ?? false

/// Mac の表示言語が日本語なら日本語、それ以外なら英語を返す。
public func L(_ japanese: String, _ english: String) -> String {
    usesJapanese ? japanese : english
}
