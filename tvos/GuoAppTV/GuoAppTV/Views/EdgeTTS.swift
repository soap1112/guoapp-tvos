import CryptoKit
import Foundation

actor EdgeTTS {
    static let shared = EdgeTTS()
    private static let clientParts = ["6A5AA1D4EAFF4E9F", "B37E23D68491D6F4"]
    private static var clientKey: String { clientParts.joined() }
    private static let maxCacheBytes = 10 * 1024 * 1024
    private static let cacheQueue = DispatchQueue(label: "guoapp.title-tts.disk", qos: .utility)
    private static let maxCacheFiles = 300
    private static let cacheDir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TitleTTS", isDirectory: true)
    }()

    func synthesize(text: String, code: String) async -> Data? {
        guard !Task.isCancelled else { return nil }
        let voice = Self.voiceName(for: code)
        let cacheName = Self.cacheName(text: text, voice: voice)
        if let cached = await Self.readCache(named: cacheName) { return cached }
        guard !Task.isCancelled,
              let audio = try? await Self.fetchFromEdge(text: text, voice: voice),
              !Task.isCancelled, !audio.isEmpty else { return nil }
        Self.cacheQueue.async {
            Self.writeCache(audio, to: Self.cacheDir.appendingPathComponent(cacheName))
        }
        return audio
    }

    private static func readCache(named name: String) async -> Data? {
        await withCheckedContinuation { continuation in
            cacheQueue.async {
                let url = cacheDir.appendingPathComponent(name)
                guard let data = try? Data(contentsOf: url), !data.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                continuation.resume(returning: data)
            }
        }
    }

    private static func writeCache(_ audio: Data, to url: URL) {
        do {
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            try audio.write(to: url, options: .atomic)
            pruneCacheIfNeeded()
        } catch {
            // 磁盘缓存失败不影响当前朗读。
        }
    }

    private static func pruneCacheIfNeeded() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: keys) else { return }
        var entries: [(url: URL, date: Date, size: Int)] = files.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }
        var totalBytes = entries.reduce(0) { $0 + $1.size }
        var count = entries.count
        guard count > Self.maxCacheFiles || totalBytes > Self.maxCacheBytes else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries {
            guard count > Self.maxCacheFiles * 4 / 5 || totalBytes > Self.maxCacheBytes * 4 / 5 else { break }
            guard (try? fm.removeItem(at: entry.url)) != nil else { continue }
            totalBytes -= entry.size
            count -= 1
        }
    }

    private static func voiceName(for code: String) -> String {
        switch code {
        case "zh-CN-male": return "zh-CN-YunxiNeural"
        case "zh-HK": return "zh-HK-HiuMaanNeural"
        case "zh-TW": return "zh-TW-HsiaoChenNeural"
        case "en-US": return "en-US-JennyNeural"
        default: return "zh-CN-XiaoxiaoNeural"
        }
    }

    private static func cacheName(text: String, voice: String) -> String {
        let digest = SHA256.hash(data: Data("v2|\(voice)|\(text)".utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hex).mp3"
    }

    private static func makeGEC() -> String {
        let unix = Int64(Date().timeIntervalSince1970)
        var ticks = unix + 11_644_473_600
        ticks -= ticks % 300
        ticks *= 10_000_000
        let digest = SHA256.hash(data: Data("\(ticks)\(clientKey)".utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    private static func fetchFromEdge(text: String, voice: String) async throws -> Data {
        let connID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let gec = makeGEC()
        let urlString = "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1"
            + "?TrustedClientToken=\(clientKey)&Sec-MS-GEC=\(gec)"
            + "&Sec-MS-GEC-Version=1-130.0.2849.68&ConnectionId=\(connID)"
        var request = URLRequest(url: URL(string: urlString)!)
        request.setValue("chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold", forHTTPHeaderField: "Origin")
        request.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0.0.0 Edg/130.0.0.0", forHTTPHeaderField: "User-Agent")

        let ws = URLSession.shared.webSocketTask(with: request)
        let timeout = Task {
            try await Task.sleep(for: .seconds(10))
            ws.cancel(with: .goingAway, reason: nil)
        }
        defer {
            timeout.cancel()
            ws.cancel(with: .normalClosure, reason: nil)
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            ws.resume()
            return try await receiveAudio(ws, text: text, voice: voice)
        } onCancel: {
            ws.cancel(with: .goingAway, reason: nil)
        }
    }

    private static func receiveAudio(_ ws: URLSessionWebSocketTask, text: String, voice: String) async throws -> Data {
        let config = "Content-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n"
            + "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},"
            + "\"outputFormat\":\"audio-24khz-96kbitrate-mono-mp3\"}}}}"
        try await ws.send(.string(config))

        let escaped = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let reqID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let ssml = "X-RequestId:\(reqID)\r\nContent-Type:application/ssml+xml\r\nPath:ssml\r\n\r\n"
            + "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='zh-CN'>"
            + "<voice name='\(voice)'><prosody pitch='+0Hz' rate='+0%' volume='+0%'>\(escaped)</prosody></voice></speak>"
        try await ws.send(.string(ssml))

        var audio = Data()
        while true {
            try Task.checkCancellation()
            let message = try await ws.receive()
            switch message {
            case .data(let frame):
                guard frame.count > 2 else { continue }
                let headerLen = Int(frame[0]) << 8 | Int(frame[1])
                let offset = 2 + headerLen
                guard offset < frame.count,
                      let header = String(data: frame[2..<offset], encoding: .utf8),
                      header.contains("Path:audio")
                else { continue }
                guard frame.count - offset <= maxCacheBytes - audio.count else { throw URLError(.dataLengthExceedsMaximum) }
                audio.append(frame[offset...])
            case .string(let payload):
                if payload.contains("Path:turn.end") { return audio }
            @unknown default:
                break
            }
        }
    }
}
