import SwiftUI
import UIKit

@main
enum AppearanceTests {
    @MainActor
    static func main() {
        for scheme in [ColorScheme.light, .dark] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            let paper = luminance(PatinaStyle.paper.resolve(in: environment))
            assert(scheme == .dark ? paper < 0.05 : paper > 0.7)
            for background in [PatinaStyle.paper, PatinaStyle.surface] {
                let base = luminance(background.resolve(in: environment))
                for foreground in [PatinaStyle.ink, PatinaStyle.secondary, PatinaStyle.accent] {
                    let text = luminance(foreground.resolve(in: environment))
                    assert((max(base, text) + 0.05) / (min(base, text) + 0.05) >= 4.5,
                           "Insufficient text contrast in \(scheme)")
                }
            }
            let chalk = luminance(PatinaStyle.chalk.resolve(in: environment)), cloth = luminance(PatinaStyle.cloth.resolve(in: environment))
            assert((chalk + 0.05) / (cloth + 0.05) >= 4.5, "Insufficient text contrast on the desk cloth")
        }
        let cards = [ShareCard.image(name: "明暗适配自检", tenure: "第 1 天", picture: UIImage()),
                     ShareCard.comparison(name: "明暗适配自检", days: 2, before: UIImage(), after: UIImage())]
        for card in cards {
            let height = 1440
            guard let image = card?.cgImage else {
                fatalError("Share card did not render")
            }
            assert(image.width == 1080 && image.height == height)
            var rgba = [UInt8](repeating: 0, count: 4)
            let context = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1080, height: height))
            assert(rgba[3] == 255)
            assert(rgba[0] > 220, "Share cards always use the light palette")
        }
        print("AppearanceTests passed: light/dark palette, text contrast, rendered share cards")
    }

    private static func luminance(_ color: Color.Resolved) -> Double {
        func linear(_ value: Float) -> Double {
            let value = Double(value)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }
}
