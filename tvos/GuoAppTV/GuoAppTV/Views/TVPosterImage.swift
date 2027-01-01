import SwiftUI
import UIKit

struct TVPosterImage: View {
    let drama: Drama
    var maxPointSize: CGFloat = 462
    @State private var loaded: (key: String, image: UIImage)?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let image = loaded?.key == imageKey ? loaded?.image : nil
        ZStack {
            Rectangle().fill(TVTheme.surface)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(2 / 3, contentMode: .fill)
                    .transition(.opacity)
            } else {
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
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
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
