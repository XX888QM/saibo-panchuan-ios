import SwiftUI

struct DeskView: View {
    @ObservedObject var game: GameState
    @ObservedObject var album: StageAlbum
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @State private var room = CGSize.zero

    private var patina: [Item: Double] {
        Dictionary(uniqueKeysWithValues: Item.allCases.map { ($0, game.patina(of: $0)) })
    }

    var body: some View {
        ZStack {
            PatinaStyle.cloth.ignoresSafeArea()
            if let desk = album.desk, !typeSize.isAccessibilitySize {
                GeometryReader { proxy in
                    let frame = Self.fit(desk.image.size, in: proxy.size)
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: desk.image).resizable().frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY).accessibilityHidden(true)
                        ForEach(Item.allCases) { item in
                            if let place = desk.places[item] { spot(item, Self.map(place, onto: frame)) }
                        }
                    }
                }
                .ignoresSafeArea()
                .transition(.opacity)
            } else if album.deskFailed || typeSize.isAccessibilitySize {
                list
            } else {
                ProgressView().tint(PatinaStyle.chalk).accessibilityLabel("正在摆桌子")
            }
            VStack {
                HStack {
                    Text("案头").font(.title2.weight(.semibold)).foregroundStyle(PatinaStyle.chalk).shadow(color: .black.opacity(0.4), radius: 6, y: 1)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(PatinaStyle.chalk).frame(width: 44, height: 44).contentShape(Circle()).modifier(StageChip())
                            .environment(\.colorScheme, .dark)
                    }
                    .accessibilityLabel("收起案头")
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                Spacer()
            }
        }
        .animation(.easeOut(duration: 0.4), value: album.desk?.image)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .task(id: "\(scheme)\(phase)\(room.width)") {
            guard phase == .active, room.width > 0 else { return }
            album.arrangeDesk(patina, material: game.strandMaterial, night: scheme == .dark, room: room)
        }
        .background { GeometryReader { proxy in Color.clear.onAppear { room = proxy.size } }.ignoresSafeArea() }
    }

    private func spot(_ item: Item, _ frame: CGRect) -> some View {
        Button { pick(item) } label: {
            Color.clear.contentShape(Rectangle())
                .overlay(alignment: .bottom) {
                    VStack(spacing: 1) {
                        Text(game.name(of: item)).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(item == game.item ? "在手里" : "第 \(game.days(with: item)) 天").font(.caption).monospacedDigit()
                    }
                    .foregroundStyle(PatinaStyle.chalk)
                    .shadow(color: .black.opacity(0.75), radius: 4, y: 1)
                    .frame(width: 150)
                    .offset(y: 38)
                }
        }
        .buttonStyle(.plain)
        .frame(width: frame.width, height: frame.height)
        .position(x: frame.midX, y: frame.midY)
        .accessibilityLabel("\(game.name(of: item))，\(item == game.item ? "在手里" : "上手第 \(game.days(with: item)) 天")")
        .accessibilityHint("拿起来盘")
    }

    private var list: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 150), spacing: 14)], spacing: 22) {
                ForEach(Item.allCases) { item in
                    Button { pick(item) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            KeepsakePortrait(item: item, material: game.strandMaterial, blend: game.patina(of: item)).clipShape(RoundedRectangle(cornerRadius: 16))
                            Text(game.name(of: item)).font(.headline)
                            Text(item == game.item ? "在手里" : "第 \(game.days(with: item)) 天").font(.subheadline).foregroundStyle(PatinaStyle.chalk.opacity(0.84))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("拿起来盘")
                }
            }
            .foregroundStyle(PatinaStyle.chalk)
            .padding(20)
            .padding(.top, 56)
        }
    }

    private func pick(_ item: Item) {
        if item != game.item { game.select(item) }
        close()
    }

    static func fit(_ image: CGSize, in view: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0 else { return CGRect(origin: .zero, size: view) }
        let scale = max(view.width / image.width, view.height / image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: (view.width - size.width) / 2, y: (view.height - size.height) / 2, width: size.width, height: size.height)
    }

    static func map(_ place: CGRect, onto frame: CGRect) -> CGRect {
        CGRect(x: frame.minX + place.minX * frame.width, y: frame.minY + place.minY * frame.height, width: place.width * frame.width, height: place.height * frame.height)
    }
}
