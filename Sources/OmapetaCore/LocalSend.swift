import Foundation
import UniformTypeIdentifiers

/// LocalSend プロトコル v2 の、探すところと送るところ。
/// https://github.com/localsend/protocol
public enum LocalSend {
    public static let port = 53317

    public struct Device: Equatable, Identifiable, Sendable {
        public let ip: String
        public let port: Int
        public let scheme: String
        public let alias: String
        public let model: String
        /// 見つけたときの証明書の SHA-256。送る相手が同じかを確かめる。HTTP なら nil。
        public let certificate: String?
        public var id: String { "\(ip):\(port)" }
    }

    /// 送るもの 1 つ。
    public enum Payload: Equatable, Sendable {
        case text(String)
        case image(Data)
        case file(URL)
    }

    public enum Failure: LocalizedError, Equatable {
        case pinRequired, rejected, busy, unexpected(Int), notAFile(String), imageMissing

        public var errorDescription: String? {
            switch self {
            case .pinRequired: L("PIN が必要な端末には送れません", "Devices that ask for a PIN are not supported")
            case .rejected: L("相手に断られました", "The other device declined")
            case .busy: L("相手がほかの受信中です", "The other device is busy")
            case .unexpected(let status): L("相手がエラーを返しました（\(status)）", "The other device returned an error (\(status))")
            case .notAFile(let name): L("\(name) は送れません（ないか、フォルダです）", "\(name) cannot be sent (missing, or a folder)")
            case .imageMissing: L("画像を読めませんでした", "The image could not be read")
            }
        }
    }

    /// 続いた文章は 1 つにまとめ、画像とファイルは 1 つずつ送る。
    public static func payloads(_ contents: [Entry.Content], image: (String) -> Data?) throws -> [Payload] {
        var texts: [String] = []
        var files: [Payload] = []
        for content in contents {
            switch content {
            case .text(let text): texts.append(text)
            case .image(let name):
                guard let png = image(name) else { throw Failure.imageMissing }
                files.append(.image(png))
            case .files(let paths):
                files += paths.map { .file(URL(fileURLWithPath: $0)) }
            }
        }
        let message = texts.isEmpty ? [] : [Payload.text(texts.joined(separator: "\n"))]
        return message + files
    }

    // MARK: 探す

    /// 自分のアドレスと同じ /24 を調べる。広いネットワークでも周りの 254 台まで。
    public static func neighbors(of own: [String]) -> [String] {
        let hosts = own.filter(isPrivate).flatMap { address -> [String] in
            let prefix = address.split(separator: ".").prefix(3).joined(separator: ".")
            return (1...254).map { "\(prefix).\($0)" }
        }
        return Array(Set(hosts).subtracting(own)).sorted { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    private static func isPrivate(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 10 || (parts[0] == 172 && (16...31).contains(parts[1])) || (parts[0] == 192 && parts[1] == 168)
    }

    /// Wi-Fi と有線の IPv4 アドレス。VPN や仮想のネットワークには送り先がいないので除く。
    public static func ownAddresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }

        return sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap { pointer in
            guard let interface = pointer?.pointee,
                  String(cString: interface.ifa_name).hasPrefix("en"),
                  let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET)
            else { return nil }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { return nil }
            return String(cString: host)
        }
    }

    public static func discover(hosts: [String], port: Int = port) async -> [Device] {
        await withTaskGroup(of: Device?.self) { group in
            var waiting = hosts.makeIterator()
            // 一度に調べる数を絞る。
            for _ in 0..<64 {
                if let ip = waiting.next() { group.addTask { await probe(ip, port: port) } }
            }

            var found: [Device] = []
            for await device in group {
                if let device { found.append(device) }
                if let ip = waiting.next() { group.addTask { await probe(ip, port: port) } }
            }
            return found.sorted { $0.alias.localizedStandardCompare($1.alias) == .orderedAscending }
        }
    }

    private struct Info: Decodable {
        let alias: String
        let deviceModel: String?
    }

    private static func probe(_ ip: String, port: Int) async -> Device? {
        for scheme in ["https", "http"] {
            guard let url = URL(string: "\(scheme)://\(ip):\(port)/api/localsend/v2/info") else { return nil }
            let trust = Trust(expected: nil)
            let session = session(trust, timeout: 1.5)
            defer { session.finishTasksAndInvalidate() }

            do {
                let (data, _) = try await session.data(from: url)
                let info = try JSONDecoder().decode(Info.self, from: data)
                let alias = String(info.alias.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60))
                return Device(ip: ip, port: port, scheme: scheme, alias: alias.isEmpty ? ip : alias,
                              model: String((info.deviceModel ?? "").prefix(40)), certificate: trust.seen)
            } catch let error as URLError where error.code == .timedOut || error.code == .cannotConnectToHost {
                return nil
            } catch {
                continue
            }
        }
        return nil
    }

    // MARK: 送る

    private struct Offer: Encodable {
        struct Sender: Encodable {
            let alias: String
            let version = "2.0"
            let deviceModel = "Mac"
            let deviceType = "desktop"
            let fingerprint = ClientIdentity.shared.fingerprint
            let port = LocalSend.port
            let `protocol` = "https"
        }

        struct File: Encodable {
            let id: String
            let fileName: String
            let size: Int
            let fileType: String
            let preview: String?
        }

        let info: Sender
        let files: [String: File]
    }

    private struct Accepted: Decodable {
        let sessionId: String
        let files: [String: String]
    }

    /// 文章はメッセージとして先に送る。ファイルと混ぜると、相手には .txt のファイルに見える。
    public static func send(_ payloads: [Payload], to device: Device, as alias: String) async throws {
        let messages = payloads.filter { if case .text = $0 { true } else { false } }
        let files = payloads.filter { !messages.contains($0) }

        let session = session(Trust(expected: device.certificate), timeout: 300)
        defer { session.finishTasksAndInvalidate() }

        for group in [messages, files] where !group.isEmpty {
            try await transfer(group, to: device, as: alias, over: session)
        }
    }

    private static func transfer(_ payloads: [Payload], to device: Device, as alias: String, over session: URLSession) async throws {
        var files: [String: Offer.File] = [:]
        var bodies: [String: Payload] = [:]
        for payload in payloads {
            let id = UUID().uuidString
            files[id] = try describe(payload, id: id)
            bodies[id] = payload
        }

        var request = URLRequest(url: endpoint(device, "prepare-upload"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Offer(info: .init(alias: alias), files: files))

        let (data, response) = try await session.data(for: request)
        // 204 は、相手がもう受け取り終えたという返事。
        if try status(response) == 204 { return }

        let accepted = try JSONDecoder().decode(Accepted.self, from: data)
        for (id, token) in accepted.files {
            guard let payload = bodies[id] else { continue }
            let query = [("sessionId", accepted.sessionId), ("fileId", id), ("token", token)]
            var upload = URLRequest(url: endpoint(device, "upload", query: query))
            upload.httpMethod = "POST"

            let (_, result) = switch payload {
            case .text(let text): try await session.upload(for: upload, from: Data(text.utf8))
            case .image(let png): try await session.upload(for: upload, from: png)
            case .file(let url): try await session.upload(for: upload, fromFile: url)
            }
            _ = try status(result)
        }
    }

    private static func describe(_ payload: Payload, id: String) throws -> Offer.File {
        switch payload {
        case .text(let text):
            return .init(id: id, fileName: id + ".txt", size: text.utf8.count, fileType: "text/plain", preview: text)
        case .image(let png):
            return .init(id: id, fileName: "omapeta-\(id.prefix(8)).png", size: png.count, fileType: "image/png", preview: nil)
        case .file(let url):
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentTypeKey])
            guard values?.isRegularFile == true, let size = values?.fileSize else {
                throw Failure.notAFile(url.lastPathComponent)
            }
            let type = values?.contentType?.preferredMIMEType ?? "application/octet-stream"
            return .init(id: id, fileName: url.lastPathComponent, size: size, fileType: type, preview: nil)
        }
    }

    private static func endpoint(_ device: Device, _ name: String, query: [(String, String)] = []) -> URL {
        var components = URLComponents()
        components.scheme = device.scheme
        components.host = device.ip
        components.port = device.port
        components.path = "/api/localsend/v2/" + name
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
            // そのままの + は、受け取る側で空白になる。
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return components.url!
    }

    private static func status(_ response: URLResponse) throws -> Int {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200, 204: return status
        case 401: throw Failure.pinRequired
        case 403: throw Failure.rejected
        case 409: throw Failure.busy
        default: throw Failure.unexpected(status)
        }
    }

    private static func session(_ trust: Trust, timeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        // 同じネットワークの端末へは、プロキシを通さない。
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration, delegate: trust, delegateQueue: nil)
    }

    /// 端末の証明書は自己署名なので、発行元ではなく証明書そのものを覚えて比べる。
    private final class Trust: NSObject, URLSessionDelegate, @unchecked Sendable {
        private let expected: String?
        private(set) var seen: String?

        init(expected: String?) {
            self.expected = expected
        }

        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
            async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodClientCertificate {
                guard let identity = ClientIdentity.shared.identity else { return (.performDefaultHandling, nil) }
                return (.useCredential, URLCredential(identity: identity, certificates: nil, persistence: .none))
            }

            guard let trust = challenge.protectionSpace.serverTrust,
                  let certificate = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
            else { return (.performDefaultHandling, nil) }

            let hash = ClientIdentity.fingerprint(of: SecCertificateCopyData(certificate) as Data)
            seen = hash
            guard expected == nil || expected == hash else { return (.cancelAuthenticationChallenge, nil) }
            return (.useCredential, URLCredential(trust: trust))
        }
    }
}
