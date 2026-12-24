import SwiftUI
import UIKit

struct SharePayload: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct ShareSheet: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        return UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

@MainActor
enum ShareCard {
    static let pictureSize = CGSize(width: 1080, height: 1200)

    static func sceneImage(draw: @escaping (GraphicsContext, CGSize) -> Void) -> UIImage? {
        let scene = Canvas { context, size in
            draw(context, size)
        }
        .background(PatinaStyle.cloth)
        .frame(width: 540, height: 600)
        let renderer = ImageRenderer(content: scene)
        renderer.scale = 2
        return renderer.uiImage
    }

    static func image(name: String, tenure: String, picture: UIImage) -> UIImage? {
        render(SingleCard(name: name, tenure: tenure, picture: picture))
    }

    static func comparison(name: String, days: Int, before: UIImage, after: UIImage) -> UIImage? {
        render(ComparisonCard(name: name, days: days, before: before, after: after))
    }

    private static func render(_ card: some View) -> UIImage? {
        let renderer = ImageRenderer(content: card.environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large))
        renderer.scale = 2
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

private struct SingleCard: View {
    let name: String
    let tenure: String
    let picture: UIImage

    var body: some View {
        VStack(spacing: 0) {
            Image(uiImage: picture).resizable().scaledToFill().frame(width: 540, height: 600).clipped()
            CardFoot(name: name, tenure: tenure)
        }
        .frame(width: 540, height: 720)
        .background(PatinaStyle.paper)
    }
}

private struct ComparisonCard: View {
    let name: String
    let days: Int
    let before: UIImage
    let after: UIImage

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Image(uiImage: after).resizable().scaledToFill().frame(width: 540, height: 600).clipped()
                Image(uiImage: before).resizable().scaledToFill().frame(width: 540, height: 600).clipped()
                    .mask(alignment: .leading) { Rectangle().frame(width: 270) }
                Rectangle().fill(PatinaStyle.chalk).frame(width: 2)
            }
            .frame(width: 540, height: 600)
            .overlay(alignment: .bottomLeading) { label("刚上手") }
            .overlay(alignment: .bottomTrailing) { label("第 \(days) 天") }
            CardFoot(name: name, tenure: "同一个角度，同一束光")
        }
        .frame(width: 540, height: 720)
        .background(PatinaStyle.paper)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(PatinaStyle.chalk)
            .shadow(color: .black.opacity(0.7), radius: 4, y: 1).padding(18)
    }
}

private struct CardFoot: View {
    let name: String
    let tenure: String

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.system(size: 26, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                Text(tenure).font(.system(size: 15)).monospacedDigit().foregroundStyle(PatinaStyle.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Text("赛博盘串").font(.system(size: 15, weight: .medium)).foregroundStyle(PatinaStyle.accent)
        }
        .foregroundStyle(PatinaStyle.ink)
        .padding(.horizontal, 26)
        .frame(height: 120)
    }
}
