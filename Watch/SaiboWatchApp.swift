import SwiftUI
import WatchKit
import WatchConnectivity
import AVFoundation

private enum Palette {
    static let background = Color(red: 0.106, green: 0.133, blue: 0.125)
    static let text = Color(red: 0.910, green: 0.925, blue: 0.910)
    static let accent = Color(red: 0.435, green: 0.812, blue: 0.765)
    static func title(_ size: CGFloat) -> Font { .system(size: size) }
}

private final class StrikeSound {
    private var players: [AVAudioPlayer] = []
    private var next = 0

    init() {
        guard let url = Bundle.main.url(forResource: "mokugyo-hit", withExtension: "wav") else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        players = (0..<3).compactMap { _ in
            let p = try? AVAudioPlayer(contentsOf: url)
            p?.prepareToPlay()
            return p
        }
    }

    func play() {
        guard !players.isEmpty else { return }
        let p = players[next]
        next = (next + 1) % players.count
        p.currentTime = 0
        p.play()
    }
}

@MainActor
final class WatchModel: NSObject, ObservableObject {
    private enum Key {
        static let day = "watch.day", merit = "watch.merit", beads = "watch.beads"
        static let batches = "watch.batches"
        static let snapshot = "watch.snapshot"
    }

    private static let malaSize = 108

    @Published private(set) var localMerit = 0
    @Published private(set) var localBeads = 0
    @Published private var pending = WatchTransferQueue()
    private var unsentMerit: Int { pending.unsent(on: day).reduce(0) { $0 + $1.merit } }
    private var unsentBeads: Int { pending.unsent(on: day).reduce(0) { $0 + $1.beads } }
    @Published private(set) var snapshot: SharedSnapshot?
    @Published private(set) var showMalaDone = false

    private let defaults = UserDefaults.standard
    private let sound = StrikeSound()
    private var day = SharedSnapshot.todayKey()
    private var flushTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?

    override init() {
        super.init()
        let saved = defaults.string(forKey: Key.day)
        if saved == day {
            localMerit = defaults.integer(forKey: Key.merit)
            localBeads = defaults.integer(forKey: Key.beads)
        }
        if let data = defaults.data(forKey: Key.batches),
           let saved = try? JSONDecoder().decode([WatchTransferQueue.Batch].self, from: data) {
            pending = WatchTransferQueue(batches: saved)
        }
        if let data = defaults.data(forKey: Key.snapshot) { snapshot = Self.decode(data) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoCounts") { localMerit = 108; localBeads = 172; snapshot = nil; return }
        #endif
        activateSession()
        flush()
    }

    var meritShown: Int {
        guard let s = todaySnapshot else { return localMerit }
        return max(Int(s.todayMerit) + unsentMerit, localMerit)
    }
    var beadsShown: Int {
        guard let s = todaySnapshot else { return localBeads }
        return max(Int(s.todayBeads) + unsentBeads, localBeads)
    }
    private var todaySnapshot: SharedSnapshot? { snapshot?.normalized(for: SharedSnapshot.todayKey()) }

    func strike() {
        rollDayIfNeeded()
        WKInterfaceDevice.current().play(.click)
        sound.play()
        localMerit += 1
        record(merit: 1, beads: 0)
    }

    func addBeads(_ n: Int) {
        guard n > 0 else { return }
        rollDayIfNeeded()
        let before = beadsShown
        WKInterfaceDevice.current().play(.click)
        localBeads += n
        record(merit: 0, beads: n)
        if beadsShown / Self.malaSize > before / Self.malaSize { celebrateMala() }
    }

    func refreshDay() {
        rollDayIfNeeded()
        flush()
        objectWillChange.send()
    }

    private func celebrateMala() {
        WKInterfaceDevice.current().play(.success)
        showMalaDone = true
        bannerTask?.cancel()
        bannerTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { showMalaDone = false }
        }
    }

    private func rollDayIfNeeded() {
        let today = SharedSnapshot.todayKey()
        guard today != day else { return }
        day = today
        localMerit = 0; localBeads = 0
    }

    private func record(merit: Int, beads: Int) {
        pending.record(day: day, merit: merit, beads: beads)
        defaults.set(day, forKey: Key.day)
        defaults.set(localMerit, forKey: Key.merit)
        defaults.set(localBeads, forKey: Key.beads)
        persistPending()
        scheduleFlush()
    }

    @discardableResult
    private func persistPending(flushToDisk: Bool = false) -> Bool {
        guard let data = try? JSONEncoder().encode(pending.batches) else { return false }
        defaults.set(data, forKey: Key.batches)
        return !flushToDisk || defaults.synchronize()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task {
            try? await Task.sleep(for: .seconds(3))
            flushTask = nil
            if !Task.isCancelled { flush() }
        }
    }

    func flush() {
        retryTask?.cancel()
        retryTask = nil
        let now = Date()
        if pending.pruneExpired(at: now) { persistPending(flushToDisk: true) }

        var transferExpiry: Date?
        var retryAt: Date?
        if WCSession.isSupported(), WCSession.default.activationState == .activated {
            let session = WCSession.default
            var inFlight: Set<String> = []
            for transfer in session.outstandingUserInfoTransfers {
                guard let batch = WatchTransferQueue.Batch(userInfo: transfer.userInfo) else { continue }
                guard let deadline = batch.deliveryDeadline, !batch.isExpired(at: now) else {
                    transfer.cancel()
                    continue
                }
                inFlight.insert(batch.id)
                transferExpiry = min(transferExpiry ?? deadline, deadline)
            }

            let ready = pending.prepare(outstanding: inFlight, now: now)
            if !ready.isEmpty, persistPending(flushToDisk: true) {
                for batch in ready where !batch.isExpired(at: Date()) {
                    session.transferUserInfo(batch.userInfo)
                    inFlight.insert(batch.id)
                }
            }
            retryAt = pending.nextRetry(outstanding: inFlight)
        }

        guard let wakeAt = [retryAt, pending.nextExpiry(), transferExpiry].compactMap({ $0 }).min() else { return }
        let delay = min(WatchDeliveryWindow.lifetime, max(0, wakeAt.timeIntervalSinceNow))
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            self?.retryTask = nil
            self?.flush()
        }
    }

    private func activateSession() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    private static func decode(_ data: Data) -> SharedSnapshot? {
        try? JSONDecoder().decode(SharedSnapshot.self, from: data)
    }

    fileprivate func receive(context: [String: Any]) {
        guard let data = context[WatchMessage.snapshot] as? Data, let s = Self.decode(data) else { return }
        snapshot = s
        defaults.set(data, forKey: Key.snapshot)
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in
            receive(context: context)
            flush()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in receive(context: context) }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard let batch = WatchTransferQueue.Batch(userInfo: userInfoTransfer.userInfo) else { return }
        let succeeded = error == nil
        Task { @MainActor in
            pending.finish(batch, succeeded: succeeded, now: Date())
            persistPending(flushToDisk: true)
            flush()
        }
    }
}

@main
struct SaiboWatchApp: App {
    @StateObject private var model = WatchModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.refreshDay() } else { model.flush() }
                }
        }
    }
}

struct RootView: View {
    #if DEBUG
    @State private var page = ProcessInfo.processInfo.arguments.contains("-beadsPage") ? 1 : 0
    #else
    @State private var page = 0
    #endif

    var body: some View {
        NavigationStack {
            TabView(selection: $page) {
                WoodenFishPage()
                    .navigationTitle("木鱼")
                    .containerBackground(Palette.background.gradient, for: .tabView)
                    .tag(0)
                BeadsPage(isActive: page == 1)
                    .navigationTitle("数珠")
                    .containerBackground(Palette.background.gradient, for: .tabView)
                    .tag(1)
            }
            .tabViewStyle(.verticalPage)
        }
        .tint(Palette.accent)
    }
}

private struct CountLabel: View {
    let value: Int
    let caption: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(value)")
                .font(Palette.title(22))
                .foregroundStyle(Palette.text)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: false))
                .animation(.snappy(duration: 0.22), value: value)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(Palette.text.opacity(0.65))
        }
        .lineLimit(1)
    }
}

private struct Ripple: Identifiable { let id = UUID(); let dx: CGFloat }

private struct FishPose {
    var sx = 1.0
    var sy = 1.0
}

struct WoodenFishPage: View {
    @EnvironmentObject var model: WatchModel
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var hits = 0
    @State private var ripples: [Ripple] = []
    @State private var pressed = false

    var body: some View {
        VStack(spacing: 2) {
        GeometryReader { geo in
            let w = geo.size.width
            let fishW = min(w * 0.54, geo.size.height * 492 / 560)
            let fishH = fishW * 560 / 492
            let center = CGPoint(x: w / 2, y: geo.size.height * 0.51)
            let malletL = fishW * 1.2
            let pivot = CGPoint(x: center.x + fishW * 0.90, y: center.y + fishH * 0.56)
            let contact = CGPoint(x: pivot.x - cos(44 * .pi / 180) * malletL * 0.88,
                                  y: pivot.y - sin(44 * .pi / 180) * malletL * 0.88)
            ZStack {
                if !dimmed {
                    RadialGradient(colors: [Palette.text.opacity(0.28), .clear],
                                   center: .center, startRadius: 2, endRadius: fishW * 0.7)
                        .frame(width: fishW * 1.6, height: fishW * 1.6)
                        .keyframeAnimator(initialValue: 0.25, trigger: hits) { view, v in view.opacity(v) } keyframes: { _ in
                            LinearKeyframe(0.9, duration: 0.05)
                            CubicKeyframe(0.25, duration: 0.7)
                        }
                        .position(center)
                }
                Image("WoodenFishBody")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: fishW, height: fishH)
                    .keyframeAnimator(initialValue: FishPose(), trigger: hits) { view, pose in
                        view.scaleEffect(x: pose.sx, y: pose.sy, anchor: .bottom)
                    } keyframes: { _ in
                        KeyframeTrack(\.sy) {
                            LinearKeyframe(0.955, duration: 0.05)
                            SpringKeyframe(1, duration: 0.4, spring: .init(response: 0.32, dampingRatio: 0.45))
                        }
                        KeyframeTrack(\.sx) {
                            LinearKeyframe(1.02, duration: 0.05)
                            SpringKeyframe(1, duration: 0.4, spring: .init(response: 0.32, dampingRatio: 0.45))
                        }
                    }
                    .shadow(color: .black.opacity(0.55), radius: 10, y: 8)
                    .opacity(dimmed ? 0.55 : 1)
                    .position(center)
                ForEach(ripples) { ripple in
                    RippleRing(size: fishW * 0.5).position(x: contact.x + ripple.dx, y: contact.y)
                }
                Image("WoodenFishMallet")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: malletL, height: malletL * 122 / 560)
                    .keyframeAnimator(initialValue: 0.0, trigger: hits) { view, v in
                        view.rotationEffect(.degrees(60 - 16 * v), anchor: .trailing)
                    } keyframes: { _ in
                        LinearKeyframe(1, duration: 0.045)
                        SpringKeyframe(0, duration: 0.35, spring: .init(response: 0.26, dampingRatio: 0.5))
                    }
                    .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
                    .opacity(dimmed ? 0.55 : 1)
                    .position(x: pivot.x - malletL / 2, y: pivot.y)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !pressed { pressed = true; tap() } }
                    .onEnded { _ in pressed = false }
            )
        }
            CountLabel(value: model.meritShown, caption: "槌")
        }
        .accessibilityElement()
        .accessibilityLabel("木鱼，今天 \(model.meritShown) 槌")
        .accessibilityHint("轻点敲一下")
        .accessibilityAddTraits(.isButton)
    }

    private func tap() {
        model.strike()
        hits += 1
        guard !dimmed else { return }
        let ripple = Ripple(dx: CGFloat.random(in: -4...4))
        ripples = Array((ripples + [ripple]).suffix(3))
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            ripples.removeAll { $0.id == ripple.id }
        }
    }
}

private struct RippleRing: View {
    let size: CGFloat
    @State private var spread = false

    var body: some View {
        Circle()
            .stroke(Palette.accent.opacity(0.9), lineWidth: spread ? 0.5 : 2)
            .frame(width: size, height: size * 0.42)
            .scaleEffect(spread ? 1.5 : 0.25)
            .opacity(spread ? 0 : 0.9)
            .onAppear { withAnimation(.easeOut(duration: 0.75)) { spread = true } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct BeadsPage: View {
    @EnvironmentObject var model: WatchModel
    @Environment(\.isLuminanceReduced) private var dimmed
    let isActive: Bool
    @State private var crown = 0.0
    @FocusState private var focused: Bool

    private let ringCount = 18
    private var position: Int { model.beadsShown % 108 }
    private var malaIndex: Int { model.beadsShown / 108 + 1 }
    private var malas: Int { model.beadsShown / 108 }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let bead = side * 0.13
            let radius = side / 2 - bead / 2 - 2
            ZStack {
                Circle()
                    .stroke(Palette.text.opacity(0.16), lineWidth: 1)
                    .frame(width: radius * 2, height: radius * 2)
                Circle()
                    .trim(from: 0, to: Double(position) / 108)
                    .stroke(Palette.accent.opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: (radius - bead * 0.95) * 2, height: (radius - bead * 0.95) * 2)
                    .animation(.easeOut(duration: 0.25), value: position)
                BeadRing(count: model.beadsShown, ringCount: ringCount, bead: bead, radius: radius, malas: malas)
                    .opacity(dimmed ? 0.55 : 1)
                VStack(spacing: 1) {
                    Text("\(position)")
                        .font(Palette.title(side * 0.26))
                        .foregroundStyle(Palette.text)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.18), value: position)
                    Text("颗 · 第 \(malaIndex) 串")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.text.opacity(0.65))
                }
                .opacity(model.showMalaDone ? 0 : 1)
                .scaleEffect(model.showMalaDone ? 0.85 : 1)
                Text("满一串")
                    .font(Palette.title(side * 0.13))
                    .foregroundStyle(Palette.accent)
                    .opacity(model.showMalaDone ? 1 : 0)
                    .scaleEffect(model.showMalaDone ? 1 : 1.15)
                    .blur(radius: model.showMalaDone ? 0 : 3)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture { model.addBeads(1) }
            .animation(.easeOut(duration: 0.35), value: model.showMalaDone)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(malaIndex) 串，第 \(position) 颗")
        .accessibilityHint("转动表冠或轻点数一颗")
        .accessibilityAddTraits(.isButton)
        .focusable()
        .focused($focused)
        .digitalCrownRotation($crown, from: 0, through: 1_000_000, by: 1, sensitivity: .low,
                              isContinuous: true, isHapticFeedbackEnabled: false)
        .onChange(of: crown) { old, new in
            let d = Int(new.rounded(.down)) - Int(old.rounded(.down))
            if (1...20).contains(d) { model.addBeads(d) }
        }
        .onChange(of: isActive) { _, active in focused = active }
        .onAppear { focused = isActive }
    }
}

private struct BeadRing: View {
    let count: Int
    let ringCount: Int
    let bead: CGFloat
    let radius: CGFloat
    let malas: Int

    var body: some View {
        ZStack {
            ForEach(0..<ringCount, id: \.self) { i in
                BeadView(size: bead, lit: i == count % ringCount)
                    .rotationEffect(.degrees(Double(count - i) * 360 / Double(ringCount)))
                    .offset(y: -radius)
                    .rotationEffect(.degrees(Double(i) * 360 / Double(ringCount)))
            }
        }
        .rotationEffect(.degrees(-Double(count) * 360 / Double(ringCount)))
        .animation(.spring(response: 0.32, dampingFraction: 0.7), value: count)
        .keyframeAnimator(initialValue: 1.0, trigger: malas) { view, v in view.scaleEffect(v) } keyframes: { _ in
            LinearKeyframe(1.06, duration: 0.12)
            SpringKeyframe(1, duration: 0.5, spring: .init(response: 0.4, dampingRatio: 0.5))
        }
    }
}

private struct BeadView: View {
    let size: CGFloat
    let lit: Bool

    var body: some View {
        Image("Bead")
            .resizable()
            .interpolation(.high)
            .overlay { Circle().stroke(Palette.accent, lineWidth: lit ? 1.5 : 0) }
            .frame(width: size, height: size)
            .scaleEffect(lit ? 1.2 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: lit)
            .shadow(color: .black.opacity(0.5), radius: 2, y: 1.5)
    }
}

#Preview {
    RootView().environmentObject(WatchModel())
}
