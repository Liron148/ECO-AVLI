import CryptoKit
import Foundation
import Security

/// A random secret that belongs to this installation. It lets the widget and the notification
/// extension ask the server for the latest note without loading the Firebase SDK.
/// Stored in the Keychain under the App Group, never synced and never in a backup.
struct DeviceCredential: Codable, Sendable {
    var deviceId: String
    var secret: String

    var secretHash: String {
        SHA256.hash(data: Data(secret.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "lovenote.device",
         kSecAttrAccount: "credential",
         kSecAttrAccessGroup: AppEnvironment.appGroup]
    }

    static func load() -> DeviceCredential? {
        var query = query
        query[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(DeviceCredential.self, from: data)
    }

    static func loadOrCreate() throws -> DeviceCredential {
        if let existing = load() { return existing }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw KeychainError(status: -1) }
        let secret = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let new = DeviceCredential(deviceId: UUID().uuidString, secret: secret)
        var item = query
        item[kSecValueData] = try JSONEncoder().encode(new)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return new
    }

    struct KeychainError: Error { let status: OSStatus }
}
