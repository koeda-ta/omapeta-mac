import Foundation

/// URL のページのタイトルと説明とアイコン。
public struct PageInfo: Equatable, Sendable {
    public var title = ""
    public var summary = ""
    public var icon: Data?

    public init() {}

    private static let pageLimit = 512 * 1024
    private static let iconLimit = 200 * 1024

    public static func load(_ url: URL) async -> PageInfo {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration, delegate: PublicOnly(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        guard let page = await fetch(url, limit: pageLimit, over: session), page.type.contains("html") else { return PageInfo() }
        var info = PageInfo(html: decode(page.data, page.encoding))
        let link = iconLink(in: decode(page.data, page.encoding)) ?? "/favicon.ico"
        if let iconURL = URL(string: link, relativeTo: page.url)?.absoluteURL {
            info.icon = await fetch(iconURL, limit: iconLimit, over: session)?.data
        }
        return info
    }

    // MARK: HTML

    init(html: String) {
        title = Self.clean(html.firstMatch(of: #/(?is)<title[^>]*>(.*?)</title>/#).map { String($0.1) } ?? "", limit: 200)
        let description = Self.tags("meta", in: html).first { tag in
            ["description", "og:description"].contains((Self.attribute("name", of: tag) ?? Self.attribute("property", of: tag) ?? "").lowercased())
        }
        summary = Self.clean(description.flatMap { Self.attribute("content", of: $0) } ?? "", limit: 400)
    }

    static func iconLink(in html: String) -> String? {
        tags("link", in: html)
            .first { (attribute("rel", of: $0) ?? "").lowercased().split(separator: " ").contains("icon") }
            .flatMap { attribute("href", of: $0) }
    }

    private static func tags(_ name: String, in html: String) -> [String] {
        guard let pattern = try? Regex("(?is)<\(name)\\s[^>]*>") else { return [] }
        return html.matches(of: pattern).map { String(html[$0.range]) }
    }

    private static func attribute(_ name: String, of tag: String) -> String? {
        guard let pattern = try? Regex("(?is)\\s\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"),
              let match = tag.firstMatch(of: pattern) else { return nil }
        return (1...3).lazy.compactMap { match.output[$0].substring }.first.map(String.init)
    }

    private static func clean(_ text: String, limit: Int) -> String {
        let plain = CFXMLCreateStringByUnescapingEntities(nil, text as CFString, nil) as String? ?? text
        return String(plain.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(limit))
    }

    private static func decode(_ data: Data, _ encoding: String?) -> String {
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
        let name = encoding ?? head.firstMatch(of: #/(?i)charset=["']?([\w-]+)/#).map { String($0.1) } ?? "utf-8"
        let code = CFStringConvertEncodingToNSStringEncoding(CFStringConvertIANACharSetNameToEncoding(name as CFString))
        return String(data: data, encoding: .init(rawValue: code)) ?? String(decoding: data, as: UTF8.self)
    }

    // MARK: 通信

    private static func fetch(_ url: URL, limit: Int, over session: URLSession) async -> (url: URL, type: String, encoding: String?, data: Data)? {
        guard isPublic(url), let (bytes, response) = try? await session.bytes(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= limit { break }
            }
        } catch {
            return nil
        }
        return (http.url ?? url, http.mimeType ?? "", http.textEncodingName, data)
    }

    /// 移動先も、公開されたサーバーだけに限る。
    private final class PublicOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            request.url.map(PageInfo.isPublic) == true ? request : nil
        }
    }

    /// 社内や自宅の機器へ勝手に接続しないよう、公開アドレスだけを許す。
    static func isPublic(_ url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host(percentEncoded: false), url.user == nil else { return false }
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return false }
        defer { freeaddrinfo(list) }

        let addresses = sequence(first: list, next: { $0?.pointee.ai_next }).compactMap { $0?.pointee.ai_addr }
        return !addresses.isEmpty && addresses.allSatisfy(isPublicAddress)
    }

    private static func isPublicAddress(_ address: UnsafeMutablePointer<sockaddr>) -> Bool {
        if address.pointee.sa_family == UInt8(AF_INET) {
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                isPublicIPv4(UInt32(bigEndian: $0.pointee.sin_addr.s_addr))
            }
        }
        guard address.pointee.sa_family == UInt8(AF_INET6) else { return false }
        return address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { pointer in
            let bytes = withUnsafeBytes(of: pointer.pointee.sin6_addr) { Array($0) }
            // IPv4 を包んだアドレスは、中の IPv4 で判断する。それ以外は 2000::/3 だけが公開アドレス。
            let isMapped = bytes.prefix(10).allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
            let isTranslated = bytes.prefix(12) == [0, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0]
            if isMapped || isTranslated { return isPublicIPv4(bytes.suffix(4).reduce(0) { $0 << 8 | UInt32($1) }) }
            return bytes[0] & 0xE0 == 0x20
        }
    }

    private static func isPublicIPv4(_ address: UInt32) -> Bool {
        let blocked: [(UInt32, Int)] = [
            (0x0000_0000, 8), (0x0A00_0000, 8), (0x6440_0000, 10), (0x7F00_0000, 8), (0xA9FE_0000, 16), (0xAC10_0000, 12),
            (0xC000_0000, 24), (0xC000_0200, 24), (0xC0A8_0000, 16), (0xC612_0000, 15), (0xC633_6400, 24), (0xCB00_7100, 24), (0xE000_0000, 3),
        ]
        return !blocked.contains { network, bits in address >> (32 - bits) == network >> (32 - bits) }
    }
}
