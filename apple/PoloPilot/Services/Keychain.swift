import Foundation
import Security

/// Geheimen, alleen op deze iPhone. Ze gaan niet mee in een back-up naar een ander toestel.
enum Keychain {
    enum Item: String { case tankerkoenig, volkswagen, volkswagenLogin }

    private static func query(_ item: Item) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "nl.polopilot.app",
         kSecAttrAccount as String: item.rawValue]
    }

    static func save(_ data: Data?, as item: Item) {
        guard let data, !data.isEmpty else {
            SecItemDelete(query(item) as CFDictionary)
            return
        }
        // Ook leesbaar met een vergrendelde iPhone, voor het ophalen tijdens en na een rit.
        let values: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        // Eerst bijwerken. Na wissen zou mislukt toevoegen het bewaarde kwijtraken.
        guard SecItemUpdate(query(item) as CFDictionary, values as CFDictionary) == errSecItemNotFound else { return }
        SecItemAdd(query(item).merging(values) { $1 } as CFDictionary, nil)
    }

    /// Of het er is, zonder het te lezen.
    static func exists(_ item: Item) -> Bool { SecItemCopyMatching(query(item) as CFDictionary, nil) == errSecSuccess }

    static func load(_ item: Item) -> Data? {
        var search = query(item)
        search[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
