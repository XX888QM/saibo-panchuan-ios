import CoreGraphics
import Foundation
import ImageIO
import RealityKit
import simd

enum StageAssetError: Error { case missing(String), unreadable(String) }

struct StageRecipe: Decodable, Sendable {
    struct Stage: Decodable, Sendable {
        let low, high, mark: SIMD3<Float>
        let range: SIMD3<Float>?
    }

    struct Late: Decodable, Sendable {
        let color: SIMD3<Float>
        let from, weight: Float
    }

    let mesh: String
    let skins: [String]
    let meshes: [String]?
    let half: Double
    let stages: [Stage]
    let mark: SIMD3<Float>
    let spread: Float?
    let shade: Float
    let rough: SIMD2<Float>
    let roughMin: Float
    let coat: SIMD3<Float>
    let gloss: SIMD2<Float>
    let late: Late?
    let tint: [Float]?

    static let all: [String: StageRecipe] = {
        guard let url = Bundle.main.url(forResource: "recipes", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: StageRecipe].self, from: data)) ?? [:]
    }()

    static func named(_ name: String) throws -> StageRecipe {
        guard let recipe = all[name], recipe.stages.count == 3, !recipe.skins.isEmpty else { throw StageAssetError.missing(name) }
        return recipe
    }
}

enum StageAsset {
    static func url(_ name: String, _ type: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: type) else { throw StageAssetError.missing("\(name).\(type)") }
        return url
    }

    static func image(_ name: String) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(try url(name, "png") as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw StageAssetError.unreadable(name) }
        return image
    }

    static func image(_ name: String, limit: Int) throws -> CGImage {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: limit, kCGImageSourceShouldCacheImmediately: true]
        guard let source = CGImageSourceCreateWithURL(try url(name, "png") as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw StageAssetError.unreadable(name) }
        return image
    }
}

struct SolidMesh: Sendable {
    let positions: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
    let coordinates: [SIMD2<Float>]
    let indices: [UInt32]

    init(_ name: String) throws {
        let data = try Data(contentsOf: StageAsset.url(name, "smsh"))
        guard data.count >= 8 else { throw StageAssetError.unreadable(name) }
        let counts = data.withUnsafeBytes { (Int($0.loadUnaligned(fromByteOffset: 0, as: UInt32.self)), Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) }
        let (points, corners) = counts
        guard points > 0, points < 400_000, corners > 0, corners < 2_000_000, data.count == 8 + points * 32 + corners * 4 else { throw StageAssetError.unreadable(name) }
        (positions, normals, coordinates, indices) = data.withUnsafeBytes { raw in
            func vector(_ start: Int, _ index: Int) -> SIMD3<Float> {
                let at = start + index * 12
                return [raw.loadUnaligned(fromByteOffset: at, as: Float.self), raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self), raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self)]
            }
            let flat = 8 + points * 24, last = 8 + points * 32
            return ((0..<points).map { vector(8, $0) }, (0..<points).map { vector(8 + points * 12, $0) },
                    (0..<points).map { [raw.loadUnaligned(fromByteOffset: flat + $0 * 8, as: Float.self), raw.loadUnaligned(fromByteOffset: flat + $0 * 8 + 4, as: Float.self)] },
                    (0..<corners).map { raw.loadUnaligned(fromByteOffset: last + $0 * 4, as: UInt32.self) })
        }
        guard indices.allSatisfy({ $0 < UInt32(points) }) else { throw StageAssetError.unreadable(name) }
    }

    var hull: [SIMD3<Double>] { stride(from: 0, to: positions.count, by: 7).map { SIMD3<Double>(positions[$0]) } }

    var descriptor: MeshDescriptor {
        var descriptor = MeshDescriptor(name: "solid")
        descriptor.positions = .init(positions)
        descriptor.normals = .init(normals)
        descriptor.textureCoordinates = .init(coordinates)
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
    let recipe: StageRecipe
    private let width: Int
    private let height: Int
    private let relief: [UInt8]
    private let warm: SIMD3<Float>
    private let crazed: Bool

    init(_ recipe: StageRecipe, skin: Int, limit: Int?) throws {
        let name = "\(recipe.skins[skin])-relief"
        let image = try StageAsset.image(name)
        let tint = recipe.tint.flatMap { skin < $0.count ? $0[skin] : nil } ?? 0
        self.recipe = recipe
        warm = [1 + 0.05 * tint, 1, 1 - 0.05 * tint]
        crazed = recipe.late != nil
        var (across, down, bytes) = (image.width, image.height, try Self.pixels(image, name))
        if crazed {
            let lines = try StageAsset.image("\(recipe.skins[skin])-late")
            guard lines.width == across, lines.height == down else { throw StageAssetError.unreadable(name) }
            let marks = try Self.pixels(lines, name)
            for index in stride(from: 0, to: bytes.count, by: 4) { bytes[index + 3] = marks[index] }
        }
        while let limit, across > limit, across > 2, down > 2 {
            bytes = Self.halved(bytes, across, down)
            across /= 2
            down /= 2
        }
        (width, height, relief) = (across, down, bytes)
    }

    private static func pixels(_ image: CGImage, _ name: String) throws -> [UInt8] {
        guard [.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo) else { throw StageAssetError.unreadable(name) }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let done = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard done else { throw StageAssetError.unreadable(name) }
        for index in stride(from: 3, to: bytes.count, by: 4) { bytes[index] = 0 }
        return bytes
    }

    private static func halved(_ source: [UInt8], _ width: Int, _ height: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: (width / 2) * (height / 2) * 4)
        for y in 0..<(height / 2) {
            for x in 0..<(width / 2) {
                for channel in 0..<4 {
                    let a = (y * 2 * width + x * 2) * 4 + channel, b = a + width * 4
                    out[(y * (width / 2) + x) * 4 + channel] = UInt8((Int(source[a]) + Int(source[a + 4]) + Int(source[b]) + Int(source[b + 4]) + 2) / 4)
                }
            }
        }
        return out
    }

    func occlusion() throws -> CGImage {
        var out = [UInt8](repeating: 255, count: width * height)
        for i in 0..<(width * height) { out[i] = relief[i * 4 + 1] }
        return try gray(out)
    }

    func gloss(_ patina: Double) -> Float { recipe.gloss.x + (recipe.gloss.y - recipe.gloss.x) * Float(min(1, max(0, patina))) }

    func bake(_ patina: Double) throws -> PatinaMaps {
        let p = Float(min(1, max(0, patina))), count = width * height
        var color = [UInt8](repeating: 255, count: count * 4)
        var roughness = [UInt8](repeating: 0, count: count), coat = [UInt8](repeating: 0, count: count)
        let spread = (recipe.spread ?? 2.2) * p * (1 - p) + 0.10 * p
        let front = 1.12 - 1.25 * Self.ramp(recipe.coat.x, recipe.coat.y, p)
        let (young, middle, aged) = (recipe.stages[0], recipe.stages[1], recipe.stages[2])
        let ranges = recipe.stages.map { $0.range ?? recipe.mark }
        let craze = recipe.late.map { (color: $0.color, amount: $0.weight * Self.ramp($0.from, 1, p)) }
        let shade = recipe.shade, rough = recipe.rough, roughMin = recipe.roughMin, coatMax = recipe.coat.z, warm = warm, crazed = crazed
        relief.withUnsafeBufferPointer { source in
            color.withUnsafeMutableBufferPointer { colorOut in
                roughness.withUnsafeMutableBufferPointer { roughOut in
                    coat.withUnsafeMutableBufferPointer { coatOut in
                        let s = Input(source), c = Output(colorOut), r = Output(roughOut), k = Output(coatOut)
                        DispatchQueue.concurrentPerform(iterations: height) { y in
                            for x in 0..<width {
                                let i = y * width + x
                                let high = Float(s.base[i * 4]) / 255, open = Float(s.base[i * 4 + 1]) / 255, tone = Float(s.base[i * 4 + 2]) / 255
                                let local = min(1, max(0, p + (high - 0.55) * spread))
                                var tint: SIMD3<Float>
                                if local < 0.5 {
                                    tint = Self.mix(Self.paint(young, ranges[0], high, tone), Self.paint(middle, ranges[1], high, tone), local * 2)
                                } else {
                                    tint = Self.mix(Self.paint(middle, ranges[1], high, tone), Self.paint(aged, ranges[2], high, tone), local * 2 - 1)
                                }
                                tint = tint * warm * (shade + (1 - shade) * Self.ramp(0.15, 0.95, open))
                                if crazed, let craze { tint = Self.mix(tint, craze.color, Float(s.base[i * 4 + 3]) / 255 * craze.amount) }
                                c.base[i * 4] = UInt8(min(255, max(0, tint.x)))
                                c.base[i * 4 + 1] = UInt8(min(255, max(0, tint.y)))
                                c.base[i * 4 + 2] = UInt8(min(255, max(0, tint.z)))
                                r.base[i] = UInt8(255 * min(0.95, max(roughMin, rough.x - (rough.x - rough.y) * local - (high - 0.5) * 0.14)))
                                k.base[i] = UInt8(255 * min(1, max(0, coatMax * Self.ramp(front - 0.14, front + 0.14, high * 0.75 + open * 0.25))))
                            }
                        }
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(color) as CFData),
              let colorImage = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw StageAssetError.unreadable("color") }
        return PatinaMaps(color: colorImage, roughness: try gray(roughness), coat: try gray(coat))
    }

    private struct Input: @unchecked Sendable {
        let base: UnsafePointer<UInt8>
        init(_ buffer: UnsafeBufferPointer<UInt8>) { base = buffer.baseAddress! }
    }

    private struct Output: @unchecked Sendable {
        let base: UnsafeMutablePointer<UInt8>
        init(_ buffer: UnsafeMutableBufferPointer<UInt8>) { base = buffer.baseAddress! }
    }

    private func gray(_ values: [UInt8]) throws -> CGImage {
        guard let provider = CGDataProvider(data: Data(values) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                  space: CGColorSpace(name: CGColorSpace.linearGray)!, bitmapInfo: .init(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw StageAssetError.unreadable("gray") }
        return image
    }

    private static func paint(_ stage: StageRecipe.Stage, _ range: SIMD3<Float>, _ high: Float, _ tone: Float) -> SIMD3<Float> {
        mix(mix(stage.low, stage.high, high), stage.mark, ramp(range.x, range.y, tone) * range.z)
    }

    private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }

    private static func ramp(_ low: Float, _ high: Float, _ value: Float) -> Float {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }
}

@available(iOS 18, *)
@MainActor final class StageSkin {
    let baker: PatinaBaker
    private(set) var material = PhysicallyBasedMaterial()
    private let color: TextureResource
    private let roughness: TextureResource
    private let coat: TextureResource

    init(_ recipe: StageRecipe, skin: Int, patina: Double, limit: Int?) async throws {
        let (baker, maps, occlusion, normal) = try await Task.detached(priority: .userInitiated) {
            let baker = try PatinaBaker(recipe, skin: skin, limit: limit), name = "\(recipe.skins[skin])-normal"
            let normal = try limit.map { try StageAsset.image(name, limit: $0) } ?? StageAsset.image(name)
            return (baker, try baker.bake(patina), Picture(try baker.occlusion()), Picture(normal))
        }.value
        self.baker = baker
        color = try await TextureResource(image: maps.color, options: .init(semantic: .color))
        roughness = try await TextureResource(image: maps.roughness, options: .init(semantic: .raw))
        coat = try await TextureResource(image: maps.coat, options: .init(semantic: .raw))
        material.baseColor = .init(texture: .init(color))
        material.roughness = .init(texture: .init(roughness))
        material.clearcoat = .init(texture: .init(coat))
        material.metallic = 0.0
        material.normal = .init(texture: .init(try await TextureResource(image: normal.image, options: .init(semantic: .normal))))
        material.ambientOcclusion = .init(texture: .init(try await TextureResource(image: occlusion.image, options: .init(semantic: .raw))))
        material.clearcoatRoughness = .init(floatLiteral: baker.gloss(patina))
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
        material.clearcoatRoughness = .init(floatLiteral: baker.gloss(patina))
    }

    private struct Picture: @unchecked Sendable {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }
}
