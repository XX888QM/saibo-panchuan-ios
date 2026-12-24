import SwiftUI

struct SeasonLine: View {
    private let greeting = Seasons.greeting()

    var body: some View {
        HStack(spacing: 8) {
            Text(greeting.title).fontWeight(.semibold)
            Text(greeting.note).opacity(0.88)
        }
        .font(.footnote)
        .foregroundStyle(PatinaStyle.chalk)
        .shadow(color: .black.opacity(0.6), radius: 5, y: 1)
        .lineLimit(2)
        .accessibilityElement(children: .combine)
    }
}

struct SoundscapePill: View {
    @ObservedObject var game: GameState

    var body: some View {
        Button { game.stopSoundscape() } label: {
            HStack(spacing: 8) {
                Image(systemName: game.soundscapeScene.symbol)
                Text(game.soundscapeScene.title)
                if let left = game.soundscapeSecondsLeft {
                    Text(String(format: "%d:%02d", left / 60, left % 60)).monospacedDigit().opacity(0.8)
                }
                Image(systemName: "stop.fill").font(.caption)
            }
        }
        .buttonStyle(StageButtonStyle())
        .accessibilityLabel("正在放\(game.soundscapeScene.title)，点一下停止")
    }
}

struct SoundPage: View {
    @ObservedObject var game: GameState
    @Environment(\.dismiss) private var dismiss
    private let minuteChoices = [15, 30, 60, 0]

    var body: some View {
        Form {
            Section {
                Toggle("盘玩声音", isOn: Binding(get: { !game.muted }, set: { game.muted = !$0 }))
                HStack(spacing: 14) {
                    Image(systemName: "speaker.wave.1").foregroundStyle(PatinaStyle.secondary).accessibilityHidden(true)
                    Slider(value: Binding(get: { game.soundVolume }, set: { game.soundVolume = $0 }), in: 0...1) { Text("音量") }
                }
                .disabled(game.muted && !game.soundscapeActive)
                Toggle("震动", isOn: $game.hapticsEnabled)
                Picker("木鱼音色", selection: Binding(get: { game.woodenFishTone }, set: { game.woodenFishTone = $0 })) {
                    ForEach(WoodenFishTone.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle("停手后说一句行话", isOn: $game.showPatinaFeedback)
            } footer: { Text("手机拨到静音时，盘玩只震不响。") }
            .listRowBackground(PatinaStyle.surface)

            Section {
                Picker("声景", selection: $game.soundscapeSceneRaw) {
                    ForEach(SoundscapeScene.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("多久停下", selection: $game.soundscapeMinutes) {
                    ForEach(minuteChoices, id: \.self) { Text($0 == 0 ? "一直放" : "\($0) 分钟").tag($0) }
                }
                Toggle("隔几秒轻敲一声木鱼", isOn: $game.soundscapeFish)
                Button(game.soundscapeActive ? "停止播放" : "开始播放") {
                    if game.soundscapeActive { game.stopSoundscape() } else { game.startSoundscape(); dismiss() }
                }
                .foregroundStyle(PatinaStyle.accent)
            } header: { Text("睡前声景") } footer: { Text("锁屏也接着放，最后一分钟慢慢变轻。静音时也会响。") }
            .listRowBackground(PatinaStyle.surface)

            Section {
                Button("开始三分钟") { dismiss(); game.startQuiet() }.foregroundStyle(PatinaStyle.accent)
            } header: { Text("三分钟静心") } footer: { Text("屏幕上只留手里这一件，到点提醒您。") }
            .listRowBackground(PatinaStyle.surface)
        }
        .foregroundStyle(PatinaStyle.ink)
        .scrollContentBackground(.hidden)
        .background { PaperBackground() }
        .navigationTitle("声音")
        .navigationBarTitleDisplayMode(.inline)
    }
}
