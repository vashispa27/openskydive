import Foundation
import Security

struct ModelSettings {
    static let defaultEndpoint = "http://localhost:11434/v1"
    static let defaultModel = "qwen3-vl:4b"
    private static let service = "com.vashispa27.openskydive.model-key"
    let endpoint: String
    let model: String

    static func load(defaults: UserDefaults = .standard) -> ModelSettings {
        ModelSettings(endpoint: defaults.string(forKey: "model.endpoint") ?? defaultEndpoint,
                      model: defaults.string(forKey: "model.name") ?? defaultModel)
    }

    func save(defaults: UserDefaults = .standard) throws {
        _ = try VisionModelConfiguration(baseURL: endpoint, model: model)
        defaults.set(endpoint, forKey: "model.endpoint")
        defaults.set(model, forKey: "model.name")
    }

    private func keyQuery() throws -> [String: Any] {
        let configuration = try VisionModelConfiguration(baseURL: endpoint, model: model)
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.service,
                kSecAttrAccount as String: configuration.endpoint.absoluteString]
    }

    func readKey() throws -> String {
        var query = try keyQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { throw CredentialError(status: status) }
        return key
    }

    func saveKey(_ key: String) throws {
        let query = try keyQuery()
        if key.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialError(status: status) }
            return
        }
        let attributes = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let added = SecItemAdd(query.merging(attributes) { _, value in value } as CFDictionary, nil)
            guard added == errSecSuccess else { throw CredentialError(status: added) }
        } else if status != errSecSuccess {
            throw CredentialError(status: status)
        }
    }
}

private struct CredentialError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { "Keychain operation failed (\(status))." }
}
