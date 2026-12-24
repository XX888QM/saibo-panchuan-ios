import CoreMotion
import RealityKit
import SwiftUI
import UIKit
import simd

struct StageStats: Equatable {
    var rate = 0.0
    var worst = 0.0
    var load = 0.0
    var circles = 0.0
    var knocks = 0
    var drawn = 0
    var heat = ProcessInfo.ThermalState.nominal
}

@MainActor protocol WalnutStageDelegate: AnyObject {
    func stageReady()
    func stageFailed(_ error: Error)
    func stage(pushing: Bool)
    func stage(inspecting: Bool)
    func stage(stats: StageStats)
}

@MainActor final class WalnutStage: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    static let restWindow = 10.0

    weak var delegate: WalnutStageDelegate?
    let feel = WalnutFeel()
    var calm = UIAccessibility.isReduceMotionEnabled
    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    private var renderer: RealityRenderer?
    private var scene: WalnutScene?
    private var rig: PalmRig?
    private var link: CADisplayLink?
    private var lens = StageLens(aspect: 0.46)
    private let motion = CMMotionManager()
    private var gravityHome: SIMD2<Double>?
    private var swayTarget = SIMD2<Double>.zero

    private var finger: UITouch?
    private var lastSample: (point: SIMD2<Double>, time: TimeInterval)?
    private var lastPoint = CGPoint.zero
    private var inspected: Int?
    private var raised = 0.0
    private var viewed = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    private var whirl = SIMD2<Double>.zero
    private var turnedAt = 0.0
    private var lowering = false
    private var shiftedFrom: [SIMD3<Double>]?

    private var lastFrame = 0.0
    private var lastActive = 0.0
    private var inFlight = 0
    private var stale = true
    private var foreground = true
    private var patinaWanted: Double?
    private var patinaBusy = false
    private var failedPatina: Double?
    private var frames = 0
    private var drawn = 0
    private var worst = 0.0
    private var statsAt = 0.0
    private var warmup = 4
    private var script: ((Double) -> Double?)?
    private var scriptEnded: (() -> Void)?
    private var scriptStart = 0.0
    private var scriptPushing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.17, green: 0.20, blue: 0.19, alpha: 1)
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "一对狮子头核桃"
        accessibilityTraits = .allowsDirectInteraction
        accessibilityDirectTouchOptions = .requiresActivation
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "盘一圈") { [weak self] _ in self?.playTurn() ?? false },
            UIAccessibilityCustomAction(name: "拿起来看，或放回去") { [weak self] _ in self?.toggleInspect(0); return true },
        ]
    }

    required init?(coder: NSCoder) { nil }

    func load(patina: Double) async {
        failedPatina = nil
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw WalnutAssetError.missing("Metal") }
            metal.device = device
            metal.pixelFormat = .bgra8Unorm_srgb
            metal.framebufferOnly = false
            metal.maximumDrawableCount = 3
            let renderer = try RealityRenderer()
            let scene = try await WalnutScene(patina: patina)
            renderer.entities.append(scene.root)
            renderer.activeCamera = scene.camera
            renderer.lighting.resource = scene.environment
            renderer.lighting.intensityExponent = 0.9
            renderer.cameraSettings.colorBackground = .color(CGColor(red: 0.17, green: 0.20, blue: 0.19, alpha: 1))
            renderer.cameraSettings.antialiasing = .multisample4X
            self.renderer = renderer
            self.scene = scene
            rig = PalmRig(hulls: scene.walnuts.map { $0.geometry.hull },
                          attitudes: [simd_quatd(angle: 0.45, axis: simd_normalize([1, 0.3, 0.5])) * simd_quatd(angle: 0.9, axis: [0, 1, 0]),
                                      simd_quatd(angle: 1.15, axis: simd_normalize([1, 0.1, -0.4])) * simd_quatd(angle: -0.5, axis: [0, 1, 0])],
                          theta: 0.16)
            feel.age = .init(patina: patina)
            try? feel.load()
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = .init(minimum: 60, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            self.link = link
            stale = true
            link.isPaused = !foreground
            if foreground { startMotion(); feel.wake() }
            lastActive = CACurrentMediaTime()
        } catch {
            failedPatina = patina
            delegate?.stageFailed(error)
        }
    }

    func set(patina: Double) {
        patinaWanted = patina
        feel.age = .init(patina: patina)
        wake()
        applyPatina()
    }

    private func applyPatina() {
        guard !patinaBusy, foreground, scene != nil, patinaWanted != nil else { return }
        patinaBusy = true
        Task {
            while foreground, let next = patinaWanted {
                patinaWanted = nil
                do {
                    for walnut in scene?.walnuts ?? [] { try await walnut.apply(next) { [weak self] in self?.foreground == true } }
                } catch {
                    if patinaWanted == nil { patinaWanted = next }
                    if !(error is CancellationError) { break }
                }
                stale = true
            }
            patinaBusy = false
        }
    }

    func set(foreground: Bool) {
        self.foreground = foreground
        if foreground {
            stale = true
            inFlight = 0
            wake()
            if scene != nil { feel.wake() } else if let patina = failedPatina { Task { await load(patina: patina) } }
            applyPatina()
        } else {
            release(cancelled: true)
            rig?.halt()
            link?.isPaused = true
            stopMotion()
            feel.sleep()
        }
    }

    func run(script: @escaping (Double) -> Double?, ended: (() -> Void)? = nil) {
        stopScript()
        self.script = script
        scriptEnded = ended
        scriptStart = CACurrentMediaTime()
        wake()
    }

    func stopScript() {
        guard script != nil else { return }
        script = nil
        if scriptPushing {
            scriptPushing = false
            rig?.end()
            delegate?.stage(pushing: false)
        }
        let ended = scriptEnded
        scriptEnded = nil
        ended?()
    }

    private func playTurn() -> Bool {
        guard inspected == nil else { return false }
        run(script: { $0 < 2 ? 2 * .pi * 0.5 : nil })
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.screen.nativeScale ?? traitCollection.displayScale
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        lens.aspect = bounds.width / bounds.height
        stale = true
        wake()
    }

    private func wake() {
        lastActive = CACurrentMediaTime()
        guard foreground, let link else { return }
        startMotion()
        guard link.isPaused || link.preferredFrameRateRange.preferred != 60 else { return }
        link.preferredFrameRateRange = .init(minimum: 60, maximum: 60, preferred: 60)
        if link.isPaused { lastFrame = 0; link.isPaused = false }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard foreground, let scene, rig != nil else { return }
        let now = link.timestamp
        let dt = lastFrame == 0 ? 1.0 / 60 : min(0.05, max(0, now - lastFrame))
        if lastFrame != 0, link.preferredFrameRateRange.preferred == 60 { worst = max(worst, now - lastFrame) }
        lastFrame = now
        runScript(now, dt)

        let moving = simulate(dt)
        let raising = advanceInspection(dt)
        let swaying = advanceSway(dt)
        let busy = moving || raising || patinaBusy
        if busy { wake() }
        if busy || swaying || stale || warmup > 0 { draw(scene, dt) }
        report(now)

        let idle = CACurrentMediaTime() - lastActive
        if idle > Self.restWindow {
            stopMotion()
            feel.sleep()
            link.isPaused = true
        } else if idle > 0.6, link.preferredFrameRateRange.preferred == 60 {
            link.preferredFrameRateRange = .init(minimum: 20, maximum: 30, preferred: 30)
        }
    }

    private func simulate(_ dt: Double) -> Bool {
        guard rig?.isStill == false else {
            feel.track(spin: 0, dt: dt)
            return false
        }
        let steps = max(1, Int((dt * 240).rounded()))
        for _ in 0..<steps {
            for contact in rig?.step(dt / Double(steps)) ?? [] { feel.play(contact) }
        }
        feel.track(spin: rig?.spin ?? 0, dt: dt)
        return true
    }

    private func draw(_ scene: WalnutScene, _ dt: Double) {
        guard let renderer, let rig, inFlight < 2, metal.drawableSize.width > 0, let drawable = metal.nextDrawable() else { return }
        scene.set(lens: lens)
        let rise = 1 - pow(1 - raised, 3), reach = pow(raised, 3)
        for index in 0..<2 {
            let pose = rig.pose(index)
            var place = pose.position
            if index == inspected {
                let near = lens.position + lens.forward * 6.6
                let base = pose.position
                place = [base.x + (near.x - base.x) * reach, base.y + (near.y - base.y) * rise, base.z + (near.z - base.z) * reach]
            } else if let from = shiftedFrom {
                place += (from[index] - pose.position) * raised
            }
            scene.set(walnut: index, position: place, attitude: index == inspected ? viewed : pose.attitude)
            scene.set(contact: index, x: pose.position.x, z: pose.position.z, strength: index == inspected ? 1 - rise : 1)
        }
        do {
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
            nonisolated(unsafe) let shown = drawable
            inFlight += 1
            try renderer.updateAndRender(deltaTime: dt, cameraOutput: output, whenScheduled: { _ in shown.present() }, onComplete: { [weak self] _ in
                Task { @MainActor in self.map { $0.inFlight = max(0, $0.inFlight - 1) } }
            })
            stale = false
            frames += 1
            drawn += 1
            if warmup > 0 {
                warmup -= 1
                if warmup == 0 { delegate?.stageReady() }
            }
        } catch {
            inFlight = max(0, inFlight - 1)
            delegate?.stageFailed(error)
        }
    }

    private func report(_ now: Double) {
        if statsAt == 0 { statsAt = now }
        guard now - statsAt >= 1 else { return }
        delegate?.stage(stats: StageStats(rate: Double(frames) / (now - statsAt), worst: worst * 1000, load: Self.processorLoad(), circles: rig?.circles ?? 0, knocks: rig?.knocks ?? 0, drawn: drawn, heat: ProcessInfo.processInfo.thermalState))
        frames = 0
        worst = 0
        statsAt = now
    }

    private func runScript(_ now: Double, _ dt: Double) {
        guard let script else { return }
        let elapsed = CACurrentMediaTime() - scriptStart
        guard let speed = script(elapsed) else {
            stopScript()
            return
        }
        if speed == 0 {
            if scriptPushing { scriptPushing = false; rig?.end() }
        } else {
            if !scriptPushing { scriptPushing = true; feel.wake(); rig?.begin(); delegate?.stage(pushing: true) }
            rig?.push(speed * dt, dt: dt)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard finger == nil, let touch = touches.first, rig != nil else { return }
        wake()
        feel.wake()
        let point = touch.location(in: self)
        if touch.tapCount == 2, let hit = inspected ?? walnut(at: point) {
            toggleInspect(hit)
            return
        }
        finger = touch
        lastPoint = point
        whirl = .zero
        if inspected == nil {
            lastSample = lens.ground(point, in: bounds.size).map { ($0, touch.timestamp) }
            stopScript()
            rig?.begin()
            if walnut(at: point) != nil { feel.touch() }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let finger, touches.contains(finger) else { return }
        wake()
        feel.wake()
        if inspected != nil {
            guard !lowering else { return }
            let point = finger.location(in: self)
            let shift = SIMD2<Double>(point.x - lastPoint.x, point.y - lastPoint.y) / (bounds.width * 0.36)
            lastPoint = point
            turnView(shift)
            whirl += (shift * 60 - whirl) * 0.4
            turnedAt = finger.timestamp
            return
        }
        for sample in event?.coalescedTouches(for: finger) ?? [finger] {
            guard let point = lens.ground(sample.location(in: self), in: bounds.size) else { continue }
            if let last = lastSample {
                let elapsed = sample.timestamp - last.time
                guard elapsed > 0 else { continue }
                rig?.push(PalmRig.turn(from: last.point, to: point), dt: elapsed)
            }
            lastSample = (point, sample.timestamp)
        }
        if simd_length(SIMD2<Double>(finger.location(in: self).x - lastPoint.x, finger.location(in: self).y - lastPoint.y)) > 6 { delegate?.stage(pushing: true) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let finger, touches.contains(finger) else { return }
        if inspected != nil, finger.timestamp - turnedAt > 0.08 { whirl = .zero }
        release(cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let finger, touches.contains(finger) else { return }
        release(cancelled: true)
    }

    private func release(cancelled: Bool) {
        finger = nil
        lastSample = nil
        if cancelled { whirl = .zero }
        rig?.end()
        delegate?.stage(pushing: false)
    }

    private func walnut(at point: CGPoint) -> Int? {
        guard let rig else { return nil }
        let direction = lens.ray(point, in: bounds.size), origin = lens.position
        let hits = (0..<2).compactMap { index -> (Int, Double)? in
            let offset = rig.pose(index).position - origin, along = simd_dot(offset, direction)
            return simd_length(offset - direction * along) < 1.25 ? (index, along) : nil
        }
        return hits.min { $0.1 < $1.1 }?.0
    }

    func toggleInspect(_ index: Int) {
        guard let rig else { return }
        wake()
        if inspected == nil {
            self.rig?.halt()
            viewed = rig.pose(index).attitude
            whirl = .zero
            inspected = index
            lowering = false
            delegate?.stage(inspecting: true)
        } else if !lowering, let index = inspected {
            lowering = true
            whirl = .zero
            shiftedFrom = (0..<2).map { rig.pose($0).position }
            self.rig?.place(viewed, walnut: index)
            delegate?.stage(inspecting: false)
        }
        feel.touch()
    }

    private func advanceInspection(_ dt: Double) -> Bool {
        guard let index = inspected else { return false }
        let goal = lowering ? 0.0 : 1.0
        let step = calm ? 1 : dt / 0.34
        let before = raised
        raised = goal > raised ? min(goal, raised + step) : max(goal, raised - step)
        if finger == nil, simd_length(whirl) > 0.02 {
            turnView(whirl * dt)
            whirl *= exp(-dt * 2.6)
        } else if finger == nil {
            whirl = .zero
        }
        if lowering, raised == 0 {
            inspected = nil
            shiftedFrom = nil
            lowering = false
            feel.play(.init(kind: .knock, strength: 0.16, walnut: index))
            stale = true
            if let finger {
                lastSample = nil
                lastPoint = finger.location(in: self)
                rig?.begin()
            }
            return true
        }
        return raised != before || simd_length(whirl) > 0 || goal != raised
    }

    private func turnView(_ shift: SIMD2<Double>) {
        let spin = simd_quatd(angle: shift.x * 0.9, axis: lens.up) * simd_quatd(angle: shift.y * 0.9, axis: lens.right)
        viewed = simd_normalize(spin * viewed)
        stale = true
    }

    private func startMotion() {
        guard !calm, !ProcessInfo.processInfo.isLowPowerModeEnabled, motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        gravityHome = nil
        motion.startDeviceMotionUpdates()
    }

    private func stopMotion() {
        motion.stopDeviceMotionUpdates()
    }

    private func advanceSway(_ dt: Double) -> Bool {
        guard let gravity = motion.deviceMotion?.gravity else { return false }
        let tilt = SIMD2<Double>(gravity.x, gravity.y)
        let home = gravityHome ?? tilt
        gravityHome = home + (tilt - home) * (1 - exp(-dt / 5))
        let limit = 0.26
        let lean = simd_clamp(tilt - home, SIMD2(repeating: -limit), SIMD2(repeating: limit)) / limit * 0.07
        if simd_length(lean - swayTarget) > 0.0065 || finger != nil { swayTarget = lean }
        let gapped = swayTarget - lens.sway
        guard simd_length(gapped) > 0.0008 else { return false }
        lens.sway += gapped * (1 - exp(-dt / 0.10))
        return true
    }

    private static func processorLoad() -> Double {
        var threads: thread_act_array_t?
        var count = mach_msg_type_number_t()
        guard task_threads(mach_task_self_, &threads, &count) == KERN_SUCCESS, let threads else { return 0 }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: threads), vm_size_t(Int(count) * MemoryLayout<thread_t>.stride)) }
        var total = 0.0
        for index in 0..<Int(count) {
            var info = thread_basic_info()
            var size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { thread_info(threads[index], thread_flavor_t(THREAD_BASIC_INFO), $0, &size) }
            }
            if result == KERN_SUCCESS, info.flags & TH_FLAGS_IDLE == 0 { total += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100 }
            mach_port_deallocate(mach_task_self_, threads[index])
        }
        return total
    }
}
