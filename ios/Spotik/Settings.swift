import Foundation
import Security

/// Server address (UserDefaults) and API token (Keychain).
final class Settings: ObservableObject {
    static let defaultServer = "https://135.106.195.70:8443"
    private let tokenKey = "spotik.token"

    @Published var server: String { didSet { UserDefaults.standard.set(server, forKey: "server") } }
    @Published var token: String { didSet { Self.keychainSet(tokenKey, token) } }

    init() {
        server = UserDefaults.standard.string(forKey: "server") ?? Self.defaultServer
        token = Self.keychainGet("spotik.token") ?? ""
        #if DEBUG
        if let t = UserDefaults.standard.string(forKey: "debugToken") { token = t }  // launch arg: -debugToken <token>
        #endif
    }

    var isConfigured: Bool { !token.isEmpty && URL(string: server)?.host != nil }
    var api: API { API(base: URL(string: server)!, token: token) }

    private static func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrAccount: key, kSecAttrService: "spotik"]
    }

    private static func keychainGet(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func keychainSet(_ key: String, _ value: String) {
        SecItemDelete(query(key) as CFDictionary)
        guard !value.isEmpty else { return }
        var q = query(key)
        q[kSecValueData] = Data(value.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}
