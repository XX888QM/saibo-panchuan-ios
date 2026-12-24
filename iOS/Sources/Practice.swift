import Foundation

enum BeadMaterial: String, CaseIterable, Identifiable {
    case sandalwood, amber, agarwood, turquoise

    var id: String { rawValue }
    var title: String {
        switch self {
        case .sandalwood: "小叶紫檀"
        case .amber: "蜜蜡"
        case .agarwood: "沉香"
        case .turquoise: "绿松石"
        }
    }
    var note: String {
        switch self {
        case .sandalwood: "紫红底子，细密牛毛纹"
        case .amber: "黄得厚实，不透光，摸着温"
        case .agarwood: "褐底带油线，越盘越润"
        case .turquoise: "天青带铁线，素净耐看"
        }
    }
}

struct StrandCircles: Equatable {
    private(set) var counts: [String: Double]

    init(_ saved: [String: Double]?, total: Double) {
        counts = Dictionary(uniqueKeysWithValues: BeadMaterial.allCases.map { ($0.rawValue, saved?[$0.rawValue] ?? total) })
    }

    subscript(material: BeadMaterial) -> Double { counts[material.rawValue] ?? 0 }

    mutating func add(_ circles: Double, to material: BeadMaterial) {
        counts[material.rawValue, default: 0] += circles
    }
}

enum Practice {
    static let beadsPerMala = 108
}
