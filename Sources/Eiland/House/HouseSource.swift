import EilandCore
import Foundation

/// How it stands with the house.
enum HouseState: Equatable {
    case connecting, ready
    case problem(Problem)

    enum Problem: Equatable {
        /// Home Assistant no longer takes the key.
        case signedOut
        case unreachable(String)
        /// Shortcuts has no folder for Eiland, or there is nothing in it.
        case noFolder, emptyFolder
    }
}

struct HouseError: Error, Equatable { var text: String }

/// Where a house comes from: Home Assistant, the shortcuts of the user, or the demo.
@MainActor
protocol HouseSource: AnyObject {
    var onHouse: (House) -> Void { get set }
    var onState: (HouseState) -> Void { get set }

    /// Someone looks at the house. Again when it was already there, to see whether anything is new.
    func start()
    /// Nobody has looked at it for a while.
    func stop()
    func send(_ order: HouseOrder, to device: String) async throws
    /// A scene, or a shortcut.
    func run(_ id: String) async throws
}

/// Where the key of the house is kept.
struct KeyStore: Sendable {
    var load: @Sendable () -> Data?
    var save: @Sendable (Data) -> Bool
    var remove: @Sendable () -> Void

    /// The keychain of the user, where macOS lets only this app at it.
    static func keychain(_ account: String) -> KeyStore {
        @Sendable func item() -> [String: Any] {
            [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.eiland", kSecAttrAccount as String: account]
        }
        return KeyStore {
            var question = item(), answer: CFTypeRef?
            question[kSecReturnData as String] = true
            return SecItemCopyMatching(question as CFDictionary, &answer) == errSecSuccess ? answer as? Data : nil
        } save: { data in
            let new = [kSecValueData as String: data]
            let status = SecItemUpdate(item() as CFDictionary, new as CFDictionary)
            guard status == errSecItemNotFound else { return status == errSecSuccess }
            var question = item()
            question[kSecAttrLabel as String] = "Eiland (Home Assistant)"
            question[kSecValueData as String] = data
            return SecItemAdd(question as CFDictionary, nil) == errSecSuccess
        } remove: {
            SecItemDelete(item() as CFDictionary)
        }
    }

    /// Gone with the app. For tests, which must never come near the keychain.
    static func memory() -> KeyStore {
        final class Box: @unchecked Sendable {
            private let lock = NSLock()
            private var data: Data?
            func get() -> Data? { lock.withLock { data } }
            func set(_ new: Data?) { lock.withLock { data = new } }
        }
        let box = Box()
        return KeyStore { box.get() } save: { box.set($0); return true } remove: { box.set(nil) }
    }
}
