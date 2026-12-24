import SwiftUI

extension GameState {
    var sceneFrame: GameSceneFrame {
        GameSceneFrame(item: item, blend: blend, theta: sceneAngle, cordStretch: sceneCordStretch,
                       grip: sceneGrip, gripPressure: sceneGripPressure, warmth: warmth, material: strandMaterial, walnuts: walnuts,
                       collisionGlow: collisionGlow, patinaFlow: patinaFlow,
                       woodenFishStrikeElapsed: woodenFishStrikeElapsed)
    }

    func drawScene(in context: GraphicsContext, size: CGSize) {
        sceneFrame.drawScene(in: context, size: size)
    }
}

struct GameSceneFrame: Equatable {
    let item: Item
    let blend: Double
    let theta: Double
    let cordStretch: Double
    let grip: SandalwoodGrip?
    let gripPressure: Double
    let warmth: Double
    let material: BeadMaterial
    let walnuts: WalnutPhysics
    let collisionGlow: Double
    let patinaFlow: Double
    let woodenFishStrikeElapsed: Double

    func drawScene(in context: GraphicsContext, size: CGSize) {
        drawPalmWarmth(in: context, size: size)
        var grounded = context
        grounded.addFilter(.shadow(color: PatinaStyle.shadow.opacity(0.20), radius: 16, x: 0, y: 12))
        grounded.drawLayer { layer in drawItem(in: layer, size: size) }
    }

    private func drawItem(in context: GraphicsContext, size: CGSize) {
        switch item {
        case .walnut:
            drawWalnuts(in: context, size: size)
        case .sandalwood:
            drawString(in: context, size: size)
        case .olivePit, .bodhi:
            drawBracelet(in: context, size: size, assetName: item.assetName)
        case .vajra:
            drawVajra(in: context, size: size)
        case .hulu:
            drawHulu(in: context, size: size)
        case .woodenFish:
            drawWoodenFish(in: context, size: size)
        }
    }

    private func drawWalnuts(in context: GraphicsContext, size: CGSize) {
        var walnuts = walnuts
        let radius = size.width * 0.185
        let center = CGPoint(x: size.width / 2, y: size.height * 0.55)
        walnuts.cx = center.x
        walnuts.cy = center.y
        walnuts.walnutRadius = radius
        walnuts.orbitRadius = radius * 0.93
        let names = ["WalnutLionheadA", "WalnutLionheadB"]
        let poses = walnuts.walnuts.enumerated().sorted { $0.element.y < $1.element.y }
        let speedFactor = min(1, max(0, (abs(walnuts.speed) - 160) / 560))

        if speedFactor > 0 {
            let direction = walnuts.speed >= 0 ? 1.0 : -1.0
            for layer in stride(from: 2, through: 1, by: -1) {
                let opacity = 0.055 + Double(2 - layer) * 0.055
                let distance = radius * Double(layer) * 0.14 * speedFactor
                for pose in poses {
                    let dx = pose.element.x - center.x
                    let dy = pose.element.y - center.y
                    let length = max(1, hypot(dx, dy))
                    let trailCenter = CGPoint(
                        x: pose.element.x + direction * dy / length * distance,
                        y: pose.element.y - direction * dx / length * distance
                    )
                    drawWalnut(
                        in: context,
                        center: trailCenter,
                        radius: radius,
                        rotation: pose.element.rotation,
                        assetName: names[pose.offset],
                        opacity: opacity
                    )
                }
            }
        }
        for pose in poses {
            drawWalnut(
                in: context,
                center: CGPoint(x: pose.element.x, y: pose.element.y),
                radius: radius,
                rotation: pose.element.rotation,
                assetName: names[pose.offset]
            )
        }
        drawCollisionGlow(in: context, center: center)
    }

    private func drawWalnut(in context: GraphicsContext, center: CGPoint, radius: Double, rotation: Double, assetName: String, opacity: Double = 1) {
        drawImage(in: context, assetName: assetName, center: center, size: CGSize(width: radius * 2.02, height: radius * 2.02), rotation: rotation, opacity: opacity)
    }

    private func drawString(in context: GraphicsContext, size: CGSize) {
        let bounds = BeadMotion.strandBounds(in: size)
        let window = BeadMotion.beadWindow(in: bounds)
        var tinted = context
        tinted.addFilter(.colorMultiply(item.patinaTint(blend: blend)))
        let image = tinted.resolve(Image(item.assetName))

        var loop = tinted
        loop.clip(to: Path(CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: window.minY - bounds.minY)))
        loop.draw(image, in: bounds)

        let tasselY = window.maxY
        var tassel = tinted
        if material == .sandalwood, cordStretch != 0 {
            tassel.translateBy(x: bounds.midX, y: tasselY)
            tassel.rotate(by: .degrees(cordStretch * 0.76))
            tassel.translateBy(x: -bounds.midX, y: -tasselY)
        }
        tassel.clip(to: Path(CGRect(x: bounds.minX, y: tasselY, width: bounds.width, height: bounds.maxY - tasselY)))
        tassel.draw(image, in: bounds)

        let poses = BeadMotion.poses(theta: theta, stretch: cordStretch, grip: grip, pressure: gripPressure, in: window)
        drawStringCord(in: context, poses: poses, color: PatinaStyle.ink.opacity(0.24))
        for pose in poses.sorted(by: { $0.depth < $1.depth }) {
            drawSandalwoodBead(in: context, pose: pose, woodTexture: image)
        }
        drawStringPatinaFlow(in: context, poses: poses)
    }

    private func drawStringCord(in context: GraphicsContext, poses: [BeadPose], color: Color) {
        guard let first = poses.first else { return }
        var cord = Path()
        cord.move(to: first.center)
        for pose in poses.dropFirst() { cord.addLine(to: pose.center) }
        cord.closeSubpath()
        context.stroke(cord, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
    }

    private func drawSandalwoodBead(in context: GraphicsContext, pose: BeadPose, woodTexture: GraphicsContext.ResolvedImage) {
        let circle = CGRect(
            x: pose.center.x - pose.diameter / 2,
            y: pose.center.y - pose.diameter / 2,
            width: pose.diameter,
            height: pose.diameter
        )
        if material == .sandalwood {
            BeadPainter.drawRollingWood(in: context, circle: circle, image: woodTexture, blend: blend, pose: pose)
        } else {
            BeadPainter.draw(in: context, circle: circle, material: material, blend: blend, opacity: pose.opacity)
        }
        var shine = context
        shine.clip(to: Path(ellipseIn: circle))
        shine.opacity = pose.opacity
        drawSheen(in: shine, rect: circle)
    }

    private func drawBracelet(in context: GraphicsContext, size: CGSize, assetName: String) {
        let diameter = size.width * 0.63
        drawImage(in: context, assetName: assetName, center: CGPoint(x: size.width / 2, y: size.height * 0.55), size: CGSize(width: diameter, height: diameter), rotation: theta + cordStretch * 0.8)
    }

    private func drawVajra(in context: GraphicsContext, size: CGSize) {
        let diameter = size.width * 0.66
        drawImage(
            in: context,
            assetName: Item.vajra.assetName,
            center: CGPoint(x: size.width / 2, y: size.height * 0.55),
            size: CGSize(width: diameter, height: diameter * 0.84),
            rotation: theta + cordStretch * 0.8
        )
    }

    private func drawHulu(in context: GraphicsContext, size: CGSize) {
        let pulse = sin(theta * .pi / 180)
        let center = CGPoint(x: size.width / 2 + pulse * size.width * 0.018, y: size.height * 0.55)
        let height = size.width * 0.72
        drawImage(
            in: context,
            assetName: Item.hulu.assetName,
            center: center,
            size: CGSize(width: height * 0.68, height: height),
            rotation: pulse * 4
        )
    }

    private func drawWoodenFish(in context: GraphicsContext, size: CGSize) {
        let bodyWidth = size.width * 0.72
        let bodyHeight = bodyWidth * 1214 / 1295
        let bodyCenter = CGPoint(x: size.width / 2, y: size.height * 0.55)

        var fish = context
        fish.translateBy(x: bodyCenter.x, y: bodyCenter.y)
        let bodyImage = fish.resolve(Image("WoodenFishBody"))
        fish.draw(bodyImage, in: CGRect(
            x: -bodyWidth / 2,
            y: -bodyHeight / 2,
            width: bodyWidth,
            height: bodyHeight
        ))

        let elapsed = woodenFishStrikeElapsed
        let strike: Double
        if elapsed <= 0 {
            strike = 0
        } else if elapsed < 0.09 {
            strike = elapsed / 0.09
        } else {
            strike = max(0, 1 - (elapsed - 0.09) / 0.23)
        }
        let malletLength = size.width * 0.68
        let malletHeight = malletLength * 380 / 2172
        let pivot = CGPoint(
            x: size.width * 0.92,
            y: bodyCenter.y + bodyHeight * 0.22
        )
        var mallet = context
        mallet.translateBy(x: pivot.x, y: pivot.y)
        mallet.rotate(by: .degrees(60 - strike * 16))
        let malletImage = mallet.resolve(Image("WoodenFishMallet"))
        mallet.draw(malletImage, in: CGRect(
            x: -malletLength,
            y: -malletHeight / 2,
            width: malletLength,
            height: malletHeight
        ))
    }

    private func drawImage(in context: GraphicsContext, assetName: String, center: CGPoint, size: CGSize, rotation: Double, opacity: Double = 1) {
        var copy = context
        copy.translateBy(x: center.x, y: center.y)
        copy.rotate(by: .degrees(rotation))
        copy.opacity = opacity
        let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        copy.drawLayer { layer in
            var tinted = layer
            tinted.addFilter(.colorMultiply(item.patinaTint(blend: blend)))
            tinted.draw(tinted.resolve(Image(assetName)), in: rect)
            guard opacity >= 0.99 else { return }
            layer.rotate(by: .degrees(-rotation))
            drawSheen(in: layer, rect: rect)
        }
        if opacity >= 0.99 {
            drawPatinaFlow(in: context, assetName: assetName, center: center, size: size, rotation: rotation)
        }
    }

    private func drawSheen(in context: GraphicsContext, rect: CGRect) {
        let gloss = 0.10 + 0.30 * min(1, max(0, blend))
        var light = context
        light.blendMode = .sourceAtop
        light.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color.white.opacity(gloss), Color.white.opacity(gloss * 0.25), .clear]),
            center: CGPoint(x: rect.midX - rect.width * 0.20, y: rect.midY - rect.height * 0.26),
            startRadius: 0, endRadius: rect.width * 0.55))
        light.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [.clear, Color.black.opacity(0.16)]),
            center: CGPoint(x: rect.midX - rect.width * 0.12, y: rect.midY - rect.height * 0.14),
            startRadius: rect.width * 0.30, endRadius: rect.width * 0.72))
    }

    private func drawPalmWarmth(in context: GraphicsContext, size: CGSize) {
        guard warmth > 0.01 else { return }
        let center = CGPoint(x: size.width / 2, y: size.height * 0.55)
        let radius = size.width * (0.40 + 0.08 * warmth)
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
            with: .radialGradient(
                Gradient(colors: [Color(red: 1, green: 0.72, blue: 0.38).opacity(0.30 * warmth), .clear]),
                center: center, startRadius: 0, endRadius: radius))
    }

    private func drawPatinaFlow(in context: GraphicsContext, assetName: String, center: CGPoint, size: CGSize, rotation: Double) {
        guard patinaFlow > 0.01 else { return }
        let phase = 1 - patinaFlow
        let sweepWidth = size.width * 0.28
        let sweepX = -size.width * 0.78 + size.width * 1.56 * phase
        var flow = context
        flow.translateBy(x: center.x, y: center.y)
        flow.rotate(by: .degrees(rotation))
        flow.clip(to: Path(CGRect(x: sweepX, y: -size.height / 2, width: sweepWidth, height: size.height)))
        flow.opacity = patinaFlow * 0.48
        flow.addFilter(.colorMultiply(Color(red: 1, green: 0.92, blue: 0.60)))
        let image = flow.resolve(Image(assetName))
        flow.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
    }

    private func drawStringPatinaFlow(in context: GraphicsContext, poses: [BeadPose]) {
        guard patinaFlow > 0.01 else { return }
        let active = min(poses.count - 1, max(0, Int((1 - patinaFlow) * Double(max(1, poses.count - 1)))))
        guard poses.indices.contains(active) else { return }
        let pose = poses[active]
        let radius = pose.diameter * 0.29
        var glint = context
        glint.opacity = patinaFlow * 0.32
        glint.addFilter(.shadow(color: Color(red: 1, green: 0.78, blue: 0.36).opacity(patinaFlow * 0.55), radius: radius))
        glint.fill(Path(ellipseIn: CGRect(x: pose.center.x - radius, y: pose.center.y - radius, width: radius * 2, height: radius * 2)), with: .color(Color(red: 1, green: 0.83, blue: 0.48)))
    }

    private func drawCollisionGlow(in context: GraphicsContext, center: CGPoint) {
        guard collisionGlow > 0.02 else { return }
        let radius = 10 + collisionGlow * 16
        var glow = context
        glow.addFilter(.shadow(color: Color(red: 1, green: 0.66, blue: 0.14).opacity(collisionGlow), radius: radius))
        glow.fill(
            Path(ellipseIn: CGRect(x: center.x - radius / 2, y: center.y - radius / 2, width: radius, height: radius)),
            with: .color(Color(red: 1, green: 0.82, blue: 0.38).opacity(collisionGlow))
        )
        for angle in [0.0, 2.1, 4.2] {
            let distance = radius * 0.85
            let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
            glow.fill(
                Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)),
                with: .color(Color(red: 1, green: 0.90, blue: 0.58).opacity(collisionGlow))
            )
        }
    }
}

enum BeadPainter {
    static func drawRollingWood(in context: GraphicsContext, circle: CGRect, image: GraphicsContext.ResolvedImage, blend: Double, pose: BeadPose) {
        var face = context
        let boundary = Path(ellipseIn: circle)
        face.clip(to: boundary)
        face.opacity = pose.opacity
        face.fill(boundary, with: .color(Color(red: 0.23, green: 0.09, blue: 0.065)))
        face.addFilter(.colorMultiply(Item.sandalwood.patinaTint(blend: blend)))
        face.translateBy(x: circle.midX, y: circle.midY)
        face.rotate(by: .degrees(pose.grainAngle))
        face.translateBy(x: -circle.midX, y: -circle.midY)
        face.draw(image, in: textureRect(for: circle))
    }

    static func draw(in context: GraphicsContext, circle: CGRect, material: BeadMaterial, blend: Double, opacity: Double = 1) {
        var bead = context
        bead.clip(to: Path(ellipseIn: circle))
        bead.opacity = opacity
        let texture = textureRect(for: circle)
        switch material {
        case .sandalwood:
            bead.addFilter(.colorMultiply(Item.sandalwood.patinaTint(blend: blend)))
            bead.draw(bead.resolve(Image(Item.sandalwood.assetName)), in: texture)
        case .agarwood:
            var wood = bead
            wood.addFilter(.saturation(0.2))
            wood.addFilter(.colorMultiply(Color(red: 0.80 - blend * 0.14, green: 0.54 - blend * 0.12, blue: 0.30 - blend * 0.08)))
            wood.draw(wood.resolve(Image(Item.sandalwood.assetName)), in: texture)
        case .amber:
            let honey = [Color(red: 1.0, green: 0.84 - blend * 0.10, blue: 0.42 - blend * 0.12),
                         Color(red: 0.93, green: 0.62 - blend * 0.10, blue: 0.16),
                         Color(red: 0.70 - blend * 0.08, green: 0.38 - blend * 0.08, blue: 0.08)]
            bead.fill(Path(ellipseIn: circle), with: .radialGradient(Gradient(colors: honey),
                      center: CGPoint(x: circle.midX - circle.width * 0.08, y: circle.midY - circle.height * 0.10),
                      startRadius: 0, endRadius: circle.width * 0.62))
            var flow = bead
            flow.blendMode = .multiply
            flow.opacity = opacity * 0.28
            flow.addFilter(.grayscale(1))
            flow.addFilter(.contrast(1.6))
            flow.draw(flow.resolve(Image(Item.sandalwood.assetName)), in: texture)
        case .turquoise:
            bead.fill(Path(ellipseIn: circle), with: .radialGradient(
                Gradient(colors: [Color(red: 0.56, green: 0.86, blue: 0.80), Color(red: 0.30, green: 0.66 - blend * 0.06, blue: 0.62 - blend * 0.06)]),
                center: CGPoint(x: circle.midX - circle.width * 0.12, y: circle.midY - circle.height * 0.14),
                startRadius: 0, endRadius: circle.width * 0.7))
            var veins = bead
            veins.blendMode = .multiply
            veins.opacity = opacity * 0.55
            veins.addFilter(.grayscale(1))
            veins.addFilter(.contrast(2.2))
            veins.draw(veins.resolve(Image(Item.sandalwood.assetName)), in: texture)
        }
    }

    private static func textureRect(for circle: CGRect) -> CGRect {
        let scale = circle.width / 72
        return CGRect(x: circle.midX - 126 * scale, y: circle.midY - 216 * scale, width: 260 * scale, height: 1254 * scale)
    }
}
