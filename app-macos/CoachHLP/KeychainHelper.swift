import Foundation
import Security

enum KeychainHelper {
    private static let service = "ai.mistral.coach-hlp"
    private static let account = "mistralApiKey"

    /// Cache en mémoire de la clé lue : une seule requête SecItemCopyMatching par
    /// lancement de l'app. Auparavant, chaque appel (chat, voix, OCR, réglages…)
    /// relisait le trousseau, et chaque lecture pouvait redemander le mot de passe
    /// du Mac quand le trousseau était verrouillé.
    private static var cache: String?
    private static let verrou = NSLock()

    private static var requeteBase: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    static func save(_ value: String) throws {
        let data = Data(value.utf8)
        SecItemDelete(requeteBase as CFDictionary)
        var add = requeteBase
        add[kSecValueData as String] = data
        // « AfterFirstUnlock » : lisible dès le premier déverrouillage de la session,
        // sans redemander le mot de passe au réveil si le trousseau se reverrouille.
        // Non synchronisé iCloud : la clé reste uniquement sur ce Mac.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecAttrSynchronizable as String] = false
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Keychain: erreur \(status)"])
        }
        verrou.lock()
        cache = value
        verrou.unlock()
    }

    static func load() -> String? {
        verrou.lock()
        let enCache = cache
        verrou.unlock()
        if let enCache { return enCache }
        // Première lecture du lancement : données + attributs en une seule requête.
        let query: [String: Any] = requeteBase + [
            kSecReturnData as String: true,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let dict = result as? [String: Any],
              let data = dict[kSecValueData as String] as? Data,
              let value = String(data: data, encoding: .utf8) else { return nil }
        verrou.lock()
        cache = value
        verrou.unlock()
        // Migration : un ancien item en « WhenUnlocked » est réenregistré en
        // « AfterFirstUnlock » pour ne plus provoquer de demande au réveil.
        let accessible = dict[kSecAttrAccessible as String] as? String
        if accessible != kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly {
            var add = requeteBase
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecAttrSynchronizable as String] = false
            SecItemDelete(requeteBase as CFDictionary)
            SecItemAdd(add as CFDictionary, nil)
        }
        return value
    }

    static func delete() {
        SecItemDelete(requeteBase as CFDictionary)
        verrou.lock()
        cache = nil
        verrou.unlock()
    }
}
