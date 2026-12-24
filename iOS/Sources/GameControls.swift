import SwiftUI
import UIKit

enum PatinaStyle {
    static let paper = adaptive(light: (0.914, 0.925, 0.906), dark: (0.094, 0.114, 0.110))
    static let surface = adaptive(light: (0.973, 0.980, 0.969), dark: (0.145, 0.172, 0.165))
    static let ink = adaptive(light: (0.114, 0.145, 0.133), dark: (0.910, 0.925, 0.910))
    static let secondary = adaptive(light: (0.322, 0.376, 0.353), dark: (0.655, 0.702, 0.678))
    static let accent = adaptive(light: (0.110, 0.455, 0.430), dark: (0.435, 0.812, 0.765))
    static let line = ink.opacity(0.12)
    static let shadow = adaptive(light: (0.07, 0.10, 0.09), dark: (0, 0, 0))
    static let cloth = Color(red: 0.17, green: 0.20, blue: 0.19)
    static let chalk = Color(red: 0.945, green: 0.957, blue: 0.937)

    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
}

struct PaperBackground: View {
    var body: some View { PatinaStyle.paper.ignoresSafeArea() }
}

struct StageChip: ViewModifier {
    var selected = false

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(selected ? .regular.tint(PatinaStyle.chalk.opacity(0.34)).interactive() : .regular.interactive(), in: .capsule)
        } else {
            content.background(selected ? AnyShapeStyle(PatinaStyle.chalk.opacity(0.30)) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
        }
    }
}

struct StageButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(PatinaStyle.chalk)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Capsule())
            .modifier(StageChip(selected: selected))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .environment(\.colorScheme, .dark)
    }
}

struct PatinaButtonStyle: ButtonStyle {
    var filled = false
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .foregroundStyle(filled ? PatinaStyle.surface : (selected ? PatinaStyle.accent : PatinaStyle.ink))
            .background(filled ? PatinaStyle.ink : (selected ? PatinaStyle.accent.opacity(0.10) : PatinaStyle.surface), in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(selected ? PatinaStyle.accent.opacity(0.45) : .clear, lineWidth: 1) }
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct AutoKnockBar: View {
    @ObservedObject var game: GameState

    private var title: String {
        guard game.autoKnocking else { return "自动敲" }
        guard let left = game.autoKnockSecondsLeft else { return "停下" }
        return String(format: "%d:%02d", left / 60, left % 60)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                HStack(spacing: 8) { controls }.labelStyle(.iconOnly)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { controls }
                    HStack(spacing: 8) { controls }.labelStyle(.iconOnly)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: game.autoKnocking)
    }

    @ViewBuilder private var controls: some View {
        Button { game.toggleAutoKnock() } label: {
            Label(title, systemImage: game.autoKnocking ? "pause.fill" : "play.fill").monospacedDigit()
        }
        .buttonStyle(StageButtonStyle(selected: game.autoKnocking))
        .accessibilityLabel(game.autoKnocking ? "停止自动敲" : "自动敲")
        .accessibilityHint("按所选快慢自动敲木鱼")
        Menu {
            Picker("快慢", selection: $game.autoKnockPace) {
                ForEach(AutoKnockPace.allCases) { Text("\($0.title)，每分钟 \($0.rawValue) 槌").tag($0.rawValue) }
            }
        } label: {
            Label(AutoKnockPace(rawValue: game.autoKnockPace)?.title ?? "快慢", systemImage: "metronome").stageLabel()
        }
        .accessibilityLabel("快慢")
        Menu {
            Picker("多久停下", selection: $game.autoKnockMinutes) {
                ForEach(AutoKnockTimer.allCases) { Text($0.title).tag($0.rawValue) }
            }
        } label: {
            Label((AutoKnockTimer(rawValue: game.autoKnockMinutes) ?? .off).shortTitle, systemImage: "timer").stageLabel()
        }
        .accessibilityLabel("定时停止，\((AutoKnockTimer(rawValue: game.autoKnockMinutes) ?? .off).title)")
    }
}

extension View {
    func stageLabel() -> some View {
        font(.subheadline.weight(.medium))
            .foregroundStyle(PatinaStyle.chalk)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Capsule())
            .modifier(StageChip())
            .environment(\.colorScheme, .dark)
    }
}
