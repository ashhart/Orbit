import Foundation
import Security

// Only display records and the optional read-only collector configuration use this group.
enum StatusStorage {
    enum Slot: String {
        case directory, collector, feed
        #if DEBUG
        case testDirectory
        #endif
    }
    enum Failure: LocalizedError {
        case keychain
        var errorDescription: String? { "Unlock this device to update Orbit’s status widgets." }
    }

    private static func query(_ slot: Slot) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "OrbitStatusGroup") as? String,
              group.hasSuffix("app.orbit.macremote.status"), !group.contains("$") else { throw Failure.keychain }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.orbit.monitor.v1",
                kSecAttrAccessGroup as String: group, kSecAttrAccount as String: slot.rawValue]
    }

    static func load<T: Decodable>(_ slot: Slot, as: T.Type) -> T? {
        guard var q = try? query(slot) else { return nil }
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? PropertyListDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, to slot: Slot) throws {
        let q = try query(slot)
        let attributes = [kSecValueData as String: try PropertyListEncoder().encode(value),
                          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String:Any]
        var status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(q.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.keychain }
    }

    static func remove(_ slot: Slot) throws {
        let status = SecItemDelete(try query(slot) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
    }
}
