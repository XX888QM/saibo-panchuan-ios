import SwiftUI

struct GameView: View {
    enum Panel: String, Identifiable {
        case thenNow, days, sound, archive
        var id: String { rawValue }
    }

    @StateObject private var game = GameState()
    @StateObject private var link = StageLink()
    @StateObject private var album = StageAlbum.shared
    @State private var panel: Panel?
    @State private var deskOpen = false
    @State private var showing = true
    @State private var endingQuiet = false
    @State private var sharePayload: SharePayload?
    @State private var preparingShare = false
    @State private var settling: Task<Void, Never>?
    @State private var beat = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var covered: Bool { panel != nil || deskOpen || sharePayload != nil }
    private var solid: Bool {
        if #available(iOS 18, *) { return !link.failed }
        return false
    }

    var body: some View {
        ZStack {
            PatinaStyle.cloth.ignoresSafeArea()
            stage.ignoresSafeArea()
            if showing || voiceOver {
                overlay.transition(.opacity)
            }
            if game.practiceOn && game.practiceAvailable && !game.isQuiet && !link.inspecting {
                BeadTally(game: game).frame(maxHeight: .infinity, alignment: .top).padding(.top, 52)
            }
            if deskOpen {
                DeskView(game: game, album: album, close: { setDesk(false) })
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.12)))
                    .zIndex(1)
            }
        }
        .statusBarHidden(!showing && !deskOpen)
        .persistentSystemOverlays(showing || deskOpen ? .automatic : .hidden)
        .tint(PatinaStyle.accent)
        .onAppear {
            if #available(iOS 18, *) {
                let link = link
                album.hold = { link.touching || (link.fetching && !covered) }
                game.portraitMaker = { item, material, patina in
                    while link.touching { try? await Task.sleep(for: .milliseconds(400)) }
                    return await StageAlbum.shared.keepsake(item, material, patina: patina)
                }
            }
            game.ensureKeepsake()
            if scenePhase == .active { game.prewarmSound() }
        }
        .onChange(of: link.touching) { _, touching in settle(touching) }
        .onChange(of: game.item) { link.retry() }
        .onChange(of: game.strandMaterial) { link.retry() }
        .onChange(of: scenePhase) { _, phase in follow(phase) }
        .onDisappear { game.haltSound() }
        .onReceive(beat) { _ in
            game.tickQuiet(active: scenePhase == .active)
        }
        .sheet(item: $panel) { panel in
            NavigationStack {
                Group {
                    switch panel {
                    case .thenNow: ThenNowView(game: game, album: album)
                    case .days: CalendarPage(game: game)
                    case .sound: SoundPage(game: game)
                    case .archive: ArchiveTransferView(game: game)
                    }
                }
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { self.panel = nil } } }
            }
            .tint(PatinaStyle.accent)
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $sharePayload) { ShareSheet(image: $0.image) }
        .modifier(GameAlerts(game: game, endingQuiet: $endingQuiet, quietPanel: panel != nil) { panel = .archive })
    }

    @ViewBuilder private var stage: some View {
        if #available(iOS 18, *), !link.failed {
            ZStack {
                StageSurface(game: game, link: link, covered: covered)
                    .opacity(link.shown ? 1 : 0)
                    .animation(.easeOut(duration: 0.35), value: link.shown)
                if link.fetching { FetchingMark(name: game.displayName).id(game.item) }
            }
        } else {
            FlatStage(game: game, link: link, active: scenePhase == .active)
        }
    }

    @ViewBuilder private var overlay: some View {
        if link.inspecting {
            InspectPanel(terms: game.item == .sandalwood ? game.strandMaterial.terms : game.item.collectionProfile.terms) { link.putBack() }
        } else if game.isQuiet {
            quiet
        } else {
            VStack(alignment: .leading, spacing: 0) {
                top
                Spacer(minLength: 0)
                bottom
            }
            .foregroundStyle(PatinaStyle.chalk)
            .background { StageScrim() }
        }
    }

    private var top: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                if game.soundscapeActive { SoundscapePill(game: game) }
                notice
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            Menu {
                if solid, !game.isWoodenFish {
                    Button { link.pickUp() } label: { Label("拿到眼前看", systemImage: "eye") }
                }
                Button { panel = .days } label: { Label("日子", systemImage: "calendar") }
                Button { share() } label: { Label("分享这一件", systemImage: "square.and.arrow.up") }
                if game.practiceAvailable {
                    Toggle(isOn: Binding(get: { game.practiceOn }, set: { _ in game.togglePractice() })) { Label("数一百零八颗", systemImage: "circle.dotted") }
                }
                Divider()
                Toggle(isOn: Binding(get: { !game.muted }, set: { game.muted = !$0 })) { Label("盘玩声音", systemImage: "speaker.wave.2") }
                Button { panel = .archive } label: { Label("存档与恢复", systemImage: "archivebox") }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Circle()).modifier(StageChip())
                    .environment(\.colorScheme, .dark)
            }
            .accessibilityLabel("更多")
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .animation(.easeOut(duration: 0.3), value: game.remark)
    }

    @ViewBuilder private var notice: some View {
        if let remark = game.remark {
            VStack(alignment: .leading, spacing: 3) {
                Text(remark.line).font(.headline)
                Text(remark.plain).font(.subheadline).opacity(0.88)
            }
            .fixedSize(horizontal: false, vertical: true)
            .shadow(color: .black.opacity(0.6), radius: 5, y: 1)
            .contentShape(Rectangle())
            .onTapGesture { game.dismissRemark() }
            .transition(.opacity)
            .accessibilityElement(children: .combine)
        } else if game.shouldShowOnboarding {
            Label(hint.text, systemImage: hint.symbol).font(.headline).shadow(color: .black.opacity(0.6), radius: 5, y: 1).transition(.opacity)
        } else if !game.soundscapeActive {
            SeasonLine().transition(.opacity)
        }
    }

    private var bottom: some View {
        VStack(alignment: .leading, spacing: 18) {
            if game.isWoodenFish { AutoKnockBar(game: game) }
            if game.item == .sandalwood { BeadSwatches(game: game) }
            VStack(alignment: .leading, spacing: 3) {
                Text(game.displayName).font(.title.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.75)
                Text(tenure).font(.subheadline).monospacedDigit().foregroundStyle(PatinaStyle.chalk.opacity(0.84))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 24).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                step(value.translation.width < 0 ? 1 : -1)
            })
            .accessibilityElement(children: .combine)
            .accessibilityAdjustableAction { direction in step(direction == .increment ? 1 : -1) }
            if typeSize.isAccessibilitySize {
                HStack(spacing: 10) { doors }.labelStyle(.iconOnly)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { doors }
                    HStack(spacing: 10) { doors }.labelStyle(.iconOnly)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    @ViewBuilder private var doors: some View {
        Button { setDesk(true) } label: { Label("案头", systemImage: "square.grid.2x2") }.buttonStyle(StageButtonStyle())
        Button { panel = .thenNow } label: { Label("今昔", systemImage: "square.split.2x1") }.buttonStyle(StageButtonStyle())
        Button { panel = .sound } label: { Label("声音", systemImage: "waveform") }.buttonStyle(StageButtonStyle())
    }

    private var tenure: String {
        let day = "上手第 \(game.days(with: game.item)) 天"
        return game.isWoodenFish ? "\(day) · 敲了 \(game.woodenFishMeritCount.formatted()) 槌" : "\(day) · \(game.level.name)"
    }

    private var hint: (text: String, symbol: String) {
        if game.isWoodenFish { return ("点一下木鱼", "hand.tap") }
        switch game.item {
        case .walnut: return ("按住核桃，画着圈推", "arrow.triangle.2.circlepath")
        case .hulu: return ("按住葫芦，上下推着转", "arrow.up.and.down")
        default: return ("按住珠子，顺着绳推", "arrow.up.and.down")
        }
    }

    private var quiet: some View {
        VStack(spacing: 6) {
            Text(game.quietSession.running ? game.quietRemaining : "自在慢盘").font(.title2.weight(.semibold)).monospacedDigit()
                .accessibilityLabel(game.quietSession.running ? "静心还剩 \(game.quietRemaining)" : "自在慢盘")
            Spacer()
            Button("结束静心") { endingQuiet = true }.buttonStyle(StageButtonStyle())
        }
        .foregroundStyle(PatinaStyle.chalk)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }

    private func step(_ shift: Int) {
        let all = Item.allCases
        guard let index = all.firstIndex(of: game.item) else { return }
        game.select(all[(index + shift + all.count) % all.count])
    }

    private func setDesk(_ open: Bool) {
        withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.35)) { deskOpen = open }
    }

    private func settle(_ touching: Bool) {
        settling?.cancel()
        if touching {
            withAnimation(.easeOut(duration: 0.18)) { showing = false }
        } else {
            settling = Task {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.5)) { showing = true }
            }
        }
    }

    private func follow(_ phase: ScenePhase) {
        switch phase {
        case .background:
            game.tickQuiet(active: false)
            game.enterBackground()
            album.trim()
        case .inactive:
            game.tickQuiet(active: false)
            game.cancelSandalwoodDrag()
        default:
            game.refreshDailyCare()
            game.resumeSound()
            link.retry()
        }
    }

    private func share() {
        guard !preparingShare else { return }
        preparingShare = true
        Task {
            defer { preparingShare = false }
            let picture = await album.picture(game.item, game.strandMaterial, patina: game.patina, size: ShareCard.pictureSize) ?? ShareCard.sceneImage(draw: game.drawScene)
            guard let picture, let image = ShareCard.image(name: game.displayName, tenure: tenure, picture: picture) else {
                game.presentShareUnavailable()
                return
            }
            sharePayload = SharePayload(image: image)
        }
    }
}

private struct GameAlerts: ViewModifier {
    @ObservedObject var game: GameState
    @Binding var endingQuiet: Bool
    let quietPanel: Bool
    let openArchive: () -> Void

    func body(content: Content) -> some View {
        content
            .alert("在 iCloud 找到盘玩记录", isPresented: Binding(
                get: { !game.cloudRestoreOffers.isEmpty },
                set: { if !$0 && !game.cloudRestoreOffers.isEmpty { game.declineCloudRestore() } }
            )) {
                if game.cloudRestoreOffers.count == 1, let entry = game.cloudRestoreOffers.first {
                    Button("恢复") {
                        do { try game.restoreCloudBackup(entry.archive) }
                        catch {
                            if game.storageError == nil { game.storageError = "iCloud 备份未能恢复。\(error.localizedDescription)" }
                        }
                    }
                } else {
                    Button("查看备份") {
                        game.declineCloudRestore()
                        openArchive()
                    }
                }
                Button("稍后", role: .cancel) { game.declineCloudRestore() }
            } message: {
                Text("可恢复圈数、名字、上手日子、日历和设置。本机留影会保留，也可以稍后从右上角“更多 → 存档与恢复”查看。")
            }
            .alert("三分钟到了", isPresented: $game.quietFinished) {
                Button("继续盘") {}
                Button("回到桌上") { game.endQuiet() }
            }
            .alert("结束静心？", isPresented: $endingQuiet) {
                Button("继续", role: .cancel) {}
                Button("结束") { game.endQuiet() }
            } message: { Text("刚才盘的都记下了。") }
            .alert("保存提示", isPresented: Binding(get: { game.storageError != nil && !quietPanel }, set: { if !$0 { game.storageError = nil } })) {
                Button("知道了") { game.storageError = nil }
            } message: { Text(game.storageError ?? "") }
    }
}

struct InspectPanel: View {
    let terms: [CollectionTerm]
    let putBack: () -> Void
    @State private var picked = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            if terms.indices.contains(picked) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(terms[picked].word).font(.title2.weight(.semibold))
                    Text(terms[picked].plain).font(.body).foregroundStyle(PatinaStyle.chalk.opacity(0.88))
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(terms.indices, id: \.self) { index in
                        Button(terms[index].word) { picked = index }
                            .buttonStyle(StageButtonStyle(selected: index == picked))
                            .accessibilityAddTraits(index == picked ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .padding(.horizontal, -20)
            Button { putBack() } label: { Label("放回去", systemImage: "arrow.down.to.line") }.buttonStyle(StageButtonStyle())
        }
        .foregroundStyle(PatinaStyle.chalk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .background { StageScrim() }
    }
}

struct FetchingMark: View {
    let name: String
    @State private var late = false

    var body: some View {
        ProgressView().tint(PatinaStyle.chalk).opacity(late ? 1 : 0)
            .accessibilityLabel("正在取出\(name)")
            .task {
                try? await Task.sleep(for: .milliseconds(600))
                late = true
            }
    }
}

struct StageScrim: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let start = typeSize.isAccessibilitySize ? 0.34 : 0.56
        LinearGradient(stops: [.init(color: .clear, location: start), .init(color: .black.opacity(typeSize.isAccessibilitySize ? 0.48 : 0.34), location: start + 0.20), .init(color: .black.opacity(0.62), location: 1)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

struct BeadTally: View {
    @ObservedObject var game: GameState

    var body: some View {
        VStack(spacing: 0) {
            Text("\(game.malaPosition)").font(.system(.largeTitle, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
            Text("第 \(game.malaRound) 串").font(.footnote)
        }
        .foregroundStyle(PatinaStyle.chalk.opacity(0.9))
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
        .animation(.snappy(duration: 0.18), value: game.malaPosition)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(game.malaRound) 串，第 \(game.malaPosition) 颗")
    }
}

struct BeadSwatches: View {
    @ObservedObject var game: GameState

    var body: some View {
        HStack(spacing: 6) {
            ForEach(BeadMaterial.allCases) { material in
                let wearing = game.strandMaterial == material
                Button { game.selectMaterial(material) } label: {
                    Image("Swatch\(material.rawValue.capitalized)").resizable().scaledToFit()
                        .frame(width: 30, height: 30)
                        .padding(4)
                        .overlay { Circle().stroke(PatinaStyle.chalk.opacity(wearing ? 0.95 : 0), lineWidth: 2) }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("换成\(material.title)")
                .accessibilityAddTraits(wearing ? .isSelected : [])
            }
            if game.displayName != game.plainName {
                Text(game.plainName).font(.subheadline).foregroundStyle(PatinaStyle.chalk.opacity(0.84)).padding(.leading, 4)
            }
        }
        .padding(.leading, -7)
    }
}

struct FlatStage: View {
    @ObservedObject var game: GameState
    let link: StageLink
    let active: Bool
    @GestureState private var tracking = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                PatinaStyle.cloth
                if let cloth = UIImage(named: "cloth-color") { Image(uiImage: cloth).resizable().scaledToFill().frame(width: proxy.size.width, height: proxy.size.height).clipped().opacity(0.55) }
                RadialGradient(colors: [PatinaStyle.chalk.opacity(0.22), .clear], center: UnitPoint(x: 0.4, y: 0.42), startRadius: 10, endRadius: proxy.size.width)
                FlatScene(game: game, seed: game.sceneFrame, paused: !game.shouldAnimate).allowsHitTesting(false)
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: proxy.size.width * 0.86, height: proxy.size.height * 0.52)
                    .position(x: proxy.size.width / 2, y: proxy.size.height * 0.5)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: game.usesSandalwoodRoll ? .named("flat-stage") : .local)
                            .updating($tracking) { _, tracking, _ in tracking = true }
                            .onChanged {
                                guard active, !game.isWoodenFish else { return }
                                if !link.touching, hypot($0.translation.width, $0.translation.height) > 6 { link.touching = true }
                                game.dragChanged($0, size: proxy.size)
                            }
                            .onEnded { if active, !game.isWoodenFish { game.dragEnded(at: $0.time) } }
                    )
                    .simultaneousGesture(TapGesture().onEnded { if game.isWoodenFish { game.hitWoodenFish() } })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(game.interactionLabel)
                    .accessibilityValue("上手第 \(game.days(with: game.item)) 天")
                    .accessibilityAction(named: game.interactionActionLabel) { game.performPrimaryAction() }
            }
            .coordinateSpace(name: "flat-stage")
        }
        .onChange(of: tracking) { _, tracking in
            guard !tracking else { return }
            link.touching = false
            game.sandalwoodGestureDidReset()
        }
    }
}

private struct FlatScene: View {
    let game: GameState
    let seed: GameSceneFrame
    let paused: Bool
    @State private var frame: GameSceneFrame

    init(game: GameState, seed: GameSceneFrame, paused: Bool) {
        self.game = game
        self.seed = seed
        self.paused = paused
        _frame = State(initialValue: seed)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: paused)) { tick in
            Canvas { context, size in frame.drawScene(in: context, size: size) }
                .onAppear { frame = game.consumeFrame(tick.date) }
                .onChange(of: tick.date) { _, date in frame = game.consumeFrame(date) }
        }
        .onChange(of: seed) { _, next in frame = next }
    }
}
