import SwiftUI

@main struct WalnutLabApp: App {
    var body: some Scene { WindowGroup { WalnutLabScreen() } }
}

@MainActor @Observable final class WalnutLab: WalnutStageDelegate {
    let stage = WalnutStage()
    var patina = UserDefaults.standard.double(forKey: "patina")
    var ready = false
    var failure: String?
    var pushing = false
    var inspecting = false
    var touched = false
    var stats = StageStats()
    var soundOn = true { didSet { stage.feel.soundOn = soundOn } }
    var voice = WalnutFeel.Voice(rawValue: UserDefaults.standard.string(forKey: "sound") ?? "") ?? .bing {
        didSet {
            stage.feel.voice = voice
            UserDefaults.standard.set(voice.rawValue, forKey: "sound")
        }
    }
    @ObservationIgnored private var log: FileHandle?
    @ObservationIgnored private var started = Date()
    @ObservationIgnored private var samples: [StageStats] = []
    @ObservationIgnored private var charge: Float = 0
    private(set) var remaining: Int?
    private(set) var verdict: String?

    init() {
        stage.delegate = self
        stage.feel.voice = voice
    }

    func stageReady() {
        ready = true
        failure = nil
        let soak = UserDefaults.standard.double(forKey: "soak")
        if soak > 0 { startSoak(soak) }
        if UserDefaults.standard.bool(forKey: "look") { stage.toggleInspect(1) }
    }
    func stageFailed(_ error: Error) { failure = "\(error)" }
    func stage(pushing: Bool) {
        if pushing, !touched { touched = true }
        if self.pushing != pushing { self.pushing = pushing }
    }
    func stage(inspecting: Bool) { self.inspecting = inspecting }
    func stage(stats: StageStats) {
        self.stats = stats
        guard let log else { return }
        let line = String(format: "%.0f,%.1f,%.1f,%.1f,%.1f,%d,%d,%d,%.2f\n", Date().timeIntervalSince(started), stats.rate, stats.worst, stats.load, stats.circles, stats.knocks, stats.drawn, stats.heat.rawValue, UIDevice.current.batteryLevel)
        try? log.write(contentsOf: Data(line.utf8))
        samples.append(stats)
    }

    func toggleSoak() {
        if remaining != nil { stage.stopScript() } else { startSoak(900) }
    }

    private func startSoak(_ seconds: Double) {
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        charge = UIDevice.current.batteryLevel
        let url = URL.documentsDirectory.appending(path: "soak.csv")
        try? Data("seconds,fps,worst_ms,cpu,circles,knocks,drawn,heat,battery\n".utf8).write(to: url)
        log = try? FileHandle(forWritingTo: url)
        _ = try? log?.seekToEnd()
        started = Date()
        samples = []
        verdict = nil
        remaining = Int(seconds)
        stage.run(script: { [weak self] t in
            guard let self, t < seconds else { return nil }
            let left = Int(seconds - t)
            if remaining != left { remaining = left }
            let beat = t.truncatingRemainder(dividingBy: 24)
            if beat < 15 { return 2 * .pi * 0.45 * (1 + 0.15 * sin(t * 5)) }
            if beat < 21 { return 2 * .pi * (t.truncatingRemainder(dividingBy: 0.7) < 0.28 ? 1.6 : 0.1) }
            return 0
        }, ended: { [weak self] in self?.finishSoak() })
    }

    private func finishSoak() {
        UIApplication.shared.isIdleTimerDisabled = false
        remaining = nil
        try? log?.close()
        log = nil
        let busy = samples.dropFirst(2).filter { $0.rate > 5 }
        guard !busy.isEmpty else { return }
        let hottest = samples.map(\.heat.rawValue).max() ?? 0
        let used = Int(((charge - UIDevice.current.batteryLevel) * 100).rounded())
        verdict = String(format: "盘了 %.0f 分钟：平均每秒 %.0f 帧，最慢一帧 %.0f 毫秒，最热时%@，用电 %d%%", Date().timeIntervalSince(started) / 60,
                         busy.map(\.rate).reduce(0, +) / Double(busy.count), busy.map(\.worst).max() ?? 0, Self.heat(.init(rawValue: hottest) ?? .nominal), max(0, used))
    }

    static func heat(_ state: ProcessInfo.ThermalState) -> String {
        switch state { case .nominal: "不热"; case .fair: "微温"; case .serious: "偏热"; default: "烫" }
    }
}

struct WalnutStageHost: UIViewRepresentable {
    let stage: WalnutStage
    func makeUIView(context: Context) -> WalnutStage { stage }
    func updateUIView(_ view: WalnutStage, context: Context) {}
}

struct WalnutLabScreen: View {
    @State private var lab = WalnutLab()
    @State private var tuning = UserDefaults.standard.bool(forKey: "tuning")
    @Environment(\.scenePhase) private var phase

    private var quiet: Bool { lab.pushing && !tuning }

    var body: some View {
        ZStack {
            Color(red: 0.17, green: 0.20, blue: 0.19)
            WalnutStageHost(stage: lab.stage).opacity(lab.ready ? 1 : 0)
            overlay.opacity(quiet ? 0 : 1).animation(.easeOut(duration: quiet ? 0.18 : 0.5).delay(quiet ? 0 : 0.7), value: quiet)
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.35), value: lab.ready)
        .preferredColorScheme(.dark)
        .statusBarHidden(quiet)
        .task { await lab.stage.load(patina: lab.patina) }
        .onChange(of: phase) { _, now in lab.stage.set(foreground: now == .active) }
    }

    private var overlay: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("狮子头").font(.system(size: 21, weight: .semibold))
                    Text(PatinaBaker.stage(lab.patina)).font(.system(size: 15)).opacity(0.8)
                }
                .allowsHitTesting(false)
                Spacer()
                Button { lab.soundOn.toggle() } label: {
                    Image(systemName: lab.soundOn ? "speaker.wave.2" : "speaker.slash").font(.system(size: 19)).frame(width: 48, height: 48).contentShape(.rect)
                }
                .accessibilityLabel(lab.soundOn ? "关声音" : "开声音")
            }
            Spacer()
            if let failure = lab.failure {
                Text("三维画面没加载出来\n\(failure)").font(.callout).frame(maxWidth: .infinity)
            } else if lab.inspecting {
                hint("拖着翻面看，双击放回去")
            } else if lab.ready, !lab.touched {
                hint("推一下，双击拿起来看")
            }
            HStack {
                Spacer()
                Button { withAnimation(.snappy(duration: 0.25)) { tuning.toggle() } } label: {
                    Image(systemName: tuning ? "chevron.down" : "slider.horizontal.3").font(.system(size: 19)).frame(width: 48, height: 48).contentShape(.rect)
                }
                .accessibilityLabel(tuning ? "收起调试" : "打开调试")
            }
            if tuning { panel }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.45), radius: 5, y: 1)
        .padding(.horizontal, 22)
        .padding(.top, 66)
        .padding(.bottom, 34)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 17)).frame(maxWidth: .infinity).padding(.bottom, 18).allowsHitTesting(false)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text("包浆").font(.system(size: 15))
                Slider(value: $lab.patina, in: 0...1) { Text("包浆") }
                    .tint(.white)
                    .onChange(of: lab.patina) { _, value in lab.stage.set(patina: value) }
                Text(PatinaBaker.stage(lab.patina)).font(.system(size: 15, weight: .medium)).frame(width: 52, alignment: .trailing)
            }
            HStack(spacing: 14) {
                Text("声音").font(.system(size: 15))
                Picker("声音", selection: $lab.voice) {
                    ForEach(WalnutFeel.Voice.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Text(String(format: "%.1f 圈　磕碰 %d 次　每秒 %.0f 帧　处理器 %.0f%%　%@", lab.stats.circles, lab.stats.knocks, lab.stats.rate, lab.stats.load, WalnutLab.heat(lab.stats.heat)))
                .font(.system(size: 13)).monospacedDigit().opacity(0.85)
            Button { lab.toggleSoak() } label: {
                Text(lab.remaining.map { "自动盘着，还剩 \($0 / 60) 分 \($0 % 60) 秒，点一下停" } ?? "自动盘 15 分钟，测发热")
                    .font(.system(size: 15, weight: .medium)).monospacedDigit().frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white.opacity(0.16), in: .rect(cornerRadius: 12)).contentShape(.rect)
            }
            if let verdict = lab.verdict { Text(verdict).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(16)
        .background(.black.opacity(0.34), in: .rect(cornerRadius: 18))
    }
}
