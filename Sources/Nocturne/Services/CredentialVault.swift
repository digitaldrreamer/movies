import Foundation
import Security
import CommonCrypto
import LocalAuthentication

enum VaultError: LocalizedError {
    case status(OSStatus), badPasscode, mismatch
    var errorDescription: String? {
        switch self {
        case .status: return "The macOS Keychain could not save this credential."
        case .badPasscode: return "Use exactly six digits for your profile passcode."
        case .mismatch: return "The passcodes do not match."
        }
    }
}

struct CredentialVault {
    private let service = "app.nocturne.local"
    func read(_ account: String) -> String? {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    func save(_ value: String, account: String) throws {
        let query = base(account)
        if value.isEmpty { SecItemDelete(query as CFDictionary); return }
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var create = query
            create[kSecValueData as String] = data
            create[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let result = SecItemAdd(create as CFDictionary, nil)
            guard result == errSecSuccess else { throw VaultError.status(result) }
        } else if status != errSecSuccess { throw VaultError.status(status) }
    }
    func hasPasscode(profileID: String) -> Bool { read("pin.\(profileID)") != nil }
    func setPasscode(_ passcode: String, confirmation: String, profileID: String) throws {
        guard passcode.count == 6, passcode.allSatisfy(\.isNumber), passcode.utf8.allSatisfy({ (48...57).contains($0) }) else { throw VaultError.badPasscode }
        guard passcode == confirmation else { throw VaultError.mismatch }
        var salt = Data(count: 16)
        let result = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard result == errSecSuccess else { throw VaultError.status(result) }
        let encoded = salt.base64EncodedString() + ":" + derive(passcode, salt: salt).base64EncodedString()
        try save(encoded, account: "pin.\(profileID)")
    }
    func verifyPasscode(_ value: String, profileID: String) -> Bool {
        guard retryDelay(profileID: profileID) <= 0 else { return false }
        guard let encoded = read("pin.\(profileID)") else { return true }
        let parts = encoded.split(separator: ":")
        guard parts.count == 2, let salt = Data(base64Encoded: String(parts[0])), let expected = Data(base64Encoded: String(parts[1])) else { return false }
        let result = derive(value, salt: salt)
        guard result.count == expected.count else { return false }
        let matches = zip(result, expected).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
        if matches { try? save("", account: "pinAttempts.\(profileID)") }
        else {
            let attempts = (read("pinAttempts.\(profileID)")?.split(separator: ":").first.flatMap { Int($0) } ?? 0) + 1
            let until = attempts >= 5 ? Date().addingTimeInterval(30).timeIntervalSince1970 : 0
            try? save("\(attempts):\(until)", account: "pinAttempts.\(profileID)")
        }
        return matches
    }
    func retryDelay(profileID: String) -> TimeInterval {
        guard let record = read("pinAttempts.\(profileID)")?.split(separator: ":"), record.count == 2,
              let until = Double(record[1]) else { return 0 }
        return max(0, until - Date().timeIntervalSince1970)
    }
    func removePasscode(profileID: String) throws { try save("", account: "pin.\(profileID)") }
    private func derive(_ value: String, salt: Data) -> Data {
        let bytes = Array(value.utf8)
        var output = Data(count: 32)
        output.withUnsafeMutableBytes { out in
            salt.withUnsafeBytes { saltBuffer in
                bytes.withUnsafeBytes { passwordBuffer in
                    _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBuffer.baseAddress!.assumingMemoryBound(to: Int8.self), bytes.count,
                        saltBuffer.baseAddress!.assumingMemoryBound(to: UInt8.self), salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 120_000,
                        out.baseAddress!.assumingMemoryBound(to: UInt8.self), 32)
                }
            }
        }
        return output
    }
    private func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    @MainActor
    static func authenticate(reason: String) async throws -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw error ?? NSError(domain: "Nocturne", code: 1, userInfo: [NSLocalizedDescriptionKey: "Device authentication is unavailable on this Mac."])
        }
        return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
    }
}
