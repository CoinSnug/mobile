import Foundation
import LocalAuthentication
import Security

/// Keychain holds two independent random keys for a single installation.
/// Only the user-presence item can open the wallet secret. The other key
/// allows a pending-payment presence check on the lock screen.
struct DeviceKeys: WalletKeys {
    let context: LAContext?

    private func query(_ id: UUID, _ purpose: Purpose) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.coinsnug.wallet.bitcoin.v1." + purpose.rawValue,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: false
        ]
    }

    func add(_ id: UUID, _ purpose: Purpose, _ data: Data) throws {
        var item = query(id, purpose)
        guard data.count == 32 else { throw VaultFailure.invalid }
        if purpose == .approval {
            guard let context = context,
                  let acl = SecAccessControlCreateWithFlags(nil,
                    kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil)
            else { throw VaultFailure.unavailable }
            item[kSecAttrAccessControl as String] = acl
            item[kSecUseAuthenticationContext as String] = context
        } else {
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        }
        item[kSecValueData as String] = data
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw VaultFailure.unavailable }
    }

    func read(_ id: UUID, _ purpose: Purpose) throws -> Data {
        var item = query(id, purpose)
        if purpose == .approval {
            guard let context = context else { throw VaultFailure.cancelled }
            item[kSecUseAuthenticationContext as String] = context
        }
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &value)
        guard status == errSecSuccess, let data = value as? Data, data.count == 32
        else { throw VaultFailure.unavailable }
        return data
    }

    func remove(_ id: UUID, _ purpose: Purpose) throws {
        let status = SecItemDelete(query(id, purpose) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultFailure.unavailable }
    }
}
