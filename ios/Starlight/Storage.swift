import Foundation
import Security
#if os(macOS)
import LocalAuthentication
#endif

enum SecureStore {
    private static let service = "app.starlight.credentials"
    static func read<T: Decodable>(_ type: T.Type, account: String) throws -> T? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw StorageError.keychain(status) }
        return try JSONDecoder().decode(type, from: data)
    }
    static func write<T: Encodable>(_ value: T?, account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        guard let value else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw StorageError.keychain(status) }; return
        }
        let data = try JSONEncoder().encode(value)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw StorageError.keychain(status) }
        var insert = query; insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let result = SecItemAdd(insert as CFDictionary, nil)
        guard result == errSecSuccess else { throw StorageError.keychain(result) }
    }
    static func load() throws -> AppConfig? {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: "config", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        #if os(macOS)
        // Unsigned preview rebuilds can require a new macOS Keychain ACL consent.
        // Keep the window responsive and report the denial instead of blocking startup.
        let authentication = LAContext()
        authentication.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = authentication
        #endif
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw StorageError.keychain(status) }
        var config = try (item as? Data).map { try JSONDecoder().decode(AppConfig.self, from: $0) }
        #if os(iOS)
        // Earlier development builds provisioned search separately. Move it into
        // the same Keychain record as the other settings before removing the old item.
        if let legacy = try read(String.self, account: "volc-web-search") {
            if config?.searchAPIKey == nil && !legacy.isEmpty {
                var migrated = config ?? AppConfig()
                migrated.searchAPIKey = legacy
                try save(migrated)
                config = migrated
            }
            try write(nil as String?, account: "volc-web-search")
        }
        #endif
        return config
    }
    static func save(_ config: AppConfig) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "config"]
        let data = try JSONEncoder().encode(config)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw StorageError.keychain(update) }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(insert as CFDictionary, nil)
        guard status == errSecSuccess else { throw StorageError.keychain(status) }
    }
}
enum StorageError: LocalizedError {
    case keychain(OSStatus)
    var errorDescription: String? {
        switch self {
        case .keychain(let code): return "无法读写系统钥匙串（\(code)）：\(SecCopyErrorMessageString(code, nil) as String? ?? "请解锁设备后重试")"
        }
    }
}
enum ChatStorage {
    static var fixture:String?{
        #if DEBUG && targetEnvironment(simulator)
        let args=ProcessInfo.processInfo.arguments
        guard let i=args.firstIndex(of:"-thymeUI"), args.indices.contains(i+1),["chat","blank","garden","mature","desk","branch","markup"].contains(args[i+1]) else{return nil}
        return args[i+1]
        #else
        return nil
        #endif
    }
    static var directory: URL {
        if let fixture{return FileManager.default.temporaryDirectory.appendingPathComponent("ThymeUI-"+fixture.replacingOccurrences(of:"/",with:""))}
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Starlight", isDirectory: true)
    }
    static var file: URL { directory.appendingPathComponent("conversations.json") }
    static func load() throws -> [Conversation] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([Conversation].self, from: Data(contentsOf: file))
    }
    static func save(_ chats: [Conversation]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(chats).write(to: file, options: .atomic)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
        #endif
    }
}
