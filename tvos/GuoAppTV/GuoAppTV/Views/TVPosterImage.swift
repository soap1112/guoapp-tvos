import SwiftUI
import UIKit

// MARK: - 海报图

/// 海报图：加载、占位与淡入过渡（海报卡片 / 详情页共用）。
/// 固定 2:3 宽高比，占位态显示剧名；加载完成后淡入，不拉伸不裁切比例。
struct TVPosterImage: View {
    let drama: Drama
    /// 显示时的最长边（pt）：默认按海报 420 高 × 焦点放大 1.10；详情页海报 300×450 也在此内。
    var maxPointSize: CGFloat = 462
    @State private var loaded: (key: String, image: UIImage)?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let image = loaded?.key == imageKey ? loaded?.image : nil
        return ZStack {
            Rectangle().fill(TVTheme.surface)
            if image == nil {
                VStack(spacing: 10) {
                    Image(systemName: "photo")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundColor(TVTheme.textTertiary)
                    Text(drama.title)
                        .font(.system(size: TVTheme.TextSize.caption2))
                        .foregroundColor(TVTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 14)
                }
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(2 / 3, contentMode: .fill)
                    .transition(.opacity)
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
        .overlay(alignment: .bottomLeading) {
            if image != nil {
                PosterMetricsOverlay(heat: drama.heat, views: drama.views, score: drama.score)
                    .equatable()
            }
        }
        .clipped()
        .animation(.easeIn(duration: 0.25), value: image != nil)
        .task(id: imageKey) {
            let key = imageKey
            guard loaded?.key != key else { return }
            loaded = nil
            let image = await PosterCache.shared.image(for: drama, maxPixelSize: pixelSize)
            if !Task.isCancelled, let image { loaded = (key, image) }
        }
        .onDisappear { loaded = nil }
    }

    private var imageKey: String { "\(drama.id)\0\(drama.cover)\0\(pixelSize)" }

    private var pixelSize: Int {
        ImageDownsampler.maxPixelSize(forPoints: maxPointSize, scale: displayScale)
    }
}

private struct PosterMetricsOverlay: View, Equatable {
    let heat: String
    let views: String
    let score: String?

    var body: some View {
        let items = metricItems
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items, id: \.icon) { item in
                    HStack(spacing: 5) {
                        Image(systemName: item.icon)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(item.color)
                        Text(item.label)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 26)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private struct MetricItem {
        let icon: String
        let label: String
        let color: Color
    }

    private var metricItems: [MetricItem] {
        var result: [MetricItem] = []
        let heat = Self.formatMetric(self.heat)
        if !heat.isEmpty { result.append(MetricItem(icon: "flame.fill", label: heat, color: .orange)) }
        let views = Self.formatMetric(self.views)
        if !views.isEmpty { result.append(MetricItem(icon: "play.fill", label: views, color: .white.opacity(0.9))) }
        if let score = score?.trimmingCharacters(in: .whitespacesAndNewlines), !score.isEmpty,
           Double(score).map({ $0.isFinite && $0 > 0 }) ?? true {
            result.append(MetricItem(icon: "star.fill", label: score, color: .yellow))
        }
        return result
    }

    private static func formatMetric(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(trimmed) else { return trimmed }
        guard value.isFinite, value >= 1 else { return "" }
        if value >= 99_999_500 { return String(format: "%.1f亿", value / 100_000_000) }
        if value >= 10_000 { return String(format: "%.1f万", value / 10_000) }
        return "\(Int(value))"
    }
}

/// 铺满给定区域的封面（裁切、不留边）；与海报共用 PosterCache。
struct HeroCoverImage: View {
    let drama: Drama
    /// 显示时的最长边（pt）：hero 面板 1080；模糊的氛围底用 96（2x 屏 192px）再缓存放大。
    var maxPointSize: CGFloat = 1080
    @State private var image: UIImage?
    @State private var loadedKey: String?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let key = cacheKey
        let currentImage = loadedKey == key ? image : nil
        TVTheme.surfaceDim
            .overlay {
                if let currentImage {
                    Image(uiImage: currentImage)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .animation(.easeIn(duration: 0.25), value: currentImage != nil)
            .task(id: key) {
                let fetched = await PosterCache.shared.image(for: drama, maxPixelSize: pixelSize)
                guard !Task.isCancelled, key == cacheKey else { return }
                image = fetched
                loadedKey = fetched == nil ? nil : key
            }
    }

    private var cacheKey: String {
        "\(drama.id)\0\(drama.cover)\0\(pixelSize)"
    }

    private var pixelSize: Int {
        ImageDownsampler.maxPixelSize(forPoints: maxPointSize, scale: displayScale)
    }
}
