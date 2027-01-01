import Foundation

enum DiskCacheCleaner {
    static let maxBytes: Int64 = 150 * 1024 * 1024
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    static func clean(now: Date = Date()) {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let directory = caches.appendingPathComponent("covers-v1", isDirectory: true)
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .contentModificationDateKey, .contentAccessDateKey,
            .totalFileAllocatedSizeKey, .fileSizeKey,
        ]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsSubdirectoryDescendants]
        ) else { return }

        var entries: [(url: URL, size: Int64, lastUsed: Date)] = []
        var totalBytes: Int64 = 0
        for url in files {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true
            else { continue }
            let lastUsed = max(values.contentAccessDate ?? .distantPast, values.contentModificationDate ?? .distantPast)
            let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            if now.timeIntervalSince(lastUsed) > maxAge {
                try? FileManager.default.removeItem(at: url)
            } else {
                entries.append((url, size, lastUsed))
                totalBytes += size
            }
        }
        guard totalBytes > maxBytes else { return }
        entries.sort { $0.lastUsed < $1.lastUsed }
        for entry in entries where totalBytes > maxBytes {
            try? FileManager.default.removeItem(at: entry.url)
            totalBytes -= entry.size
        }
    }
}
