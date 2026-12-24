import CoreMotion
import RealityKit
import UIKit
import simd

@available(iOS 18, *)
@MainActor protocol StageDelegate: AnyObject {
    func stage(shown subject: StageSubject)
    func stage(failed error: Error)
    func stage(touching: Bool)
    func stage(turned degrees: Double, beads: Int)
    func stage(inspecting: Bool)
    func stageTapped()
}

@available(iOS 18, *)
@MainActor final class StageView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    static let restWindow = 10.0

    weak var delegate: StageDelegate?
    let feel = StageFeel()
    private var calm: Bool { UIAccessibility.isReduceMotionEnabled }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    private var renderer: RealityRenderer?
    private var room: StageRoom?
    private var prop: StageProp?
    private var hand: (any StageHand)?
    private var kept: [StageProp] = []
    private var link: CADisplayLink?
    private var lens = StageLens(aspect: 0.46)
    private let motion = CMMotionManager()
    private var gravityHome: SIMD2<Double>?
    private var swayTarget = SIMD2<Double>.zero

    private var finger: UITouch?
    private var lastSample: (point: SIMD2<Double>, time: TimeInterval)?
    private var lastPoint = CGPoint.zero
    private var firstPoint = CGPoint.zero
    private var announced = false
    private var reported = 0.0

    private var inspected: Int?
    private var raised = 0.0
    private var viewed = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    private var tilt = SIMD2<Double>.zero
    private var whirl = SIMD2<Double>.zero
    private var turnedAt = 0.0
    private var lowering = false
    private var shiftedFrom: [StagePose]?

    private var wanted: (subject: StageSubject, patina: Double)?
    private var loading = false
    private var night = false
    private var light = 1.0
    private var lastFrame = 0.0
    private var lastActive = 0.0
    private var inFlight = 0
    private var stale = true
    private var foreground = true
    private var covered = false
    private var epoch = 0
    private var patinaWanted: Double?
    private var patinaBusy = false
    private var warmup = 0
    private var veil = 0.0
    private var leaving = false
    private var script: ((Double) -> Double?)?
    private var scriptStart = 0.0
    private var scriptPushing = false

    private var awake: Bool { foreground && !covered }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(cgColor: StageRoom.ink)
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .allowsDirectInteraction
        accessibilityDirectTouchOptions = .requiresActivation
        accessibilityIdentifier = "stage"
    }

    required init?(coder: NSCoder) { nil }

    func show(_ subject: StageSubject, patina: Double) {
        if let prop, prop.subject == subject, wanted == nil, !loading {
            set(patina: patina)
            return
        }
        wanted = (subject, patina)
        leaving = true
        wake()
        guard !loading else { return }
        loading = true
        Task {
            while let next = wanted, foreground {
                wanted = nil
                do { try await mount(next.subject, patina: next.patina) } catch {
                    guard wanted == nil else { continue }
                    if error is CancellationError || !foreground { wanted = next } else { delegate?.stage(failed: error) }
                }
            }
            loading = false
        }
    }

    private func mount(_ subject: StageSubject, patina: Double) async throws {
        clear()
        let room = try await prepared(), started = epoch
        async let sound: Void = feel.use(subject.recipe)
        let next: StageProp
        if let old = kept.first(where: { $0.subject == subject }) {
            next = old
            if abs(old.patina - patina) > 0.002 { try await old.apply(patina) { [weak self] in self?.foreground == true } }
        } else {
            next = try await StageProp(subject, patina: patina)
            next.light(from: room.window)
        }
        await sound
        while veil > 0, prop != nil, awake, link?.isPaused == false { try await Task.sleep(for: .milliseconds(16)) }
        guard started == epoch else { throw CancellationError() }
        guard wanted == nil else { return }
        settleHands()
        patinaWanted = nil
        kept.removeAll { $0 === next }
        kept.append(next)
        if kept.count > 2 { kept.removeFirst() }
        prop?.root.removeFromParent()
        prop = next
        hand = next.hand()
        reported = 0
        if let finger {
            lastSample = nil
            announced = false
            lastPoint = finger.location(in: self)
            firstPoint = lastPoint
            hand?.begin(at: nil)
        }
        room.root.addChild(next.root)
        room.set(hollow: next.hollow)
        feel.age = .init(patina: patina)
        warmup = 4
        veil = 0
        leaving = false
        stale = true
        wake()
    }

    private func prepared() async throws -> StageRoom {
        if let room { return room }
        let started = epoch
        guard let device = MTLCreateSystemDefaultDevice() else { throw StageAssetError.missing("Metal") }
        metal.device = device
        metal.pixelFormat = .bgra8Unorm_srgb
        metal.framebufferOnly = false
        metal.maximumDrawableCount = 3
        let renderer = try RealityRenderer()
        let room = try await StageRoom()
        guard started == epoch else { throw CancellationError() }
        renderer.entities.append(room.root)
        renderer.activeCamera = room.camera
        renderer.lighting.resource = room.environment
        renderer.cameraSettings.colorBackground = .color(StageRoom.ink)
        renderer.cameraSettings.antialiasing = .multisample4X
        self.renderer = renderer
        self.room = room
        light = night ? 0 : 1
        room.set(daylight: light)
        renderer.lighting.intensityExponent = room.floorExponent
        feel.prepare()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = .init(minimum: 60, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        link.isPaused = true
        self.link = link
        return room
    }

    private func clear() {
        release(cancelled: true)
        settleHands()
    }

    private func settleHands() {
        stopScript()
        hand?.halt()
        inspected = nil
        raised = 0
        tilt = .zero
        lowering = false
        shiftedFrom = nil
        delegate?.stage(inspecting: false)
    }

    func set(patina: Double) {
        guard let prop, !leaving, !loading, abs(prop.patina - patina) > (prop.subject.item == .woodenFish ? 0.02 : 0.002) || patinaWanted != nil else { return }
        patinaWanted = patina
        feel.age = .init(patina: patina)
        applyPatina()
    }

    private func applyPatina() {
        guard !patinaBusy, foreground, prop != nil, patinaWanted != nil else { return }
        patinaBusy = true
        wake()
        Task {
            while foreground, let next = patinaWanted, let prop {
                patinaWanted = nil
                do { try await prop.apply(next) { [weak self] in self?.foreground == true } } catch {
                    if patinaWanted == nil { patinaWanted = next }
                    break
                }
                stale = true
            }
            patinaBusy = false
        }
    }

    func set(night: Bool) {
        guard self.night != night else { return }
        self.night = night
        wake()
    }

    func set(foreground: Bool) {
        guard self.foreground != foreground else { return }
        self.foreground = foreground
        if !foreground { epoch += 1 }
        if foreground {
            inFlight = 0
            resume()
            if let wanted { show(wanted.subject, patina: wanted.patina) }
            applyPatina()
        } else {
            suspend()
        }
    }

    func set(covered: Bool) {
        guard self.covered != covered else { return }
        self.covered = covered
        if covered { suspend() } else if foreground { resume() }
    }

    private func resume() {
        stale = true
        wake()
        if awake { rouse() }
    }

    private func rouse() {
        if let prop, prop.subject.item != .woodenFish { feel.wake() }
    }

    func close() {
        set(foreground: false)
        wanted = nil
        link?.invalidate()
        link = nil
        kept = []
        prop = nil
        hand = nil
        renderer = nil
        room = nil
    }

    private func suspend() {
        release(cancelled: true)
        stopScript()
        hand?.halt()
        link?.isPaused = true
        stopMotion()
        feel.sleep()
    }

    func run(script: @escaping (Double) -> Double?) {
        stopScript()
        self.script = script
        scriptStart = CACurrentMediaTime()
        wake()
    }

    private func stopScript() {
        guard script != nil else { return }
        script = nil
        if scriptPushing {
            scriptPushing = false
            hand?.end()
            delegate?.stage(touching: false)
        }
    }

    func playTurn() -> Bool {
        guard inspected == nil, !leaving, prop != nil, prop?.subject.item != .woodenFish else { return false }
        run(script: { $0 < 2 ? 2 * .pi * 0.5 : nil })
        return true
    }

    func strike() {
        hand?.strike()
        wake()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(3, window?.screen.nativeScale ?? traitCollection.displayScale)
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let drop = max(0, 870 - bounds.height) / 100 * 0.55
        lens.aspect = bounds.width / bounds.height
        lens.halfWidth = StageLens.reach * max(1, lens.aspect / StageLens.tall)
        lens.look = StageLens(aspect: 1).look + [0, 0, drop]
        lens.eye = StageLens(aspect: 1).eye + [0, 0, drop]
        stale = true
        wake()
    }

    private func wake() {
        lastActive = CACurrentMediaTime()
        guard awake, prop != nil, let link else { return }
        startMotion()
        guard link.isPaused || link.preferredFrameRateRange.preferred != 60 else { return }
        link.preferredFrameRateRange = .init(minimum: 60, maximum: 60, preferred: 60)
        if link.isPaused { lastFrame = 0; link.isPaused = false }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard awake, let room, prop != nil else { return }
        let now = link.timestamp
        let dt = lastFrame == 0 ? 1.0 / 60 : min(0.05, max(0, now - lastFrame))
        lastFrame = now
        runScript(dt)

        let moving = simulate(dt)
        let raising = advanceInspection(dt)
        let swaying = advanceSway(dt)
        let dawning = advanceLight(dt, room)
        let veiling = advanceVeil(dt)
        let busy = moving || raising || dawning || veiling || patinaBusy || warmup > 0
        if busy { wake() }
        if busy || swaying || stale { draw(room, dt) }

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
        guard let before = hand, !before.isStill else {
            feel.track(spin: 0, dt: dt)
            return false
        }
        let steps = max(1, Int((dt * 240).rounded()))
        for _ in 0..<steps {
            for contact in hand?.step(dt / Double(steps)) ?? [] { feel.play(contact) }
        }
        guard let after = hand else { return false }
        feel.track(spin: after.spin, dt: dt)
        let beads = hand?.takePassed() ?? 0, degrees = after.turned - reported
        reported = after.turned
        if degrees > 0 || beads > 0 { delegate?.stage(turned: max(0, degrees), beads: beads) }
        return true
    }

    private func advanceLight(_ dt: Double, _ room: StageRoom) -> Bool {
        let goal = night ? min(1, raised) : 1
        guard light != goal else { return false }
        light = goal > light ? min(goal, light + dt / 0.35) : max(goal, light - dt / 0.35)
        room.set(daylight: light)
        renderer?.lighting.intensityExponent = room.floorExponent
        return true
    }

    private func advanceVeil(_ dt: Double) -> Bool {
        let goal = leaving ? 0.0 : 1.0
        guard veil != goal, leaving || warmup == 0 else { return false }
        veil = calm ? goal : (goal > veil ? min(goal, veil + dt / 0.30) : max(goal, veil - dt / 0.16))
        return true
    }

    private func poses() -> (all: [StagePose], loft: Double) {
        guard let hand else { return ([], 0) }
        var all = hand.poses()
        guard let index = inspected, index < all.count else { return (all, 0) }
        let near = lens.position + lens.forward * hand.closeness
        if hand.gathered {
            let ease = raised * raised * (3 - 2 * raised), pivot = all[index].position
            let center = pivot + (near - pivot) * ease
            let along = all[index].attitude.act([0, 1, 0]), flat = simd_quatd(from: along, to: simd_normalize(lens.right * 0.94 + lens.up * 0.34))
            let turn = simd_slerp(simd_quatd(ix: 0, iy: 0, iz: 0, r: 1), simd_quatd(angle: tilt.x, axis: lens.up) * simd_quatd(angle: tilt.y, axis: lens.right) * flat, ease)
            for part in all.indices {
                all[part].position = center + turn.act(all[part].position - pivot)
                all[part].attitude = turn * all[part].attitude
            }
            return (all, ease)
        }
        let rise = 1 - pow(1 - raised, 3), reach = pow(raised, 3)
        if let from = shiftedFrom {
            for part in all.indices where part != index && part < from.count { all[part].position += (from[part].position - all[part].position) * raised }
        }
        let base = all[index].position
        all[index].position = [base.x + (near.x - base.x) * reach, base.y + (near.y - base.y) * rise, base.z + (near.z - base.z) * reach]
        all[index].attitude = lowering ? simd_slerp(all[index].attitude, viewed, raised) : viewed
        return (all, rise)
    }

    private func draw(_ room: StageRoom, _ dt: Double) {
        guard let renderer, let prop, let hand, inFlight < 2, metal.drawableSize.width > 0, let drawable = metal.nextDrawable() else { return }
        room.set(lens: lens)
        let rest = hand.poses(), (all, loft) = poses()
        prop.set(poses: all, scale: hand.scale)
        prop.set(veil: veil)
        room.set(spots: rest.enumerated().compactMap { index, pose in
            guard pose.shadow > 0 else { return nil }
            return (pose.position.x, pose.position.z, pose.shadow, (hand.gathered || index == inspected ? 1 - loft : 1) * veil)
        }, hollow: prop.hollow)
        do {
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
            nonisolated(unsafe) let shown = drawable
            inFlight += 1
            try renderer.updateAndRender(deltaTime: dt, cameraOutput: output, whenScheduled: { _ in shown.present() }, onComplete: { [weak self] _ in
                Task { @MainActor in self.map { $0.inFlight = max(0, $0.inFlight - 1) } }
            })
            stale = false
            if warmup > 0 {
                warmup -= 1
                if warmup == 0 { delegate?.stage(shown: prop.subject) }
            }
        } catch {
            inFlight = max(0, inFlight - 1)
            link?.isPaused = true
            delegate?.stage(failed: error)
        }
    }

    private func runScript(_ dt: Double) {
        guard let script else { return }
        guard let speed = script(CACurrentMediaTime() - scriptStart) else {
            stopScript()
            return
        }
        if speed == 0 {
            if scriptPushing { scriptPushing = false; hand?.end() }
        } else {
            if !scriptPushing { scriptPushing = true; rouse(); hand?.begin(at: nil); delegate?.stage(touching: true) }
            hand?.drive(speed, dt: dt)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard finger == nil, let touch = touches.first, let hand, prop != nil else { return }
        wake()
        rouse()
        let point = touch.location(in: self)
        guard !leaving else {
            finger = touch
            return
        }
        if prop?.subject.item == .woodenFish {
            if hit(point) != nil { delegate?.stageTapped() }
            return
        }
        if touch.tapCount == 2, let part = inspected ?? hit(point) {
            toggleInspect(part)
            return
        }
        finger = touch
        announced = false
        lastPoint = point
        firstPoint = point
        whirl = .zero
        if inspected == nil {
            let ground = lens.ground(point, in: bounds.size, height: hand.plane)
            lastSample = ground.map { ($0, touch.timestamp) }
            stopScript()
            self.hand?.begin(at: ground)
            if hit(point) != nil { feel.touch() }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let finger, touches.contains(finger), !leaving, let plane = hand?.plane else { return }
        wake()
        rouse()
        let place = finger.location(in: self)
        if inspected != nil {
            guard !lowering else { return }
            let shift = SIMD2<Double>(place.x - lastPoint.x, place.y - lastPoint.y) / (bounds.width * 0.36)
            lastPoint = place
            turnView(shift)
            whirl += (shift * 60 - whirl) * 0.4
            turnedAt = finger.timestamp
            return
        }
        for sample in event?.coalescedTouches(for: finger) ?? [finger] {
            guard let point = lens.ground(sample.location(in: self), in: bounds.size, height: plane) else { continue }
            if let last = lastSample {
                let elapsed = sample.timestamp - last.time
                guard elapsed > 0 else { continue }
                hand?.push(from: last.point, to: point, dt: elapsed)
            }
            lastSample = (point, sample.timestamp)
        }
        if !announced, hypot(place.x - firstPoint.x, place.y - firstPoint.y) > 6 {
            announced = true
            delegate?.stage(touching: true)
        }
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
        let held = finger != nil
        finger = nil
        lastSample = nil
        if cancelled { whirl = .zero }
        if held {
            hand?.end()
            delegate?.stage(touching: false)
        }
    }

    private func hit(_ point: CGPoint) -> Int? {
        guard let hand else { return nil }
        let direction = lens.ray(point, in: bounds.size), origin = lens.position
        let hits = hand.poses().enumerated().compactMap { index, pose -> (Int, Double)? in
            let offset = pose.position - origin, along = simd_dot(offset, direction), miss = simd_length(offset - direction * along)
            return miss < hand.reach(index) ? (index, hand.gathered ? miss : along) : nil
        }
        return hits.min { $0.1 < $1.1 }?.0
    }

    func toggleInspect(_ part: Int = 0) {
        guard let hand, !leaving else { return }
        wake()
        if inspected == nil {
            guard prop?.subject.item != .woodenFish else { return }
            stopScript()
            self.hand?.halt()
            let poses = self.hand?.poses() ?? []
            guard part < poses.count else { return }
            viewed = poses[part].attitude
            whirl = .zero
            tilt = .zero
            inspected = part
            lowering = false
            delegate?.stage(inspecting: true)
        } else if !lowering, let part = inspected {
            lowering = true
            whirl = .zero
            if !hand.gathered {
                shiftedFrom = hand.poses()
                self.hand?.settle(viewed, part: part)
            }
            delegate?.stage(inspecting: false)
        }
        feel.touch()
    }

    private func advanceInspection(_ dt: Double) -> Bool {
        guard let part = inspected else { return false }
        let goal = lowering ? 0.0 : 1.0
        let step = calm ? 1 : dt / (hand?.gathered == true ? 0.5 : 0.34)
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
            feel.play(.init(kind: .knock, strength: 0.16, walnut: part & 1))
            stale = true
            if let finger {
                lastSample = nil
                lastPoint = finger.location(in: self)
                firstPoint = lastPoint
                hand?.begin(at: nil)
            }
            return true
        }
        return raised != before || simd_length(whirl) > 0 || goal != raised
    }

    private func turnView(_ shift: SIMD2<Double>) {
        if hand?.gathered == true {
            hand?.roll(shift.y * 1.5)
            tilt.x = min(0.7, max(-0.7, tilt.x + shift.x * 0.9))
        } else {
            let spin = simd_quatd(angle: shift.x * 0.9, axis: lens.up) * simd_quatd(angle: shift.y * 0.9, axis: lens.right)
            viewed = simd_normalize(spin * viewed)
        }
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
        let lean = SIMD2<Double>(gravity.x, gravity.y)
        let home = gravityHome ?? lean
        gravityHome = home + (lean - home) * (1 - exp(-dt / 5))
        let limit = 0.26
        let shift = simd_clamp(lean - home, SIMD2(repeating: -limit), SIMD2(repeating: limit)) / limit * 0.07
        if simd_length(shift - swayTarget) > 0.0065 || finger != nil { swayTarget = shift }
        let left = swayTarget - lens.sway
        guard simd_length(left) > 0.0008 else { return false }
        lens.sway += left * (1 - exp(-dt / 0.10))
        return true
    }
}
