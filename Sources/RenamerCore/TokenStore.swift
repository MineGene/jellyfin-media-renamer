import Foundation
import Security

/// The TMDB API read access token, kept only in the Keychain.
public struct TokenStore: Sendable {
    public enum Failure: Error, Equatable {
        case empty
        case keychain(OSStatus)
    }

    public let service: String
    public let account: String

    public init(
        service: String = "io.github.minegene.JellyfinMediaRenamer", account: String = "TMDB"
    ) {
        self.service = service
        self.account = account
    }

    /// Trims whitespace and a pasted `Bearer ` prefix. Returns nil when nothing is left.
    public static func normalized(_ input: String) -> String? {
        var token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let rest = token.dropFirst(6)
        if token.lowercased().hasPrefix("bearer"), rest.first?.isWhitespace ?? true {
            token = rest.trimmingCharacters(in: .whitespaces)
        }
        return token.isEmpty ? nil : token
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    /// Saves the token, replacing any saved one.
    public func save(_ input: String) throws(Failure) {
        guard let token = Self.normalized(input) else { throw .empty }
        let data = Data(token.utf8)
        var status = SecItemUpdate(
            query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "Jellyfin Media Renamer TMDB token"
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw .keychain(status) }
    }

    /// The saved token, or nil when none is saved.
    public func read() throws(Failure) -> String? {
        var item = query
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw .keychain(status)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Whether a token is saved. Reads attributes only, so it never shows a Keychain prompt.
    public var hasToken: Bool {
        var item = query
        item[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(item as CFDictionary, nil) == errSecSuccess
    }

    /// Removes the saved token. Removing when none is saved is not an error.
    public func remove() throws(Failure) {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw .keychain(status)
        }
    }
}
