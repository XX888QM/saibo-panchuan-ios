import CoreGraphics
import Metal
import RealityKit
import UIKit
import simd

@available(iOS 18, *)
@MainActor final class StageStudio {
    struct Desk {
        let image: UIImage
        let places: [Item: CGRect]
    }

    private struct Seat {
        let item: Item
        let point: SIMD2<Double>
        let size: Double
        let turn: Double
    }

    private static let seats: [Seat] = [
        Seat(item: .walnut, point: [-1.20, -4.45], size: 0.40, turn: 0.30),
        Seat(item: .sandalwood, point: [1.25, -4.42], size: 0.27, turn: 0.25),
        Seat(item: .bodhi, point: [-1.20, -1.85], size: 0.27, turn: -0.35),
        Seat(item: .vajra, point: [1.22, -1.68], size: 0.27, turn: 0.45),
        Seat(item: .hulu, point: [-1.20, 1.00], size: 0.44, turn: 0.1),
        Seat(item: .olivePit, point: [1.20, 1.18], size: 0.27, turn: -0.2),
        Seat(item: .woodenFish, point: [-0.05, 3.78], size: 0.42, turn: 0.0),
    ]

    var hold: () -> Bool = { false }
    private var busy = false
    private var soiled = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var room: StageRoom?
    private var renderer: RealityRenderer?

    func portrait(_ subject: StageSubject, patina: Double, size: CGSize, daylight: Bool = true) async throws -> CGImage {
        await enter()
        defer { leave() }
        let (room, renderer) = try await prepared()
        let limit = max(size.width, size.height) > 700 ? nil : 512
        let prop = try await StageProp(subject, patina: patina, limit: limit)
        guard !soiled else { throw CancellationError() }
        prop.light(from: room.window)
        room.root.addChild(prop.root)
        defer { prop.root.removeFromParent() }
        let hand = prop.hand(), poses = hand.poses()
        prop.set(poses: poses, scale: hand.scale)
        room.set(hollow: prop.hollow)
        room.set(spots: poses.filter { $0.shadow > 0 }.map { ($0.position.x, $0.position.z, $0.shadow, 1) }, hollow: prop.hollow)
        room.set(daylight: daylight ? 1 : 0)
        renderer.lighting.intensityExponent = room.floorExponent
        var lens = StageLens(aspect: size.width / size.height)
        if lens.aspect > 0.7 { Self.frame(&lens, around: poses, hand) }
        room.set(lens: lens)
        return try await render(renderer, size: size)
    }

    func desk(_ patina: [Item: Double], material: BeadMaterial, size: CGSize, night: Bool) async throws -> Desk {
        await enter()
        defer { leave() }
        let (room, renderer) = try await prepared()
        var lens = StageLens(aspect: size.width / size.height)
        lens.look = [0, 0, -0.55]
        lens.eye = [0, 14.6, 7.4]
        lens.halfWidth = StageLens.reach * max(1, lens.aspect / StageLens.tall)
        var places: [Item: CGRect] = [:], spots: [(x: Double, z: Double, size: Double, strength: Double)] = [], props: [StageProp] = []
        defer { for prop in props { prop.root.removeFromParent() } }
        for seat in Self.seats {
            while hold() { try await Task.sleep(for: .milliseconds(60)) }
            let prop = try await StageProp(StageSubject(seat.item, material), patina: patina[seat.item] ?? 0, limit: 256)
            guard !soiled else { throw CancellationError() }
            prop.light(from: room.window)
            let hand = prop.hand(), poses = hand.poses(), turn = simd_quatd(angle: seat.turn, axis: [0, 1, 0])
            prop.set(poses: poses, scale: hand.scale)
            prop.root.scale = SIMD3(repeating: Float(seat.size))
            prop.root.position = [Float(seat.point.x), 0, Float(seat.point.y)]
            prop.root.orientation = simd_quatf(angle: Float(seat.turn), axis: [0, 1, 0])
            room.root.addChild(prop.root)
            props.append(prop)
            var frame = CGRect.null
            for (index, pose) in poses.enumerated() {
                let world = turn.act(pose.position) * seat.size + SIMD3(seat.point.x, 0, seat.point.y), radius = hand.reach(index) * seat.size
                if pose.shadow > 0 { spots.append((world.x, world.z, pose.shadow * seat.size, 1)) }
                guard radius > 0 else { continue }
                for corner in [SIMD3<Double>(-radius, 0, 0), [radius, 0, 0], [0, 0, -radius], [0, 0, radius]] {
                    frame = frame.union(CGRect(origin: lens.screen(world + corner), size: .zero))
                }
            }
            places[seat.item] = frame
        }
        room.set(hollow: false)
        room.set(spots: spots, hollow: false)
        room.set(daylight: night ? 0 : 1)
        renderer.lighting.intensityExponent = room.floorExponent
        room.set(lens: lens)
        return Desk(image: UIImage(cgImage: try await render(renderer, size: size)), places: places)
    }

    private static func frame(_ lens: inout StageLens, around poses: [StagePose], _ hand: any StageHand) {
        for _ in 0..<4 {
            var box = CGRect.null
            for (index, pose) in poses.enumerated() where hand.reach(index) > 0 {
                let radius = hand.reach(index)
                for corner in [lens.right * radius, lens.right * -radius, lens.up * radius, lens.up * -radius] {
                    box = box.union(CGRect(origin: lens.screen(pose.position + corner), size: .zero))
                }
            }
            guard !box.isNull, let middle = lens.ground(CGPoint(x: box.midX, y: box.midY), in: CGSize(width: 1, height: 1), height: lens.look.y) else { return }
            let shift = SIMD3<Double>(middle.x - lens.look.x, 0, middle.y - lens.look.z)
            lens.look += shift
            lens.eye += shift
            lens.halfWidth = min(4.2, max(1.4, lens.halfWidth * max(box.width, box.height) * 1.12))
        }
    }

    private func enter() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func leave() {
        if soiled {
            soiled = false
            room = nil
            renderer = nil
        }
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }

    private func prepared() async throws -> (StageRoom, RealityRenderer) {
        if let room, let renderer { return (room, renderer) }
        let room = try await StageRoom(), renderer = try RealityRenderer()
        guard !soiled else { throw CancellationError() }
        renderer.entities.append(room.root)
        renderer.activeCamera = room.camera
        renderer.lighting.resource = room.environment
        renderer.cameraSettings.colorBackground = .color(StageRoom.ink)
        renderer.cameraSettings.antialiasing = .multisample4X
        self.room = room
        self.renderer = renderer
        return (room, renderer)
    }

    func dismiss() {
        guard !busy else {
            soiled = true
            return
        }
        room = nil
        renderer = nil
    }

    private func render(_ renderer: RealityRenderer, size: CGSize) async throws -> CGImage {
        let width = Int(size.width), height = Int(size.height)
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        plan.usage = [.renderTarget, .shaderRead]
        plan.storageMode = .shared
        guard let texture = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: plan) else { throw StageAssetError.missing("Metal") }
        for _ in 0..<4 {
            guard UIApplication.shared.applicationState != .background else { throw CancellationError() }
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                do { try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: output, onComplete: { _ in done.resume() }) } catch { done.resume(throwing: error) }
            }
        }
        guard UIApplication.shared.applicationState != .background else { throw CancellationError() }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw StageAssetError.unreadable("portrait") }
        return image
    }
}
