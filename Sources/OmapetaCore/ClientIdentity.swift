import CryptoKit
import Foundation
import Security

/// キーチェーンに入れずに、証明書と鍵の組を作る。Security.framework にあるが、ヘッダーで公開されていない関数。
@_silgen_name("SecIdentityCreate")
private func SecIdentityCreate(_ allocator: CFAllocator?, _ certificate: SecCertificate, _ key: SecKey) -> Unmanaged<SecIdentity>?

/// LocalSend 2.2 の端末は、送る側にも自己署名の証明書を求める。
/// 起動のたびに作り、メモリの中にだけ置く。
public struct ClientIdentity: @unchecked Sendable {
    public static let shared = ClientIdentity()

    public let certificate: Data
    let identity: SecIdentity?

    public var fingerprint: String { Self.fingerprint(of: certificate) }
    public var isUsable: Bool { identity != nil }

    init() {
        let key = P256.Signing.PrivateKey()
        certificate = Self.selfSigned(key)
        identity = Self.makeIdentity(certificate: certificate, key: key)
    }

    static func fingerprint(of certificate: Data) -> String {
        SHA256.hash(data: certificate).map { String(format: "%02X", $0) }.joined()
    }

    private static func makeIdentity(certificate: Data, key: P256.Signing.PrivateKey) -> SecIdentity? {
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        guard let certificate = SecCertificateCreateWithData(nil, certificate as CFData),
              let key = SecKeyCreateWithData(key.x963Representation as CFData, attributes as CFDictionary, nil)
        else { return nil }
        return SecIdentityCreate(nil, certificate, key)?.takeRetainedValue()
    }

    // MARK: X.509

    private static func selfSigned(_ key: P256.Signing.PrivateKey) -> Data {
        let ecdsaWithSHA256 = der(0x30, der(0x06, Data([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02])))
        let commonName = der(0x30, der(0x06, Data([0x55, 0x04, 0x03])) + der(0x0C, Data("LocalSend User".utf8)))
        let name = der(0x30, der(0x31, commonName))
        let version3 = der(0xA0, der(0x02, Data([2])))
        let serial = der(0x02, Data([1]))
        let day: TimeInterval = 24 * 60 * 60
        let validity = der(0x30, utcTime(Date(timeIntervalSinceNow: -day)) + utcTime(Date(timeIntervalSinceNow: 3650 * day)))

        let body = der(0x30, version3 + serial + ecdsaWithSHA256 + name + validity + name + key.publicKey.derRepresentation)
        // P256 の署名は、乱数の生成に失敗しない限り例外を出さない。
        let signature = try! key.signature(for: body).derRepresentation
        return der(0x30, body + ecdsaWithSHA256 + der(0x03, Data([0]) + signature))
    }

    private static func utcTime(_ date: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyMMddHHmmss'Z'"
        return der(0x17, Data(formatter.string(from: date).utf8))
    }

    private static func der(_ tag: UInt8, _ content: Data) -> Data {
        let count = content.count
        let length: [UInt8] = count < 0x80 ? [UInt8(count)]
            : count < 0x100 ? [0x81, UInt8(count)]
            : [0x82, UInt8(count >> 8), UInt8(count & 0xFF)]
        return Data([tag] + length) + content
    }
}
