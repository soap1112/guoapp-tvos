import AVFoundation
import CryptoKit
import SwiftUI

/// 推荐页（YouTube 风格海报墙）：整屏展示推荐短剧网格，零自动预览，
/// 选中任意一部直接全屏播放（按观看记录续播），长按可查看详情或追剧；
/// 顶部提供「换一批」，往下滚动自动多池无限续载。
struct FeedHeroView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @StateObject private var feed = FeedModel()
    @StateObject private var launcher = PlaybackLauncher()

    @State private var path = NavigationPath()
    @State private var speechOwner = UUID()
    @State private var loadedSource: String?
    @FocusState private var focusedID: String?
    @FocusState private var refreshFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 44), count: 5)

    var body: some View {
        NavigationStack(path: $path) {
            screen
                .navigationDestination(for: Drama.self) { drama in
                    DetailView(drama: drama)
                }
                .navigationDestination(for: ProducerRoute.self) { route in
                    ProducerView(drama: route.drama)
                }
        }
        .playbackLauncher(launcher)
    }

    private var screen: some View {
        ZStack {
            TVTheme.background.ignoresSafeArea()
            switch feed.state {
            case .loading:
                loadingView
            case .empty:
                VStack(spacing: 28) {
                    TVStatusView(icon: "sparkles", title: "暂时没有可播放的短剧", message: "稍后再来看看吧", expands: false)
                    TVPrimaryButton(title: "重试", icon: "arrow.clockwise") {
                        Task { await loadFeed(force: true) }
                    }
                }
            case .failed(let message):
                TVFailureView(message: message) {
                    Task { await loadFeed(force: true) }
                }
            case .loaded:
                gridContent
            }
        }
        .task(id: appState.selectedSource) {
            await loadFeed(force: false)
        }
        .onChange(of: feed.state) { state in
            if state == .loaded { FollowUpdateChecker.shared.checkIfDue(store: store) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .hongguoAccountChanged)) { _ in
            Task { await loadFeed(force: true) }
        }
        .onDisappear {
            feed.setRowFocused(false)
            stopSpeaking()
        }
        .onReceive(NotificationCenter.default.publisher(for: .tabSelectionChanged)) { note in
            if let index = note.object as? Int, index != KeepAliveTabBarController.feedTabIndex {
                stopSpeaking()
            }
        }
    }

    private var gridContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                header
                LazyVGrid(columns: columns, spacing: 48) {
                    ForEach(feed.dramas) { drama in
                        posterCard(drama)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.bottom, 80)
            }
            .padding(.top, 36)
        }
        .onChange(of: focusedID) { id in
            feed.setRowFocused(id != nil)
            guard let id, let index = feed.dramas.firstIndex(where: { $0.id == id }) else {
                stopSpeaking()
                return
            }
            scheduleSpeak(feed.dramas[index].title)
            if feed.dramas.count - index <= 10 {
                feed.loadMoreIfNeeded(nearEnd: true)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("为你推荐")
                .font(.system(size: TVTheme.TextSize.title2, weight: .bold))
                .foregroundColor(TVTheme.textPrimary)
            Spacer()
            Button {
                feed.refreshFresh()
            } label: {
                HStack(spacing: 10) {
                    if feed.refreshing {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(feed.refreshing ? "加载中" : "换一批")
                }
                .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
                .foregroundColor(refreshFocused ? TVTheme.ink : TVTheme.textPrimary)
                .background(Capsule().fill(refreshFocused ? TVTheme.textPrimary : TVTheme.surfaceBright))
            }
            .buttonStyle(TVPressButtonStyle())
            .focused($refreshFocused)
            .opacity(feed.refreshing ? 0.6 : 1)
            .scaleEffect(refreshFocused && !reduceMotion ? TVTheme.buttonScale : 1)
            .animation(reduceMotion ? nil : TVTheme.focusAnimation, value: refreshFocused)
        }
        .padding(.horizontal, 80)
    }

    private func posterCard(_ drama: Drama) -> some View {
        let isFocused = focusedID == drama.id
        let isLoading = launcher.loadingDramaID == drama.id
        return Button {
            stopSpeaking()
            launcher.play(drama, store: store)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                TVPosterImage(drama: drama)
                    .overlay {
                        if isLoading {
                            ZStack {
                                Color.black.opacity(0.45)
                                ProgressView()
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
                    .tvFocusEffect(focused: isFocused, scale: TVTheme.focusScale, cornerRadius: TVTheme.posterRadius, stroke: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text(drama.title)
                        .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                        .foregroundColor(isFocused ? TVTheme.textPrimary : TVTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let subtitle = subtitle(for: drama) {
                        Text(subtitle)
                            .font(.system(size: TVTheme.TextSize.caption2))
                            .foregroundColor(TVTheme.textTertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focusedID, equals: drama.id)
        .contextMenu {
            Button {
                path.append(drama)
            } label: {
                Label("查看详情与选集", systemImage: "list.bullet")
            }
            Button {
                store.toggleFollow(drama)
            } label: {
                let following = store.isFollowing(drama)
                Label(following ? "取消追剧" : "加入追剧", systemImage: following ? "heart.slash" : "heart")
            }
        }
        .zIndex(isFocused ? 1 : 0)
    }

    private func subtitle(for drama: Drama) -> String? {
        var parts: [String] = []
        if drama.episodes > 0 { parts.append("共 \(drama.episodes) 集") }
        if !drama.category.isEmpty { parts.append(drama.category) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var loadingView: some View {
        VStack(spacing: 20) {
            ProgressView()
            Text("正在加载推荐…")
                .font(.system(size: TVTheme.TextSize.callout))
                .foregroundColor(TVTheme.textSecondary)
        }
    }

    private func loadFeed(force: Bool) async {
        let source = appState.selectedSource
        guard force || loadedSource != source || feed.dramas.isEmpty else { return }
        await feed.load(source: source, force: force || loadedSource != source)
        loadedSource = source
    }

    private func scheduleSpeak(_ title: String) {
        TitleSpeaker.shared.schedule(title, owner: speechOwner)
    }

    private func stopSpeaking() {
        TitleSpeaker.shared.stop(owner: speechOwner)
    }
}

@MainActor
final class TitleSpeaker {
    static let shared = TitleSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var speakTask: Task<Void, Never>?
    private var owner: UUID?

    func schedule(_ text: String, owner: UUID) {
        stop()
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "speakDramaTitle") as? Bool ?? true
        guard enabled, !text.isEmpty else { return }
        self.owner = owner
        let language = defaults.string(forKey: "speakDramaLanguage") ?? "zh-CN"
        speakTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let data = await EdgeTTS.shared.synthesize(text: text, code: language)
            guard !Task.isCancelled else { return }
            if let data, playAudio(data) { return }
            speakFallback(text, language: language == "zh-CN-male" ? "zh-CN" : language)
        }
    }

    func stop(owner: UUID? = nil) {
        guard owner == nil || owner == self.owner else { return }
        self.owner = nil
        speakTask?.cancel()
        speakTask = nil
        player?.stop()
        player = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    private func playAudio(_ data: Data) -> Bool {
        guard let audio = try? AVAudioPlayer(data: data), audio.play() else { return false }
        player = audio
        return true
    }

    private func speakFallback(_ text: String, language: String) {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }
}

private actor EdgeTTS {
    static let shared = EdgeTTS()
    private static let clientParts = ["6A5AA1D4EAFF4E9F", "B37E23D68491D6F4"]
    private static var clientKey: String { clientParts.joined() }
    private static let maxCacheBytes = 10 * 1024 * 1024
    private static let maxCacheFiles = 300
    private let cacheDir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TitleTTS", isDirectory: true)
    }()

    func synthesize(text: String, code: String) async -> Data? {
        guard !Task.isCancelled else { return nil }
        let voice = Self.voiceName(for: code)
        let cacheURL = cacheFile(text: text, voice: voice)
        if let cached = try? Data(contentsOf: cacheURL), !cached.isEmpty {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: cacheURL.path)
            return cached
        }
        guard let audio = try? await Self.fetchFromEdge(text: text, voice: voice),
              !Task.isCancelled, !audio.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? audio.write(to: cacheURL, options: .atomic)
        pruneCacheIfNeeded()
        return audio
    }

    private func pruneCacheIfNeeded() {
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

    private func cacheFile(text: String, voice: String) -> URL {
        let digest = SHA256.hash(data: Data("\(voice)|\(text)".utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDir.appendingPathComponent("\(hex).mp3")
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
            + "\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}"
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
                if offset < frame.count {
                    guard frame.count - offset <= maxCacheBytes - audio.count else { throw URLError(.dataLengthExceedsMaximum) }
                    audio.append(frame[offset...])
                }
            case .string(let payload):
                if payload.contains("Path:turn.end") { return audio }
            @unknown default:
                break
            }
        }
    }
}

extension Notification.Name {
    /// 焦点在标签栏、选中推荐页时按了播放/暂停键。
    static let feedHeroTogglePlayback = Notification.Name("guoapp.feedHeroTogglePlayback")
    /// 标签切换了（object 为新选中的下标，见 KeepAliveTabBarController）。
    static let tabSelectionChanged = Notification.Name("guoapp.tabSelectionChanged")
    /// 要求切到某个标签（object 为下标，由 KeepAliveTabBarController 执行）。
    static let selectTab = Notification.Name("guoapp.selectTab")
    /// 红果账号登录、切换或退出：通知推荐页强制刷新推荐流。
    static let hongguoAccountChanged = Notification.Name("guoapp.hongguoAccountChanged")
}
