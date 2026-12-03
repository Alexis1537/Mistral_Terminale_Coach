import Foundation
import Security
#if !os(macOS)
import LocalAuthentication
#endif

enum KeychainHelper {
    private static let service = "ai.mistral.coach-hlp"
    private static let account = "mistralApiKey"

    private enum Lookup {
        case notRead, found(String), unavailable(OSStatus)
    }

    private static var lookup = Lookup.notRead
    private static let verrou = NSLock()

    private static var requeteBase: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    static func save(_ value: String) throws {
        verrou.lock()
        defer { verrou.unlock() }

        let data = Data(value.utf8)
        var status = SecItemUpdate(requeteBase as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = requeteBase
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        lookup = .found(value)
    }

    static func load(allowInteraction: Bool = false) -> String? {
        verrou.lock()
        defer { verrou.unlock() }

        switch lookup {
        case .found(let value): return value
        case .unavailable where !allowInteraction: return nil
        default: break
        }

        var query = requeteBase
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        #if !os(macOS)
        if !allowInteraction {
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }
        #endif

        var result: CFTypeRef?
        let status = copyMatching(query as CFDictionary, result: &result, allowInteraction: allowInteraction)
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            lookup = .unavailable(status)
            return nil
        }
        lookup = .found(value)
        return value
    }

    private static func copyMatching(
        _ query: CFDictionary,
        result: inout CFTypeRef?,
        allowInteraction: Bool
    ) -> OSStatus {
        #if os(macOS)
        if !allowInteraction {
            // Le trousseau de session historique ne respecte pas le réglage par requête.
            // Le verrou sérialise nos opérations pendant ce réglage temporaire du processus.
            var interactionAllowed = DarwinBoolean(false)
            let readStatus = SecKeychainGetUserInteractionAllowed(&interactionAllowed)
            guard readStatus == errSecSuccess else { return readStatus }
            let writeStatus = SecKeychainSetUserInteractionAllowed(false)
            guard writeStatus == errSecSuccess else { return writeStatus }
            defer { SecKeychainSetUserInteractionAllowed(interactionAllowed.boolValue) }
            return SecItemCopyMatching(query, &result)
        }
        #endif
        return SecItemCopyMatching(query, &result)
    }

    static var accessFailed: Bool {
        verrou.lock()
        defer { verrou.unlock() }
        if case .unavailable(let status) = lookup {
            return status != errSecItemNotFound
        }
        return false
    }

    static func delete() {
        verrou.lock()
        defer { verrou.unlock() }
        let status = SecItemDelete(requeteBase as CFDictionary)
        lookup = .unavailable(status == errSecSuccess ? errSecItemNotFound : status)
    }

    // MARK: - Jeton GitHub optionnel (pour envoyer les retours de Claudia dans FEEDBACK_CLAUDIA.md)

    private static let githubAccount = "githubFeedbackToken"
    private static var githubLookup = Lookup.notRead

    private static var requeteGitHub: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: githubAccount
        ]
    }

    static func saveGitHubToken(_ value: String) throws {
        verrou.lock()
        defer { verrou.unlock() }

        let data = Data(value.utf8)
        var status = SecItemUpdate(requeteGitHub as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = requeteGitHub
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        githubLookup = .found(value)
    }

    static func loadGitHubToken(allowInteraction: Bool = false) -> String? {
        verrou.lock()
        defer { verrou.unlock() }

        switch githubLookup {
        case .found(let value): return value
        case .unavailable where !allowInteraction: return nil
        default: break
        }

        var query = requeteGitHub
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        #if !os(macOS)
        if !allowInteraction {
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }
        #endif

        var result: CFTypeRef?
        let status = copyMatching(query as CFDictionary, result: &result, allowInteraction: allowInteraction)
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            githubLookup = .unavailable(status)
            return nil
        }
        githubLookup = .found(value)
        return value
    }

    static func deleteGitHubToken() {
        verrou.lock()
        defer { verrou.unlock() }
        let status = SecItemDelete(requeteGitHub as CFDictionary)
        githubLookup = .unavailable(status == errSecSuccess ? errSecItemNotFound : status)
    }
}
