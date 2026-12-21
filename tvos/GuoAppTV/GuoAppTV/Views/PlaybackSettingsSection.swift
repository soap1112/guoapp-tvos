import SwiftUI

struct PlaybackSettingsSection: View {
    @AppStorage("danmakuEnabled") private var danmakuEnabled = true
    @AppStorage("danmakuMaxLines") private var danmakuMaxLines = 6
    @AppStorage("autoAdvance") private var autoAdvance = true
    @AppStorage("heroAutoplay") private var heroAutoplay = true
    @AppStorage("preferredQuality") private var preferredQuality = 0
    @AppStorage("playbackSpeed") private var playbackSpeed = 1.0
    @AppStorage("speakDramaTitle") private var speakDramaTitle = true
    @AppStorage("speakDramaLanguage") private var speakDramaLanguage = "zh-CN"
    @AppStorage("videoEnhancement") private var videoEnhancement = false

    /// 清晰度选项：与 iOS 端一致，0 = 自动 · 优先高清。
    private static let qualityOptions = [0, 1080, 720, 480]
    /// 倍速选项：与 iOS 端 playbackSpeeds 一致。
    private static let speedOptions = [0.5, 0.75, 1.0, 1.1, 1.25, 1.5, 2.0, 3.0]

    private static func qualityLabel(_ value: Int) -> String {
        value == 0 ? "自动 · 优先高清" : "\(value)P"
    }

    var body: some View {
        Section("播放") {
            Toggle("进入推荐页自动播放", isOn: $heroAutoplay)
            Toggle("自动连播", isOn: $autoAdvance)
            Toggle("朗读短剧标题", isOn: $speakDramaTitle)
                .onChange(of: speakDramaTitle) { enabled in
                    if !enabled { TitleSpeaker.shared.stop() }
                }
            Picker("朗读语音", selection: $speakDramaLanguage) {
                ForEach(Self.speechLanguageOptions, id: \.code) { option in
                    Text(option.label).tag(option.code)
                }
            }
            Picker("清晰度", selection: $preferredQuality) {
                ForEach(Self.qualityOptions, id: \.self) { quality in
                    Text(Self.qualityLabel(quality)).tag(quality)
                }
            }
            Picker("播放倍速", selection: $playbackSpeed) {
                ForEach(Self.speedOptions, id: \.self) { speed in
                    Text(String(format: "%.2fx", speed)).tag(speed)
                }
            }
            Toggle("弹幕", isOn: $danmakuEnabled)
            NavigationLink {
                DanmakuLineSettingsView(selection: $danmakuMaxLines)
            } label: {
                LabeledContent("弹幕行数", value: "\(danmakuMaxLines) 行")
            }
            Toggle("画质增强", isOn: $videoEnhancement)
        }
        .pickerStyle(.navigationLink)
    }

    private static let speechLanguageOptions: [(code: String, label: String)] = [
        ("zh-CN", "普通话（晓晓）"),
        ("zh-CN-male", "普通话（云希男声）"),
        ("zh-HK", "粤语（晓曼）"),
        ("zh-TW", "台湾国语（晓臻）"),
        ("en-US", "英语（Jenny）")
    ]

}

private struct DanmakuLineSettingsView: View {
    @Binding var selection: Int
    @Environment(\.dismiss) private var dismiss

    private let options = [
        (lines: 1, label: "极简顶部"),
        (lines: 2, label: "精简顶部"),
        (lines: 3, label: "适中"),
        (lines: 4, label: "常规"),
        (lines: 6, label: "满屏热聊"),
    ]

    var body: some View {
        List {
            ForEach(options, id: \.lines) { option in
                Button {
                    selection = option.lines
                    dismiss()
                } label: {
                    HStack {
                        Text("\(option.lines) 行 · \(option.label)")
                        Spacer()
                        if selection == option.lines { Image(systemName: "checkmark") }
                    }
                }
                .accessibilityAddTraits(selection == option.lines ? .isSelected : [])
            }
        }
        .navigationTitle("弹幕行数")
    }
}
