import CoreGraphics
import Foundation
import ImageIO
import RealityKit
import simd

enum WalnutAssetError: Error { case missing(String), unreadable(String) }

enum WalnutAsset {
    static func url(_ name: String, _ type: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: type) else { throw WalnutAssetError.missing("\(name).\(type)") }
        return url
    }

    static func image(_ name: String) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(try url(name, "png") as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw WalnutAssetError.unreadable(name) }
        return image
    }

    @MainActor static func texture(_ name: String, _ semantic: TextureResource.Semantic) async throws -> TextureResource {
        try await TextureResource(image: image(name), options: .init(semantic: semantic))
    }
}

struct WalnutGeometry: Sendable {
    static let columns = 192
    static let rows = 96
    let points: [SIMD3<Float>]

    init(_ name: String) throws {
        let data = try Data(contentsOf: WalnutAsset.url(name, "mesh"))
        let count = (Self.columns + 1) * (Self.rows + 2)
        guard data.count == count * 12 else { throw WalnutAssetError.unreadable(name) }
        points = data.withUnsafeBytes { raw in
            (0..<count).map { index in
                SIMD3(raw.loadUnaligned(fromByteOffset: index * 12, as: Float.self),
                      raw.loadUnaligned(fromByteOffset: index * 12 + 4, as: Float.self),
                      raw.loadUnaligned(fromByteOffset: index * 12 + 8, as: Float.self))
            }
        }
    }

    var hull: [SIMD3<Double>] {
        stride(from: 0, to: points.count, by: 7).map { SIMD3<Double>(points[$0]) }
    }

    func descriptor() -> MeshDescriptor {
        let row = Self.columns + 1
        var coordinates: [SIMD2<Float>] = [], indices: [UInt32] = []
        for j in -1...Self.rows {
            for i in 0...Self.columns {
                coordinates.append([(Float(i) + 0.5) / Float(Self.columns), 1 - min(1, max(0, (Float(j) + 0.5) / Float(Self.rows)))])
            }
        }
        for j in 0...Self.rows {
            for i in 0..<Self.columns {
                let a = UInt32(j * row + i), b = a + UInt32(row)
                indices += [a, a + 1, b, b, a + 1, b + 1]
            }
        }
        var normals = [SIMD3<Float>](repeating: .zero, count: points.count)
        for t in stride(from: 0, to: indices.count, by: 3) {
            let (a, b, c) = (Int(indices[t]), Int(indices[t + 1]), Int(indices[t + 2]))
            let normal = cross(points[b] - points[a], points[c] - points[a])
            normals[a] += normal; normals[b] += normal; normals[c] += normal
        }
        for j in 0...(Self.rows + 1) {
            let a = j * row, b = a + Self.columns, sum = normals[a] + normals[b]
            normals[a] = sum; normals[b] = sum
        }
        for pole in [0, (Self.rows + 1) * row] {
            let sum = normals[pole..<(pole + row)].reduce(.zero, +)
            for i in pole..<(pole + row) { normals[i] = sum }
        }
        var descriptor = MeshDescriptor(name: "walnut")
        descriptor.positions = .init(points)
        descriptor.textureCoordinates = .init(coordinates)
        descriptor.normals = .init(normals.map { length($0) > 0 ? normalize($0) : [0, 1, 0] })
        descriptor.primitives = .triangles(indices)
        return descriptor
    }
}

struct PatinaMaps: @unchecked Sendable {
    let color: CGImage
    let roughness: CGImage
    let coat: CGImage
}

struct PatinaBaker: Sendable {
    static let stages = ["白茬", "发黄", "尴尬期", "包浆", "挂瓷"]
    static func stage(_ patina: Double) -> String { stages[min(4, max(0, Int(patina * 5)))] }

    private let width: Int
    private let height: Int
    private let relief: [UInt8]
    private let tint: Float

    init(relief name: String, tint: Float) throws {
        let image = try WalnutAsset.image(name)
        width = image.width
        height = image.height
        self.tint = tint
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { throw WalnutAssetError.unreadable(name) }
        relief = bytes
    }

    func occlusion() throws -> CGImage {
        var out = [UInt8](repeating: 255, count: width * height)
        for i in 0..<(width * height) { out[i] = relief[i * 4 + 1] }
        return try gray(out)
    }

    func bake(_ patina: Double) throws -> PatinaMaps {
        let p = Float(min(1, max(0, patina))), count = width * height
        var color = [UInt8](repeating: 255, count: count * 4)
        var roughness = [UInt8](repeating: 0, count: count), coat = [UInt8](repeating: 0, count: count)
        let spread = 2.2 * p * (1 - p) + 0.10 * p
        let front = 1.12 - 1.25 * Self.ramp(0.36, 1.06, p)
        let warm = SIMD3<Float>(1 + 0.05 * tint, 1, 1 - 0.05 * tint)
        color.withUnsafeMutableBufferPointer { colorOut in
            roughness.withUnsafeMutableBufferPointer { roughOut in
                coat.withUnsafeMutableBufferPointer { coatOut in
                    let c = Output(colorOut), r = Output(roughOut), k = Output(coatOut)
                    DispatchQueue.concurrentPerform(iterations: height) { y in
                        for x in 0..<width {
                            let i = y * width + x
                            let high = Float(relief[i * 4]) / 255, open = Float(relief[i * 4 + 1]) / 255, tone = Float(relief[i * 4 + 2]) / 255
                            let local = min(1, max(0, p + (high - 0.55) * spread))
                            let young = Self.mix(Self.mix([168, 124, 74], [230, 196, 146], high), [207, 163, 106], Self.ramp(0.25, 0.8, tone) * 0.45)
                            let middle = Self.mix(Self.mix([76, 40, 20], [165, 104, 58], high), [138, 78, 42], Self.ramp(0.3, 0.8, tone) * 0.5)
                            let aged = Self.mix(Self.mix([44, 17, 10], [128, 54, 27], high), [96, 35, 18], Self.ramp(0.3, 0.8, tone) * 0.5)
                            let blended = Self.mix(Self.mix(young, middle, min(1, local * 2)), aged, max(0, local * 2 - 1))
                            let shade = blended * warm * (0.62 + 0.38 * Self.ramp(0.15, 0.95, open))
                            c.base[i * 4] = UInt8(min(255, max(0, shade.x)))
                            c.base[i * 4 + 1] = UInt8(min(255, max(0, shade.y)))
                            c.base[i * 4 + 2] = UInt8(min(255, max(0, shade.z)))
                            r.base[i] = UInt8(255 * min(0.92, max(0.34, 0.80 - 0.40 * local - (high - 0.5) * 0.14)))
                            k.base[i] = UInt8(255 * 0.92 * Self.ramp(front - 0.14, front + 0.14, high * 0.75 + open * 0.25))
                        }
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(color) as CFData),
              let colorImage = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw WalnutAssetError.unreadable("color") }
        return PatinaMaps(color: colorImage, roughness: try gray(roughness), coat: try gray(coat))
    }

    private struct Output<T>: @unchecked Sendable {
        let base: UnsafeMutablePointer<T>
        init(_ buffer: UnsafeMutableBufferPointer<T>) { base = buffer.baseAddress! }
    }

    private func gray(_ values: [UInt8]) throws -> CGImage {
        guard let provider = CGDataProvider(data: Data(values) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                  space: CGColorSpace(name: CGColorSpace.linearGray)!, bitmapInfo: .init(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw WalnutAssetError.unreadable("gray") }
        return image
    }

    private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }

    private static func ramp(_ low: Float, _ high: Float, _ value: Float) -> Float {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }
}

@MainActor final class WalnutModel {
    let entity: ModelEntity
    let geometry: WalnutGeometry
    private let baker: PatinaBaker
    private var material = PhysicallyBasedMaterial()
    private let color: TextureResource
    private let roughness: TextureResource
    private let coat: TextureResource

    init(_ name: String, tint: Float, patina: Double) async throws {
        geometry = try WalnutGeometry(name)
        let baker = try PatinaBaker(relief: "\(name)-relief", tint: tint)
        self.baker = baker
        let maps = try await Task.detached(priority: .userInitiated) { try baker.bake(patina) }.value
        color = try await TextureResource(image: maps.color, options: .init(semantic: .color))
        roughness = try await TextureResource(image: maps.roughness, options: .init(semantic: .raw))
        coat = try await TextureResource(image: maps.coat, options: .init(semantic: .raw))
        material.baseColor = .init(texture: .init(color))
        material.roughness = .init(texture: .init(roughness))
        material.clearcoat = .init(texture: .init(coat))
        material.metallic = 0.0
        material.normal = .init(texture: .init(try await WalnutAsset.texture("\(name)-normal", .normal)))
        material.ambientOcclusion = .init(texture: .init(try await TextureResource(image: baker.occlusion(), options: .init(semantic: .raw))))
        material.clearcoatRoughness = .init(floatLiteral: Self.gloss(patina))
        entity = ModelEntity(mesh: try .generate(from: [geometry.descriptor()]), materials: [material])
    }

    func apply(_ patina: Double, while allowed: () -> Bool) async throws {
        let baker = baker
        let maps = try await Task.detached(priority: .userInitiated) { try baker.bake(patina) }.value
        guard allowed() else { throw CancellationError() }
        try await color.replace(using: maps.color, options: .init(semantic: .color))
        guard allowed() else { throw CancellationError() }
        try await roughness.replace(using: maps.roughness, options: .init(semantic: .raw))
        guard allowed() else { throw CancellationError() }
        try await coat.replace(using: maps.coat, options: .init(semantic: .raw))
        material.clearcoatRoughness = .init(floatLiteral: Self.gloss(patina))
        entity.model?.materials = [material]
    }

    private static func gloss(_ patina: Double) -> Float { Float(0.36 - 0.22 * patina) }
}
