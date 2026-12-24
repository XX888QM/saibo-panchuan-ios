import RealityKit
import UIKit
import simd

struct StageSubject: Hashable, Sendable {
    let item: Item
    let material: BeadMaterial

    init(_ item: Item, _ material: BeadMaterial = .sandalwood) {
        self.item = item
        self.material = item == .sandalwood ? material : .sandalwood
    }

    var recipe: String {
        switch item {
        case .walnut: "walnut"
        case .sandalwood: material.rawValue
        case .woodenFish: "fish"
        case .olivePit: "olive"
        case .bodhi: "bodhi"
        case .vajra: "vajra"
        case .hulu: "gourd"
        }
    }
}

struct StageLens {
    static let reach = 2.62
    static let tall = 0.4615
    var look = SIMD3<Double>(0, 0.35, -0.45)
    var eye = SIMD3<Double>(0, 10.55, 8.05)
    var halfWidth = StageLens.reach
    var aspect: Double
    var sway = SIMD2<Double>.zero

    var position: SIMD3<Double> {
        let turned = simd_quatd(angle: sway.x, axis: [0, 1, 0]) * simd_quatd(angle: sway.y, axis: [1, 0, 0])
        return look + turned.act(eye - look)
    }
    var verticalTangent: Double { halfWidth / simd_length(eye - look) / aspect }
    var fieldOfView: Float { Float(2 * atan(verticalTangent) * 180 / .pi) }
    var forward: SIMD3<Double> { simd_normalize(look - position) }
    var right: SIMD3<Double> { simd_normalize(simd_cross(forward, [0, 1, 0])) }
    var up: SIMD3<Double> { simd_cross(right, forward) }

    func ray(_ point: CGPoint, in size: CGSize) -> SIMD3<Double> {
        let x = (2 * point.x / size.width - 1) * verticalTangent * aspect
        let y = (1 - 2 * point.y / size.height) * verticalTangent
        return simd_normalize(forward + right * x + up * y)
    }

    func ground(_ point: CGPoint, in size: CGSize, height: Double) -> SIMD2<Double>? {
        let direction = ray(point, in: size)
        guard direction.y < -0.05 else { return nil }
        let hit = position + direction * ((height - position.y) / direction.y)
        return [hit.x, hit.z]
    }

    func screen(_ world: SIMD3<Double>) -> CGPoint {
        let offset = world - position, depth = max(0.01, simd_dot(offset, forward))
        return CGPoint(x: 0.5 + simd_dot(offset, right) / depth / verticalTangent / aspect / 2, y: 0.5 - simd_dot(offset, up) / depth / verticalTangent / 2)
    }
}

@available(iOS 18, *)
@MainActor final class StageRoom {
    static let ink = CGColor(red: 0.17, green: 0.20, blue: 0.19, alpha: 1)
    let root = Entity()
    let camera = PerspectiveCamera()
    let environment: EnvironmentResource
    let window = Entity()
    private let sun = DirectionalLight()
    private let bounce = DirectionalLight()
    private let nest: ModelEntity
    private let flat: ModelEntity
    private var shades: [ModelEntity] = []
    private var dusks: [ModelEntity] = []
    private let layers = ModelSortGroup(depthPass: nil)
    private var spots: [ModelEntity] = []
    private let dark: UnlitMaterial
    private(set) var daylight = 1.0

    init() async throws {
        environment = try await EnvironmentResource(equirectangular: StageAsset.image("window-light"))
        window.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 1.45))
        window.components[ImageBasedLightComponent.self]?.inheritsRotation = true
        root.addChild(window)

        var cloth = PhysicallyBasedMaterial()
        cloth.baseColor = .init(texture: .init(try await TextureResource(image: StageAsset.image("cloth-color"), options: .init(semantic: .color))))
        cloth.normal = .init(texture: .init(try await TextureResource(image: StageAsset.image("cloth-normal"), options: .init(semantic: .normal))))
        cloth.roughness = 1.0
        cloth.metallic = 0.0
        cloth.specular = 0.25
        let weave: (Double, Double) -> SIMD2<Float> = { [Float($0 / 3.4), Float($1 / 3.4)] }
        nest = ModelEntity(mesh: try Self.sheet(x: -13...13, z: -17...9, cells: 84, lift: 0, hollow: true, uv: weave), materials: [cloth])
        flat = ModelEntity(mesh: try Self.sheet(x: -13...13, z: -17...9, cells: 2, lift: 0, hollow: false, uv: weave), materials: [cloth])
        root.addChild(nest)
        root.addChild(flat)

        var shade = UnlitMaterial(applyPostProcessToneMap: false)
        shade.color = .init(texture: .init(try await TextureResource(image: StageAsset.image("window-shade"), options: .init(semantic: .color))))
        shade.blending = .transparent(opacity: 1.0)
        var night = UnlitMaterial(applyPostProcessToneMap: false)
        night.color = .init(texture: .init(try await TextureResource(image: Self.vignette(), options: .init(semantic: .color))))
        night.blending = .transparent(opacity: 1.0)
        dark = try await {
            var dark = UnlitMaterial(applyPostProcessToneMap: false)
            dark.color = .init(texture: .init(try await TextureResource(image: StageAsset.image("contact"), options: .init(semantic: .color))))
            dark.blending = .transparent(opacity: 1.0)
            return dark
        }()
        for hollow in [true, false] {
            let dusk = ModelEntity(mesh: try Self.sheet(x: -9...9, z: -14...9, cells: hollow ? 64 : 1, lift: 0.014, hollow: hollow) { [Float(($0 + 9) / 18), Float(1 - ($1 + 14) / 23)] }, materials: [night])
            dusk.components.set(ModelSortGroupComponent(group: layers, order: 1))
            dusks.append(dusk)
            root.addChild(dusk)
            let sheet = ModelEntity(mesh: try Self.sheet(x: -6...6, z: -13...7, cells: hollow ? 64 : 1, lift: 0.012, hollow: hollow) { [Float(($0 + 6) / 12), Float(1 - ($1 + 13) / 20)] }, materials: [shade])
            sheet.components.set(ModelSortGroupComponent(group: layers, order: 0))
            shades.append(sheet)
            root.addChild(sheet)
        }

        sun.shadow = .init(shadowProjection: .fixed(zNear: 0.1, zFar: 26, orthographicScale: 7), depthBias: 4)
        root.addChild(sun)
        root.addChild(bounce)
        root.addChild(camera)
        set(hollow: true)
        set(daylight: 1)
    }

    func widen() {
        sun.shadow = .init(shadowProjection: .fixed(zNear: 0.1, zFar: 34, orthographicScale: 11), depthBias: 4)
    }

    func set(hollow: Bool) {
        nest.isEnabled = hollow
        flat.isEnabled = !hollow
        shades[0].isEnabled = hollow
        shades[1].isEnabled = !hollow
        dusks[0].isEnabled = hollow
        dusks[1].isEnabled = !hollow
    }

    func set(daylight: Double) {
        self.daylight = daylight
        let d = Float(daylight), n = 1 - d
        sun.light.intensity = 5600 * d + 3000 * n
        sun.light.color = UIColor(red: 1, green: CGFloat(0.88 * d + 0.86 * n), blue: CGFloat(0.72 * d + 0.68 * n), alpha: 1)
        sun.look(at: .zero, from: [-7, 8.5, -5.5] * d + [-5.2, 10.5, -4.2] * n, relativeTo: nil)
        bounce.light.intensity = 700 * d + 160 * n
        bounce.light.color = UIColor(red: 0.90, green: 0.95, blue: 1, alpha: 1)
        bounce.look(at: .zero, from: [3, 8, 7], relativeTo: nil)
        window.components[ImageBasedLightComponent.self]?.intensityExponent = 1.45 * d - 0.1 * n
        for shade in shades { shade.components.set(OpacityComponent(opacity: d)) }
        for dusk in dusks { dusk.components.set(OpacityComponent(opacity: n)) }
    }

    var floorExponent: Float { Float(0.9 * daylight - 0.7 * (1 - daylight)) }

    func set(lens: StageLens) {
        camera.camera.fieldOfViewInDegrees = lens.fieldOfView
        camera.look(at: SIMD3<Float>(lens.look), from: SIMD3<Float>(lens.position), relativeTo: nil)
        window.orientation = simd_quatf(angle: Float(lens.sway.x * 4.5), axis: [0, 1, 0]) * simd_quatf(angle: Float(lens.sway.y * 4.5), axis: [1, 0, 0])
    }

    func set(spots places: [(x: Double, z: Double, size: Double, strength: Double)], hollow: Bool) {
        while spots.count < places.count {
            let spot = ModelEntity(mesh: .generatePlane(width: 1, depth: 1), materials: [dark])
            spot.components.set(ModelSortGroupComponent(group: layers, order: Int32(spots.count + 2)))
            spots.append(spot)
            root.addChild(spot)
        }
        for (index, spot) in spots.enumerated() {
            guard index < places.count else { spot.isEnabled = false; continue }
            let place = places[index], step = 0.05
            func height(_ x: Double, _ z: Double) -> Double { hollow ? PalmRig.clothHeight(x, z) : 0 }
            let slope = SIMD2<Double>(height(place.x + step, place.z) - height(place.x - step, place.z), height(place.x, place.z + step) - height(place.x, place.z - step)) / (2 * step)
            spot.isEnabled = place.strength > 0.01
            spot.scale = SIMD3(repeating: Float(place.size))
            spot.position = [Float(place.x + 0.024 * place.size), Float(height(place.x, place.z) + (hollow ? 0.05 : 0.02)), Float(place.z + 0.016 * place.size)]
            spot.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(SIMD3<Float>(Float(-slope.x), 1, Float(-slope.y))))
            spot.components.set(OpacityComponent(opacity: Float(place.strength)))
        }
    }

    private static func vignette() throws -> CGImage {
        let size = 256
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: nil, colors: [0, 0.10, 0.52, 0.80].map { CGColor(red: 0.02, green: 0.03, blue: 0.035, alpha: $0) } as CFArray, locations: [0, 0.24, 0.62, 1]) else { throw StageAssetError.unreadable("vignette") }
        let middle = CGPoint(x: 128, y: 112)
        context.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 128, options: .drawsAfterEndLocation)
        guard let image = context.makeImage() else { throw StageAssetError.unreadable("vignette") }
        return image
    }

    private static func sheet(x: ClosedRange<Double>, z: ClosedRange<Double>, cells: Int, lift: Double, hollow: Bool, uv: (Double, Double) -> SIMD2<Float>) throws -> MeshResource {
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], coordinates: [SIMD2<Float>] = [], indices: [UInt32] = []
        for j in 0...cells {
            for i in 0...cells {
                let px = x.lowerBound + (x.upperBound - x.lowerBound) * Double(i) / Double(cells)
                let pz = z.lowerBound + (z.upperBound - z.lowerBound) * Double(j) / Double(cells)
                let height = hollow ? PalmRig.clothHeight(px, pz) : 0, slope = -2 * height / (PalmRig.nestWidth * PalmRig.nestWidth)
                positions.append([Float(px), Float(height + lift), Float(pz)])
                normals.append(simd_normalize([Float(-slope * px), 1, Float(-slope * pz)]))
                coordinates.append(uv(px, pz))
            }
        }
        let row = UInt32(cells + 1)
        for j in 0..<UInt32(cells) {
            for i in 0..<UInt32(cells) {
                let a = j * row + i, b = a + row
                indices += [a, b, a + 1, a + 1, b, b + 1]
            }
        }
        var descriptor = MeshDescriptor(name: "cloth")
        descriptor.positions = .init(positions)
        descriptor.normals = .init(normals)
        descriptor.textureCoordinates = .init(coordinates)
        descriptor.primitives = .triangles(indices)
        return try .generate(from: [descriptor])
    }
}

@available(iOS 18, *)
@MainActor final class StageProp {
    let subject: StageSubject
    let root = Entity()
    private(set) var form = StageForm(name: "", hulls: [], half: 1)
    private(set) var patina: Double
    private var parts: [ModelEntity] = []
    private var skins: [StageSkin] = []
    private var wearing: [Int] = []

    var hollow: Bool { subject.item == .walnut }

    init(_ subject: StageSubject, patina: Double, limit: Int? = nil) async throws {
        self.subject = subject
        self.patina = patina
        let recipe = try StageRecipe.named(subject.recipe)
        let names = recipe.meshes ?? (subject.item == .walnut ? recipe.skins : [recipe.mesh])
        var solids: [SolidMesh] = []
        for name in names { solids.append(try await Task.detached(priority: .userInitiated) { try SolidMesh(name) }.value) }
        for index in recipe.skins.indices { skins.append(try await StageSkin(recipe, skin: index, patina: patina, limit: limit)) }
        let meshes = try solids.map { try MeshResource.generate(from: [$0.descriptor]) }

        var hulls = solids.map(\.hull)
        if let count = subject.item.beadCount {
            for index in 0..<count { add(meshes[0], skin: (index * 7 + index / 3) % skins.count) }
            let scale = StrandHand(.init(name: subject.recipe, hulls: [], half: recipe.half), count: count).scale
            var cord = PhysicallyBasedMaterial()
            cord.baseColor = .init(tint: UIColor(red: 0.24, green: 0.12, blue: 0.09, alpha: 1))
            cord.roughness = 0.9
            let thread = MeshResource.generateCylinder(height: Float(1.1 * scale), radius: Float(0.048 * scale))
            for _ in 0..<count {
                let piece = ModelEntity(mesh: thread, materials: [cord])
                parts.append(piece)
                wearing.append(-1)
                root.addChild(piece)
            }
        } else if subject.item == .woodenFish {
            add(meshes[0], skin: 0)
            let stick = try StageRecipe.named("mallet"), solid = try await Task.detached(priority: .userInitiated) { try SolidMesh(stick.mesh) }.value
            skins.append(try await StageSkin(stick, skin: 0, patina: patina, limit: limit))
            hulls.append(solid.hull)
            add(try MeshResource.generate(from: [solid.descriptor]), skin: 1)
        } else {
            for index in meshes.indices { add(meshes[index], skin: min(index, skins.count - 1)) }
        }
        form = StageForm(name: subject.recipe, hulls: hulls, half: recipe.half)
    }

    private func add(_ mesh: MeshResource, skin: Int) {
        let part = ModelEntity(mesh: mesh, materials: [skins[skin].material])
        parts.append(part)
        wearing.append(skin)
        root.addChild(part)
    }

    func hand() -> any StageHand {
        if let count = subject.item.beadCount { return StrandHand(form, count: count) }
        switch subject.item {
        case .hulu: return GourdHand(form)
        case .woodenFish: return FishHand(form)
        default: return PalmHand(form)
        }
    }

    func light(from window: Entity) {
        for part in parts { part.components.set(ImageBasedLightReceiverComponent(imageBasedLight: window)) }
    }

    func set(poses: [StagePose], scale: Double) {
        for (index, pose) in poses.enumerated() where index < parts.count {
            let part = parts[index], q = pose.attitude
            part.position = SIMD3<Float>(pose.position)
            part.orientation = simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y), iz: Float(q.imag.z), r: Float(q.real))
            if wearing[index] >= 0 { part.scale = SIMD3(repeating: Float(scale)) }
        }
    }

    func set(veil: Double) {
        if veil >= 1 { root.components.remove(OpacityComponent.self) } else { root.components.set(OpacityComponent(opacity: Float(veil))) }
    }

    func apply(_ patina: Double, while allowed: () -> Bool = { true }) async throws {
        for skin in skins { try await skin.apply(patina, while: allowed) }
        for (index, part) in parts.enumerated() where wearing[index] >= 0 { part.model?.materials = [skins[wearing[index]].material] }
        self.patina = patina
    }
}
