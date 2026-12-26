import CryptoKit
import Foundation
import Security

/// 保存するファイルの暗号化と復号。
public struct Vault: Sendable {
    public enum Failure: LocalizedError, Equatable {
        case damaged(String), keyMissing, keychain(OSStatus)

        public var errorDescription: String? {
            switch self {
            case .damaged(let name): L("\(name) を復号できません。鍵が違うか、ファイルが壊れています", "\(name) could not be decrypted. The key is wrong or the file is damaged")
            case .keyMissing: L("履歴を復号する鍵が、キーチェーンにありません", "The key for your history is not in the keychain")
            case .keychain(let status):
                L("キーチェーンの鍵を使えません: ", "The keychain key cannot be used: ") + (SecCopyErrorMessageString(status, nil) as String? ?? "\(status)")
            }
        }
    }

    private static let magic = Data("OMAPETA1".utf8)
    private let key: SymmetricKey

    public init(key: SymmetricKey) {
        self.key = key
    }

    public static func isSealed(_ data: Data) -> Bool {
        data.starts(with: magic)
    }

    /// ほかのファイルとすり替えられないよう、名前も一緒に確かめる。
    func seal(_ data: Data, name: String) throws -> Data {
        // 標準の 12 バイトの nonce を使うので、combined は必ず得られる。
        try Self.magic + AES.GCM.seal(data, using: key, authenticating: Data(name.utf8)).combined!
    }

    func open(_ data: Data, name: String) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: data.dropFirst(Self.magic.count))
            return try AES.GCM.open(box, using: key, authenticating: Data(name.utf8))
        } catch {
            throw Failure.damaged(name)
        }
    }

    /// 中身のハッシュがファイル名から分からないよう、鍵を混ぜる。
    func digest(_ data: Data) -> String {
        HMAC<SHA256>.authenticationCode(for: data, using: key).map { String(format: "%02x", $0) }.joined()
    }
}

/// 鍵の置き場所。
public enum KeychainKey {
    /// canCreate が false のときに鍵がなければ、新しく作らずに止める。作ると、前の履歴を読めないまま上書きしてしまう。
    public static func load(service: String, canCreate: Bool) throws -> SymmetricKey {
        let item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "history-key",
        ]
        if let key = try find(item) { return key }
        guard canCreate else { throw Vault.Failure.keyMissing }

        let key = SymmetricKey(size: .bits256)
        var added = item
        added[kSecAttrLabel] = service
        added[kSecValueData] = key.withUnsafeBytes { Data($0) }
        let status = SecItemAdd(added as CFDictionary, nil)
        guard status == errSecSuccess else { throw Vault.Failure.keychain(status) }

        // 読み戻せない鍵で暗号化すると、二度と開けなくなる。
        guard try find(item) == key else { throw Vault.Failure.keyMissing }
        return key
    }

    private static func find(_ item: [CFString: Any]) throws -> SymmetricKey? {
        var query = item
        query[kSecReturnData] = true
        var found: CFTypeRef?

        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data, data.count == 32 else {
            throw Vault.Failure.keychain(status)
        }
        return SymmetricKey(data: data)
    }
}
