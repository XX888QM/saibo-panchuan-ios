import SwiftUI
import UniformTypeIdentifiers

struct KeepsakePortrait: View {
    let item: Item
    var material = BeadMaterial.sandalwood
    let blend: Double

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit).overlay {
        GeometryReader { geometry in
        ZStack {
            PatinaStyle.cloth
            Group {
                if item == .walnut {
                    HStack(spacing: -geometry.size.width * 0.04) {
                        Image("WalnutLionheadA").resizable().scaledToFit()
                        Image("WalnutLionheadB").resizable().scaledToFit()
                    }
                    .padding(geometry.size.width * 0.117)
                } else if item == .sandalwood, material != .sandalwood {
                    ForEach(0..<12) { index in
                        let turn = Double(index) / 12 * 2 * .pi
                        Image("Swatch\(material.rawValue.capitalized)").resizable().scaledToFit()
                            .rotationEffect(.degrees(Double(index) * 137))
                            .frame(width: geometry.size.width * 0.165)
                            .offset(x: sin(turn) * geometry.size.width * 0.31, y: cos(turn) * geometry.size.width * 0.31)
                    }
                } else {
                    Image(item.isWoodenFish ? "WoodenFishBody" : item.assetName)
                        .resizable().scaledToFit().padding(geometry.size.width * (item == .sandalwood ? 0.14 : 0.12))
                }
            }
            .colorMultiply(item == .sandalwood && material != .sandalwood ? .white : item.patinaTint(blend: blend))
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title)成色")
    }
}

struct ThenNowView: View {
    @ObservedObject var game: GameState
    @ObservedObject var album: StageAlbum
    @State private var before: UIImage?
    @State private var after: UIImage?
    @State private var split = 0.5
    @State private var name = ""
    @State private var share: SharePayload?
    @State private var sharing = false
    @FocusState private var naming: Bool
    @Environment(\.scenePhase) private var phase

    private var book: Keepsake? { game.currentKeepsake }
    private var start: Double { min(game.patina, PatinaRules.blend(at: Double(book?.photos.first?.count ?? 0))) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 14) {
                    comparison
                    HStack {
                        Text("刚上手").accessibilityHidden(true)
                        Spacer()
                        Text("第 \(game.days(with: game.item)) 天").monospacedDigit().accessibilityHidden(true)
                    }
                    .font(.subheadline).foregroundStyle(PatinaStyle.secondary)
                    Text(game.isWoodenFish ? "敲得多了，木色会慢慢转深。真木鱼要敲好些年，这里的时间是压缩过的。" : "同一个角度，同一束日光。真东西要盘几年，这里的时间是压缩过的。")
                        .font(.footnote).foregroundStyle(PatinaStyle.secondary)
                    Button(action: shareComparison) {
                        Label(sharing || before == nil || after == nil ? "正在出图" : "分享这张对比", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PatinaButtonStyle(filled: true))
                    .disabled(before == nil || after == nil || sharing)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("给它起个名字").font(.headline)
                    TextField(game.plainName, text: $name)
                        .padding(14)
                        .background(PatinaStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                        .focused($naming)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .onChange(of: naming) { _, on in if !on { save() } }
                        .accessibilityIdentifier("keepsake-name")
                    Text("最多 20 个字，不填就用原名。").font(.footnote).foregroundStyle(PatinaStyle.secondary)
                }
                facts
                if let photos = book?.photos, !photos.isEmpty { gallery(photos) }
            }
            .padding(20)
            .foregroundStyle(PatinaStyle.ink)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { PaperBackground() }
        .navigationTitle("今昔")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            game.ensureKeepsake()
            name = book?.name ?? ""
        }
        .task(id: phase) { if phase == .active, after == nil || before == nil { await develop() } }
        .sheet(item: $share) { ShareSheet(image: $0.image) }
        .alert("留影提示", isPresented: Binding(get: { game.storageError != nil }, set: { if !$0 { game.storageError = nil } })) {
            Button("知道了") { game.storageError = nil }
        } message: { Text(game.storageError ?? "") }
    }

    private var comparison: some View {
        GeometryReader { proxy in
            ZStack {
                picture(after, blend: game.patina)
                picture(before, blend: start).mask(alignment: .leading) { Rectangle().frame(width: proxy.size.width * split) }
                Rectangle().fill(PatinaStyle.chalk).frame(width: 2).position(x: proxy.size.width * split, y: proxy.size.height / 2)
                    .shadow(color: .black.opacity(0.4), radius: 3, x: 0, y: 1)
                Image(systemName: "arrow.left.and.right").font(.subheadline.weight(.semibold)).foregroundStyle(PatinaStyle.ink)
                    .environment(\.colorScheme, .light)
                    .frame(width: 44, height: 44).background(PatinaStyle.chalk, in: Circle())
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    .position(x: min(proxy.size.width - 26, max(26, proxy.size.width * split)), y: proxy.size.height * 0.86)
                Color.clear.contentShape(Rectangle()).frame(width: 72)
                    .position(x: proxy.size.width * split, y: proxy.size.height / 2)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("comparison")).onChanged { split = min(1, max(0, $0.location.x / proxy.size.width)) })
            }
            .coordinateSpace(name: "comparison")
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { spot in withAnimation(.easeOut(duration: 0.25)) { split = min(1, max(0, spot.x / proxy.size.width)) } }
        }
        .aspectRatio(ShareCard.pictureSize.width / ShareCard.pictureSize.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("左边是刚上手的样子，右边是现在的样子")
        .accessibilityValue("分界在 \(Int(split * 100))%")
        .accessibilityAdjustableAction { split = min(1, max(0, split + ($0 == .increment ? 0.1 : -0.1))) }
    }

    @ViewBuilder private func picture(_ image: UIImage?, blend: Double) -> some View {
        if let image { Image(uiImage: image).resizable().scaledToFill() } else { PatinaStyle.cloth.overlay { ProgressView().tint(PatinaStyle.chalk) } }
    }

    private var facts: some View {
        let profile = game.item.profile(game.strandMaterial)
        return VStack(alignment: .leading, spacing: 14) {
            Text(profile.category).font(.headline)
            fact("现在", game.isWoodenFish ? "敲了 \(game.woodenFishMeritCount.formatted()) 槌" : "\(game.level.name)，盘了 \(game.totalCount.formatted()) \(game.item.countUnit)")
            if !game.isWoodenFish { fact("上手时长", game.formattedActivePlayTime) }
            fact("怎么盘", profile.practice)
            fact("怎么变", profile.colorJourney)
            fact("怎么看", profile.careNote)
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.subheadline).foregroundStyle(PatinaStyle.secondary)
            Text(value).font(.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func gallery(_ photos: [KeepsakePhoto]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("留影").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], alignment: .leading, spacing: 18) {
                ForEach(photos.reversed()) { memory in
                    VStack(alignment: .leading, spacing: 4) {
                        Group {
                            if let image = UIImage(data: memory.png) { Image(uiImage: image).resizable().scaledToFit() }
                            else { PatinaStyle.surface.overlay { Text("照片暂不可用").font(.caption) } }
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(memory.caption).font(.subheadline.weight(.medium)).lineLimit(2)
                        Text(memory.date.formatted(date: .numeric, time: .omitted)).font(.caption).foregroundStyle(PatinaStyle.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func save() {
        guard name != book?.name ?? "" else { return }
        game.renameKeepsake(name)
        name = game.currentKeepsake?.name ?? name
    }

    private func develop() async {
        after = await album.picture(game.item, game.strandMaterial, patina: game.patina, size: ShareCard.pictureSize)
        before = await album.picture(game.item, game.strandMaterial, patina: start, size: ShareCard.pictureSize)
        guard phase == .active, !Task.isCancelled else { return }
        if after == nil { after = flat(game.patina) }
        if before == nil { before = flat(start) }
    }

    private func flat(_ blend: Double) -> UIImage? {
        let renderer = ImageRenderer(content: KeepsakePortrait(item: game.item, material: game.strandMaterial, blend: blend).frame(width: 600, height: 600).frame(width: 540, height: 600).clipped())
        renderer.scale = 2
        return renderer.uiImage
    }

    private func shareComparison() {
        guard let before, let after else { return }
        sharing = true
        defer { sharing = false }
        guard let image = ShareCard.comparison(name: game.displayName, days: game.days(with: game.item), before: before, after: after) else {
            game.storageError = "对比图没出来，请再试一次。"
            return
        }
        share = SharePayload(image: image)
    }
}

struct ArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw ArchiveError.invalid }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct ArchiveTransferView: View {
    @ObservedObject var game: GameState
    @State private var document = ArchiveDocument()
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: ArchiveRestore?
    @State private var cloudEntries: [CloudBackup.Entry] = []
    @State private var deletingBackup: CloudBackup.Entry?
    @State private var confirming = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Text("圈数、名字和留影都在里面。文件存在您选的位置，换手机时导入就能接着盘。")
                Button("导出当前存档") {
                    do { document = ArchiveDocument(data: try game.archive().encoded()); exporting = true }
                    catch { message = error.localizedDescription }
                }
                Button("导入存档") { importing = true }
            } header: { Text("存档与恢复") }
            .listRowBackground(PatinaStyle.surface)
            Section {
                if game.cloudBackupNeedsSpace {
                    Text("iCloud 备份空间已满。可以左划删除一份不用的备份，然后继续自动备份。")
                        .foregroundStyle(PatinaStyle.secondary)
                }
                if cloudEntries.isEmpty { Text("暂未找到 iCloud 备份。").foregroundStyle(PatinaStyle.secondary) }
                ForEach(cloudEntries) { entry in
                    let strikes = entry.archive.totals["woodenFish"] ?? 0
                    let circles = entry.archive.totals.values.reduce(0, +) - strikes
                    let days = entry.archive.journal?.days.count ?? 0
                    Button {
                        pending = ArchiveRestore(entry.archive, scope: .progressOnly)
                        confirming = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.archive.exportedAt.formatted(date: .abbreviated, time: .standard))
                            Text("\(Int(circles)) 圈 · \(Int(strikes)) 槌 · \(days) 天记录")
                                .font(.footnote)
                                .foregroundStyle(PatinaStyle.secondary)
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button("删除备份", systemImage: "trash", role: .destructive) { deletingBackup = entry }
                    }
                }
                Button("刷新 iCloud 备份") { cloudEntries = game.availableCloudBackups() }
            } header: { Text("iCloud 备份") } footer: {
                Text("各设备的备份分开保存。恢复 iCloud 进度会保留本机的留影。向左滑可管理备份。")
            }
            .listRowBackground(PatinaStyle.surface)
            Section {
                Text("完整存档会恢复进度和留影。iCloud 恢复前进度也可以单独导出。")
                Button("导出上次完整恢复前的备份") { exportRecovery(.full) }
                Button("导出上次 iCloud 恢复前进度") { exportRecovery(.progressOnly) }
            } header: { Text("恢复保护") }
            .listRowBackground(PatinaStyle.surface)
            Section {
                Text("无需注册。启用 iCloud 后，盘玩记录和设置会备份到您的 Apple 账户。导出的文件请收好；删掉 App，本机的记录也会一起删掉。")
                Link("隐私政策", destination: URL(string: "https://gist.github.com/XX888QM/ecb8f1cc0d05200f363c0facdfed1432")!)
                Link("技术支持与音频许可", destination: URL(string: "https://gist.github.com/XX888QM/416d29ad6ce959f9e908bdebf16ec6bd")!)
            }
            .listRowBackground(PatinaStyle.surface)
        }
        .foregroundStyle(PatinaStyle.ink)
        .navigationTitle("存档与恢复")
        .scrollContentBackground(.hidden)
        .background { PaperBackground() }
        .tint(PatinaStyle.accent)
        .onAppear { cloudEntries = game.availableCloudBackups() }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)) { _ in
            cloudEntries = game.availableCloudBackups()
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "赛博盘串存档") { result in
            switch result {
            case .success: message = "存档已导出。"
            case .failure(let error): message = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= PanArchive.maximumBytes else { throw ArchiveError.tooLarge }
                let data = try KeepsakeStore.readLimited(url)
                pending = try ArchiveRestore.decode(data)
                confirming = true
            } catch { message = error.localizedDescription }
        }
        .alert("用这份存档恢复？", isPresented: $confirming) {
            Button("取消", role: .cancel) { pending = nil }
            Button("备份并恢复", role: .destructive) {
                guard let pending else { return }
                do {
                    try game.restore(pending)
                    message = "恢复成功。原进度已备份，可在本页导出。"
                } catch { message = "恢复未完成：\(error.localizedDescription)" }
                self.pending = nil
            }
        } message: {
            if pending?.scope == .progressOnly {
                Text("将恢复圈数、名字、上手日子、日历和设置。本机的留影会保留。")
            } else {
                Text("存档包含 \(pending?.archive.keepsakes.count ?? 0) 件文玩的留影，将替换当前所有进度。导出时间：\(pending?.archive.exportedAt.formatted(date: .abbreviated, time: .shortened) ?? "")。")
            }
        }
        .alert("删除这份 iCloud 备份？", isPresented: Binding(
            get: { deletingBackup != nil },
            set: { if !$0 { deletingBackup = nil } }
        ), presenting: deletingBackup) { entry in
            Button("取消", role: .cancel) {}
            Button("删除备份", role: .destructive) {
                switch game.removeCloudBackup(entry) {
                case .removed: break
                case .changed: message = "这份 iCloud 备份已更新，请重新选择。"
                case .unavailable: message = "暂时无法删除这份备份，请刷新后重试。"
                }
                cloudEntries = game.availableCloudBackups()
            }
        } message: { _ in
            Text("这会删除这份备份及它在其他设备上的同步更新。本机的进度和留影会保留。")
        }
        .alert("存档提示", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("知道了") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func exportRecovery(_ scope: ArchiveRestore.Scope) {
        do {
            let directory = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            let file = directory.appendingPathComponent(scope.recoveryFilename)
            guard FileManager.default.fileExists(atPath: file.path) else { message = "还没有这种恢复前备份。"; return }
            document = ArchiveDocument(data: try KeepsakeStore.readLimited(file)); exporting = true
        } catch { message = error.localizedDescription }
    }
}
