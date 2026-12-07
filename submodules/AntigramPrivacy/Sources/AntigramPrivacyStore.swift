import Foundation
import Security
import CommonCrypto
import PasscodeCore
import BuildConfig

public struct AntigramPrivacyState: Equatable {
    public var fakeNoAccountEnabled: Bool
    public var hasDuressPin: Bool
    public var hasUnlockCode: Bool
    public var usesAppPasscode: Bool
    public var decoyAccountNames: [String]

    public var isEnabled: Bool {
        return self.fakeNoAccountEnabled || self.hasDuressPin || self.hasUnlockCode || self.usesAppPasscode
    }

    public init(fakeNoAccountEnabled: Bool = false, hasDuressPin: Bool = false, hasUnlockCode: Bool = false, usesAppPasscode: Bool = false, decoyAccountNames: [String] = []) {
        self.fakeNoAccountEnabled = fakeNoAccountEnabled
        self.hasDuressPin = hasDuressPin
        self.hasUnlockCode = hasUnlockCode
        self.usesAppPasscode = usesAppPasscode
        self.decoyAccountNames = decoyAccountNames
    }
}

public enum AntigramPrivacyUnlockResult: Equatable {
    case real
    case decoy
    case rejected
}

public enum AntigramPrivacyCodePolicy {
    public static func isValid(_ code: String) -> Bool {
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.count >= 4 && value.count <= 128
    }

    public static func areDistinct(_ first: String, _ second: String) -> Bool {
        return first != second
    }
}

public final class AntigramPrivacyStore {
    public static let shared = AntigramPrivacyStore()

    private struct StoredValue: Codable {
        var salt: Data
        var digest: Data
        var iterations: UInt32
    }

    private struct StoredState: Codable {
        var fakeNoAccountEnabled = false
        var duressPin: StoredValue?
        var unlockCode: StoredValue?
        var usesAppPasscode = false
        var decoyAccountNames: [String] = []

        enum CodingKeys: String, CodingKey {
            case fakeNoAccountEnabled, duressPin, unlockCode, usesAppPasscode, decoyAccountNames
        }

        init() {
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.fakeNoAccountEnabled = try container.decodeIfPresent(Bool.self, forKey: .fakeNoAccountEnabled) ?? false
            self.duressPin = try container.decodeIfPresent(StoredValue.self, forKey: .duressPin)
            self.unlockCode = try container.decodeIfPresent(StoredValue.self, forKey: .unlockCode)
            self.usesAppPasscode = try container.decodeIfPresent(Bool.self, forKey: .usesAppPasscode) ?? false
            self.decoyAccountNames = try container.decodeIfPresent([String].self, forKey: .decoyAccountNames) ?? []
        }
    }

    private let service = "org.antigram.privacy.v1"
    private let account = "configuration"
    private let lock = NSLock()
    private let iterations: UInt32 = 150_000

    private init() {
    }

    public func state() -> AntigramPrivacyState {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let value = try? self.load() else {
            return AntigramPrivacyState(fakeNoAccountEnabled: true)
        }
        return AntigramPrivacyState(
            fakeNoAccountEnabled: value.fakeNoAccountEnabled,
            hasDuressPin: value.duressPin != nil,
            hasUnlockCode: value.unlockCode != nil,
            usesAppPasscode: value.usesAppPasscode,
            decoyAccountNames: value.decoyAccountNames
        )
    }

    public func update(fakeNoAccountEnabled: Bool, duressPin: String?, unlockCode: String?, usesAppPasscode: Bool = false, decoyAccountNames: [String]) throws {
        try self.updateSettings(fakeNoAccountEnabled: fakeNoAccountEnabled, duressPin: duressPin, unlockCode: unlockCode, usesAppPasscode: usesAppPasscode, decoyAccountNames: decoyAccountNames, replaceDuressPin: true, replaceUnlockCode: true)
    }

    public func updateSettings(fakeNoAccountEnabled: Bool, duressPin: String?, unlockCode: String?, usesAppPasscode: Bool, decoyAccountNames: [String], replaceDuressPin: Bool, replaceUnlockCode: Bool) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        var value = try self.load()
        value.fakeNoAccountEnabled = fakeNoAccountEnabled
        if replaceDuressPin {
            value.duressPin = try self.storedValue(for: duressPin)
        }
        if replaceUnlockCode {
            value.unlockCode = try self.storedValue(for: unlockCode)
        }
        value.usesAppPasscode = usesAppPasscode
        if usesAppPasscode {
            guard try PasscodeCredentialStore.shared.protectionSettings().enabled else {
                throw NSError(domain: "AntigramPrivacy", code: 5)
            }
        }
        if let duressPin, replaceDuressPin, let unlock = value.unlockCode, self.matches(duressPin.trimmingCharacters(in: .whitespacesAndNewlines), value: unlock) {
            throw NSError(domain: "AntigramPrivacy", code: 3)
        }
        if let unlockCode, replaceUnlockCode, let duress = value.duressPin, self.matches(unlockCode.trimmingCharacters(in: .whitespacesAndNewlines), value: duress) {
            throw NSError(domain: "AntigramPrivacy", code: 3)
        }
        value.decoyAccountNames = decoyAccountNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(8)
            .map { String($0.prefix(64)) }
        guard !value.fakeNoAccountEnabled || value.unlockCode != nil || value.usesAppPasscode else {
            throw NSError(domain: "AntigramPrivacy", code: 2)
        }
        guard value.duressPin == nil || value.unlockCode != nil || value.usesAppPasscode else {
            throw NSError(domain: "AntigramPrivacy", code: 4)
        }
        try self.save(value)
    }

    public func verify(_ code: String) -> AntigramPrivacyUnlockResult {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard !code.isEmpty, let value = try? self.load() else {
            return .rejected
        }
        if let duressPin = value.duressPin, self.matches(code, value: duressPin) {
            return .decoy
        }
        if let unlockCode = value.unlockCode, self.matches(code, value: unlockCode) {
            return .real
        }
        if value.usesAppPasscode,
           let protectionSettings = try? PasscodeCredentialStore.shared.protectionSettings(),
           protectionSettings.enabled,
           let session = try? PasscodeCredentialStore.shared.verify(code, reference: protectionSettings.passcode, scope: .appUnlock) {
            session.invalidate()
            return .real
        }
        return .rejected
    }

    private func load() throws -> StoredState {
        guard let data = try self.readKeychain() else {
            return StoredState()
        }
        return try JSONDecoder().decode(StoredState.self, from: data)
    }

    private func save(_ value: StoredState) throws {
        try self.writeKeychain(JSONEncoder().encode(value))
    }

    private func storedValue(for code: String?) throws -> StoredValue? {
        guard let code else { return nil }
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        guard AntigramPrivacyCodePolicy.isValid(normalized) else {
            throw NSError(domain: "AntigramPrivacy", code: 1)
        }
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { bytes in
            SecRandomCopyBytes(kSecRandomDefault, bytes.count, bytes.baseAddress!)
        }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return StoredValue(salt: salt, digest: self.derive(normalized, salt: salt, iterations: self.iterations), iterations: self.iterations)
    }

    private func matches(_ code: String, value: StoredValue) -> Bool {
        guard !code.isEmpty, value.salt.count == 16, value.digest.count == 32, (1 ... 3_000_000).contains(value.iterations) else {
            return false
        }
        let digest = self.derive(code, salt: value.salt, iterations: value.iterations)
        guard digest.count == value.digest.count else { return false }
        var result: UInt8 = 0
        for index in 0 ..< digest.count {
            result |= digest[index] ^ value.digest[index]
        }
        return result == 0
    }

    private func derive(_ code: String, salt: Data, iterations: UInt32) -> Data {
        var result = Data(count: 32)
        let password = Array(code.utf8)
        let resultCount = result.count
        _ = password.withUnsafeBufferPointer { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                result.withUnsafeMutableBytes { resultBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        UnsafeRawPointer(passwordBytes.baseAddress!).assumingMemoryBound(to: Int8.self),
                        passwordBytes.count,
                        saltBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        resultBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        resultCount
                    )
                }
            }
        }
        return result
    }

    private func query() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: self.account,
            kSecAttrSynchronizable as String: false
        ]
        query[kSecAttrAccessGroup as String] = BuildConfig.keychainAccessGroup(baseAppBundleId: "com.antigram.ios")
        return query
    }

    private func readKeychain() throws -> Data? {
        var query = self.query()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return result as? Data
    }

    private func writeKeychain(_ data: Data) throws {
        var query = self.query()
        let updateStatus = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(updateStatus)) }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
