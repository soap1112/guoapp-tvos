import Foundation
import Security

/// 官方红果账号会话的 Keychain 镜像保护。
/// tvOS 沙盒下 Go 核心的 dataDir 位于 Caches，系统在存储紧张时可能清空 Caches。
/// 本模块只托管 Go 落盘的 `hongguo-account-session.json` 原始字节，不解析也不暴露 Cookie，
/// 在核心启动读取前按需恢复、在登录/刷新/同步后镜像备份、在退出或失效时同步清除。
enum AccountKeychain {
    private static let service = "com.duanju.guoapp.tv.hongguo"
    private static let accountKey = "hongguo_official_session_v1"
    private static let sessionFileName = "hongguo-account-session.json"

    private static var sessionFileURL: URL {
        let directory = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return directory.appendingPathComponent(sessionFileName)
    }

    static func loadSessionData() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, !data.isEmpty else {
            return nil
        }
        return data
    }

    @discardableResult
    static func saveSessionData(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        var addQuery = query
        for (key, value) in attributes {
            addQuery[key] = value
        }
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    static func clearSessionData() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// 启动初始化后、首次查询红果登录态前调用：若 Caches 中的官方会话文件被系统回收，
    /// 则从 Keychain 镜像恢复到 Go 核心约定的路径。
    static func restoreSessionFileIfMissing() {
        let target = sessionFileURL
        guard !FileManager.default.fileExists(atPath: target.path),
              let data = loadSessionData()
        else { return }
        do {
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: target, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        } catch {
            DiagnosticLog.record("keychain restore hongguo session failed: \(error.localizedDescription)")
        }
    }

    /// 登录成功、状态刷新或同步后调用：把 Go 最新落盘的会话文件镜像保存到 Keychain。
    static func backupSessionFile() {
        let target = sessionFileURL
        guard let data = try? Data(contentsOf: target), !data.isEmpty else { return }
        _ = saveSessionData(data)
    }
}
