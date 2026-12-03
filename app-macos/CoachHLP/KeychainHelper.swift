import Foundation
import Security
import CryptoKit
#if os(macOS)
import IOKit
#else
import LocalAuthentication
#endif

/// Stockage persistant et chiffré de la clé API Mistral et du jeton GitHub (issue #58).
///
/// Pourquoi un coffre chiffré local (`AES-256-GCM`, permissions `0600`) en complément du Trousseau macOS :
/// - Sur macOS, le Trousseau historique attache une ACL binaire qui peut renvoyer `errSecInteractionNotAllowed`
///   (-25308) après une mise à jour Sparkle ou un changement de signature, faisant « disparaître » la clé.
/// - Le coffre local chiffre les secrets en AES-256-GCM avec une clé dérivée de l'identifiant matériel du Mac
///   (`IOPlatformUUID`) via `HKDF<SHA256>` : zéro texte en clair sur disque, zéro dialogue système, et
///   persistance garantie à travers toutes les mises à jour Sparkle.
/// - Tout secret déjà présent dans le Trousseau est automatiquement migré vers le coffre chiffré dès la
///   première lecture ; `delete()` efface les deux emplacements.
enum KeychainHelper {
    private static let service = "ai.mistral.coach-hlp"
    private static let account = "mistralApiKey"
    private static let githubAccount = "githubFeedbackToken"

    private enum Lookup {
        case notRead, found(String), unavailable(OSStatus)
    }

    private static var lookup = Lookup.notRead
    private static var githubLookup = Lookup.notRead
    private static let verrou = NSLock()

    private static var requeteBase: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static var requeteGitHub: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: githubAccount
        ]
    }

    // MARK: - Clé API Mistral

    static func save(_ value: String) throws {
        verrou.lock()
        defer { verrou.unlock() }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        #if os(macOS)
        var vaultError: Error?
        do {
            try LocalSecretVault.shared.set(trimmed, forKey: account)
        } catch {
            vaultError = error
        }
        // Purge puis ré-ajoute dans le Trousseau pour remplacer toute ancienne ACL cassée.
        let kcStatus = replaceKeychainItem(baseQuery: requeteBase, value: trimmed)
        if vaultError != nil && kcStatus != errSecSuccess {
            throw vaultError ?? NSError(domain: NSOSStatusErrorDomain, code: Int(kcStatus))
        }
        #else
        let kcStatus = replaceKeychainItem(baseQuery: requeteBase, value: trimmed)
        guard kcStatus == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kcStatus))
        }
        #endif
        lookup = .found(trimmed)
    }

    static func load(allowInteraction: Bool = false) -> String? {
        verrou.lock()
        defer { verrou.unlock() }

        switch lookup {
        case .found(let value): return value
        case .unavailable where !allowInteraction: return nil
        default: break
        }

        #if os(macOS)
        if let fromVault = LocalSecretVault.shared.get(forKey: account), !fromVault.isEmpty {
            lookup = .found(fromVault)
            return fromVault
        }
        #endif

        let (value, status) = readKeychainItem(baseQuery: requeteBase, allowInteraction: allowInteraction)
        guard let value, !value.isEmpty else {
            lookup = .unavailable(status)
            return nil
        }

        #if os(macOS)
        // Migration transparente vers le coffre chiffré pour survivre à toutes les mises à jour futures.
        try? LocalSecretVault.shared.set(value, forKey: account)
        #endif
        lookup = .found(value)
        return value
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
        #if os(macOS)
        try? LocalSecretVault.shared.remove(forKey: account)
        #endif
        let status = SecItemDelete(requeteBase as CFDictionary)
        lookup = .unavailable(status == errSecSuccess ? errSecItemNotFound : status)
    }

    // MARK: - Jeton GitHub optionnel (pour envoyer les retours de Claudia dans FEEDBACK_CLAUDIA.md)

    static func saveGitHubToken(_ value: String) throws {
        verrou.lock()
        defer { verrou.unlock() }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        #if os(macOS)
        var vaultError: Error?
        do {
            try LocalSecretVault.shared.set(trimmed, forKey: githubAccount)
        } catch {
            vaultError = error
        }
        let kcStatus = replaceKeychainItem(baseQuery: requeteGitHub, value: trimmed)
        if vaultError != nil && kcStatus != errSecSuccess {
            throw vaultError ?? NSError(domain: NSOSStatusErrorDomain, code: Int(kcStatus))
        }
        #else
        let kcStatus = replaceKeychainItem(baseQuery: requeteGitHub, value: trimmed)
        guard kcStatus == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kcStatus))
        }
        #endif
        githubLookup = .found(trimmed)
    }

    static func loadGitHubToken(allowInteraction: Bool = false) -> String? {
        verrou.lock()
        defer { verrou.unlock() }

        switch githubLookup {
        case .found(let value): return value
        case .unavailable where !allowInteraction: return nil
        default: break
        }

        #if os(macOS)
        if let fromVault = LocalSecretVault.shared.get(forKey: githubAccount), !fromVault.isEmpty {
            githubLookup = .found(fromVault)
            return fromVault
        }
        #endif

        let (value, status) = readKeychainItem(baseQuery: requeteGitHub, allowInteraction: allowInteraction)
        guard let value, !value.isEmpty else {
            githubLookup = .unavailable(status)
            return nil
        }

        #if os(macOS)
        try? LocalSecretVault.shared.set(value, forKey: githubAccount)
        #endif
        githubLookup = .found(value)
        return value
    }

    static func deleteGitHubToken() {
        verrou.lock()
        defer { verrou.unlock() }
        #if os(macOS)
        try? LocalSecretVault.shared.remove(forKey: githubAccount)
        #endif
        let status = SecItemDelete(requeteGitHub as CFDictionary)
        githubLookup = .unavailable(status == errSecSuccess ? errSecItemNotFound : status)
    }

    // MARK: - Helpers Trousseau

    /// Remplace proprement l'entrée Trousseau (delete + add) afin de purger toute ACL héritée
    /// d'une ancienne build non signée / signée différemment.
    private static func replaceKeychainItem(baseQuery: [String: Any], value: String) -> OSStatus {
        let data = Data(value.utf8)
        SecItemDelete(baseQuery as CFDictionary)
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            return SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        }
        return status
    }

    private static func readKeychainItem(
        baseQuery: [String: Any],
        allowInteraction: Bool
    ) -> (String?, OSStatus) {
        var query = baseQuery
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
            return (nil, status)
        }
        return (value, status)
    }

    private static func copyMatching(
        _ query: CFDictionary,
        result: inout CFTypeRef?,
        allowInteraction: Bool
    ) -> OSStatus {
        #if os(macOS)
        if !allowInteraction {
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
}

#if os(macOS)
/// Coffre chiffré local (`AES-256-GCM`, fichier `0600` dans `~/Library/Application Support/CoachHLP/`),
/// lié au matériel de ce Mac via `IOPlatformUUID` + `HKDF<SHA256>`.
/// Survit à toutes les mises à jour Sparkle sans jamais demander de mot de passe Trousseau.
final class LocalSecretVault {
    static let shared = LocalSecretVault(fileURL: LocalSecretVault.defaultFileURL())

    private let fileURL: URL
    private let keyMaterial: String

    init(fileURL: URL, keyMaterial: String? = nil) {
        self.fileURL = fileURL
        self.keyMaterial = keyMaterial ?? Self.hardwarePlatformUUID()
    }

    static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("CoachHLP", isDirectory: true)
            .appendingPathComponent(".secrets.enc")
    }

    private var symmetricKey: SymmetricKey {
        let ikm = SymmetricKey(data: Data(keyMaterial.utf8))
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikm,
            salt: Data("ai.mistral.coach-hlp.vault.v1".utf8),
            info: Data("com.alexisarmstrong.coachhlp".utf8),
            outputByteCount: 32
        )
    }

    func get(forKey key: String) -> String? {
        loadAll()[key]
    }

    func set(_ value: String, forKey key: String) throws {
        var dict = loadAll()
        dict[key] = value
        try saveAll(dict)
    }

    func remove(forKey key: String) throws {
        var dict = loadAll()
        dict.removeValue(forKey: key)
        if dict.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
        } else {
            try saveAll(dict)
        }
    }

    private func loadAll() -> [String: String] {
        guard let combined = try? Data(contentsOf: fileURL), !combined.isEmpty else {
            return [:]
        }
        guard let box = try? AES.GCM.SealedBox(combined: combined),
              let plaintext = try? AES.GCM.open(box, using: symmetricKey),
              let dict = try? JSONDecoder().decode([String: String].self, from: plaintext) else {
            return [:]
        }
        return dict
    }

    private func saveAll(_ dict: [String: String]) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let plaintext = try JSONEncoder().encode(dict)
        let sealed = try AES.GCM.seal(plaintext, using: symmetricKey)
        guard let combined = sealed.combined else {
            throw NSError(domain: "LocalSecretVault", code: -1)
        }
        try combined.write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    /// Lit l'UUID matériel stable du Mac (`IOPlatformUUID`) ; ne change jamais lors d'une mise à jour d'app.
    private static func hardwarePlatformUUID() -> String {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            if let uuid = IORegistryEntryCreateCFProperty(
                service,
                "IOPlatformUUID" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? String, !uuid.isEmpty {
                return uuid
            }
        }
        return "mac-fallback-\(NSUserName())"
    }
}
#endif
