import RealityKit
import UIKit
import simd

struct StageLens {
    static let look = SIMD3<Double>(0, 0.35, -0.45)
    static let eye = SIMD3<Double>(0, 10.55, 8.05)
    static let halfWidth = 2.62

    var aspect: Double
    var sway = SIMD2<Double>.zero

    var position: SIMD3<Double> {
        let offset = Self.eye - Self.look
        let turned = simd_quatd(angle: sway.x, axis: [0, 1, 0]) * simd_quatd(angle: sway.y, axis: [1, 0, 0])
        return Self.look + turned.act(offset)
    }
    var verticalTangent: Double { Self.halfWidth / simd_length(Self.eye - Self.look) / aspect }
    var fieldOfView: Float { Float(2 * atan(verticalTangent) * 180 / .pi) }
    var forward: SIMD3<Double> { simd_normalize(Self.look - position) }
    var right: SIMD3<Double> { simd_normalize(simd_cross(forward, [0, 1, 0])) }
    var up: SIMD3<Double> { simd_cross(right, forward) }

    func ray(_ point: CGPoint, in size: CGSize) -> SIMD3<Double> {
        let x = (2 * point.x / size.width - 1) * verticalTangent * aspect
        let y = (1 - 2 * point.y / size.height) * verticalTangent
        return simd_normalize(forward + right * x + up * y)
    }

    func ground(_ point: CGPoint, in size: CGSize, height: Double = 0.95) -> SIMD2<Double>? {
        let direction = ray(point, in: size)
        guard direction.y < -0.05 else { return nil }
        let hit = position + direction * ((height - position.y) / direction.y)
        return [hit.x, hit.z]
    }
}

@MainActor final class WalnutScene {
    static let ibl: Float = 1.45
    let root = Entity()
    let camera = PerspectiveCamera()
    let walnuts: [WalnutModel]
    let environment: EnvironmentResource
    private let window = Entity()
    private var contacts: [ModelEntity] = []

    init(patina: Double) async throws {
        environment = try await EnvironmentResource(equirectangular: WalnutAsset.image("window-light"))
        async let first = WalnutModel("walnut-a", tint: 0.6, patina: patina)
        async let second = WalnutModel("walnut-b", tint: -0.5, patina: patina)
        walnuts = try await [first, second]

        window.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: Self.ibl))
        window.components[ImageBasedLightComponent.self]?.inheritsRotation = true
        root.addChild(window)

        var cloth = PhysicallyBasedMaterial()
        cloth.baseColor = .init(texture: .init(try await WalnutAsset.texture("cloth-color", .color)))
        cloth.normal = .init(texture: .init(try await WalnutAsset.texture("cloth-normal", .normal)))
        cloth.roughness = 1.0
        cloth.metallic = 0.0
        cloth.specular = 0.25
        let floor = ModelEntity(mesh: try Self.sheet(x: -13...13, z: -17...9, cells: 84, lift: 0) { [Float($0 / 3.4), Float($1 / 3.4)] }, materials: [cloth])
        root.addChild(floor)

        let layers = ModelSortGroup(depthPass: nil)
        var shade = UnlitMaterial(applyPostProcessToneMap: false)
        shade.color = .init(texture: .init(try await WalnutAsset.texture("window-shade", .color)))
        shade.blending = .transparent(opacity: 1.0)
        let shadow = ModelEntity(mesh: try Self.sheet(x: -6...6, z: -13...7, cells: 64, lift: 0.012) { [Float(($0 + 6) / 12), Float(1 - ($1 + 13) / 20)] }, materials: [shade])
        shadow.components.set(ModelSortGroupComponent(group: layers, order: 0))
        root.addChild(shadow)

        var dark = UnlitMaterial(applyPostProcessToneMap: false)
        dark.color = .init(texture: .init(try await WalnutAsset.texture("contact", .color)))
        dark.blending = .transparent(opacity: 1.0)
        for index in 0..<2 {
            let spot = ModelEntity(mesh: .generatePlane(width: 2.5, depth: 2.5), materials: [dark])
            spot.components.set(ModelSortGroupComponent(group: layers, order: Int32(index + 1)))
            contacts.append(spot)
            root.addChild(spot)
            walnuts[index].entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: window))
            root.addChild(walnuts[index].entity)
        }

        let sun = DirectionalLight()
        sun.light.intensity = 5600
        sun.light.color = UIColor(red: 1, green: 0.88, blue: 0.72, alpha: 1)
        sun.shadow = .init(shadowProjection: .fixed(zNear: 0.1, zFar: 26, orthographicScale: 7), depthBias: 4)
        sun.look(at: .zero, from: [-7, 8.5, -5.5], relativeTo: nil)
        let bounce = DirectionalLight()
        bounce.light.intensity = 700
        bounce.light.color = UIColor(red: 0.90, green: 0.95, blue: 1, alpha: 1)
        bounce.look(at: .zero, from: [3, 8, 7], relativeTo: nil)
        root.addChild(sun)
        root.addChild(bounce)
        root.addChild(camera)
    }

    func set(lens: StageLens) {
        camera.camera.fieldOfViewInDegrees = lens.fieldOfView
        camera.look(at: SIMD3<Float>(StageLens.look), from: SIMD3<Float>(lens.position), relativeTo: nil)
        window.orientation = simd_quatf(angle: Float(lens.sway.x * 4.5), axis: [0, 1, 0]) * simd_quatf(angle: Float(lens.sway.y * 4.5), axis: [1, 0, 0])
    }

    func set(walnut index: Int, position: SIMD3<Double>, attitude: simd_quatd) {
        let entity = walnuts[index].entity
        entity.position = SIMD3<Float>(position)
        entity.orientation = simd_quatf(ix: Float(attitude.imag.x), iy: Float(attitude.imag.y), iz: Float(attitude.imag.z), r: Float(attitude.real))
    }

    func set(contact index: Int, x: Double, z: Double, strength: Double) {
        let spot = contacts[index]
        let step = 0.05
        let slope = SIMD2<Double>(PalmRig.clothHeight(x + step, z) - PalmRig.clothHeight(x - step, z), PalmRig.clothHeight(x, z + step) - PalmRig.clothHeight(x, z - step)) / (2 * step)
        spot.position = SIMD3<Float>(Float(x + 0.06), Float(PalmRig.clothHeight(x, z) + 0.05), Float(z + 0.04))
        spot.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(SIMD3<Float>(Float(-slope.x), 1, Float(-slope.y))))
        spot.components.set(OpacityComponent(opacity: Float(strength)))
    }

    private static func sheet(x: ClosedRange<Double>, z: ClosedRange<Double>, cells: Int, lift: Double, uv: (Double, Double) -> SIMD2<Float>) throws -> MeshResource {
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], coordinates: [SIMD2<Float>] = [], indices: [UInt32] = []
        for j in 0...cells {
            for i in 0...cells {
                let px = x.lowerBound + (x.upperBound - x.lowerBound) * Double(i) / Double(cells)
                let pz = z.lowerBound + (z.upperBound - z.lowerBound) * Double(j) / Double(cells)
                let height = PalmRig.clothHeight(px, pz), slope = -2 * height / (PalmRig.nestWidth * PalmRig.nestWidth)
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
