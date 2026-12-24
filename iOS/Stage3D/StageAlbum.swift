import SwiftUI
import UIKit

@MainActor final class StageAlbum: ObservableObject {
    static let shared = StageAlbum()
    static let edition = 1

    struct Desk: Codable {
        let key: String
        let places: [String: CGRect]
    }

    private struct DeskPlan {
        let key: String
        let patina: [Item: Double]
        let material: BeadMaterial
        let night: Bool
        let size: CGSize
    }

    @Published private(set) var desk: (image: UIImage, places: [Item: CGRect])?
    @Published private(set) var deskFailed = false
    private var pictures: [String: UIImage] = [:]
    private var deskKey = ""
    private var deskPlan: DeskPlan?
    private var deskTask: Task<Void, Never>?
    var hold: () -> Bool = { false }
    private var studioBox: Any?

    @available(iOS 18, *) private var studio: StageStudio {
        if let studio = studioBox as? StageStudio { return studio }
        let studio = StageStudio()
        studioBox = studio
        return studio
    }

    func picture(_ item: Item, _ material: BeadMaterial, patina: Double, size: CGSize) async -> UIImage? {
        guard #available(iOS 18, *) else { return nil }
        let key = "\(Self.edition)-\(item.rawValue)-\(material.rawValue)-\(Int((patina * 200).rounded()))-\(Int(size.width))x\(Int(size.height))"
        if let known = pictures[key] { return known }
        guard let image = try? await studio.portrait(StageSubject(item, material), patina: patina, size: size) else { return nil }
        let picture = UIImage(cgImage: image)
        if pictures.count > 12 { pictures.removeAll() }
        pictures[key] = picture
        return picture
    }

    func keepsake(_ item: Item, _ material: BeadMaterial, patina: Double) async -> Data? {
        await picture(item, material, patina: patina, size: CGSize(width: 300, height: 300))?.pngData()
    }

    func arrangeDesk(_ patina: [Item: Double], material: BeadMaterial, night: Bool, room: CGSize) {
        guard #available(iOS 18, *) else { deskFailed = true; return }
        let size = CGSize(width: 1080, height: (1080 * room.height / max(1, room.width)).rounded())
        let marks = Item.allCases.map { "\($0.rawValue)\(Int(((patina[$0] ?? 0) * 40).rounded()))" }.joined(separator: "-")
        let key = "\(Self.edition)-\(marks)-\(material.rawValue)-\(night)-\(Int(size.height))"
        if desk == nil { openSavedDesk() }
        guard key != deskKey else { return }
        deskPlan = DeskPlan(key: key, patina: patina, material: material, night: night, size: size)
        guard deskTask == nil else { return }
        deskTask = Task {
            while let plan = deskPlan {
                deskPlan = nil
                await draw(plan)
            }
            deskTask = nil
        }
    }

    @available(iOS 18, *) private func draw(_ plan: DeskPlan) async {
        studio.hold = hold
        guard let made = try? await studio.desk(plan.patina, material: plan.material, size: plan.size, night: plan.night) else {
            deskFailed = desk == nil && UIApplication.shared.applicationState == .active
            return
        }
        deskFailed = false
        deskKey = plan.key
        desk = (made.image, made.places)
        guard let folder = Self.folder, let data = made.image.jpegData(compressionQuality: 0.88),
              let card = try? JSONEncoder().encode(Desk(key: plan.key, places: Dictionary(uniqueKeysWithValues: made.places.map { ($0.key.rawValue, $0.value) }))) else { return }
        try? data.write(to: folder.appending(path: "desk.jpg"), options: .atomic)
        try? card.write(to: folder.appending(path: "desk.json"), options: .atomic)
    }

    func trim() {
        pictures.removeAll()
        if #available(iOS 18, *) { (studioBox as? StageStudio)?.dismiss() }
    }

    private func openSavedDesk() {
        guard let folder = Self.folder, let card = try? Data(contentsOf: folder.appending(path: "desk.json")), let saved = try? JSONDecoder().decode(Desk.self, from: card),
              saved.key.hasPrefix("\(Self.edition)-"), let image = UIImage(contentsOfFile: folder.appending(path: "desk.jpg").path) else { return }
        deskKey = saved.key
        desk = (image, Dictionary(uniqueKeysWithValues: saved.places.compactMap { name, place in Item(rawValue: name).map { ($0, place) } }))
    }

    private static var folder: URL? {
        guard let root = try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        let folder = root.appending(path: "stage", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
