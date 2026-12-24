import SwiftUI
import UIKit

@MainActor final class StageLink: ObservableObject {
    @Published var shown = false
    @Published var fetching = false
    @Published var failed = false
    @Published var touching = false
    @Published var inspecting = false
    var putBack: () -> Void = {}
    var turnOnce: () -> Bool = { false }
    var pickUp: () -> Void = {}
    private var retries = 0

    func retry() {
        guard failed, retries < 3 else { return }
        retries += 1
        failed = false
    }
}

@available(iOS 18, *)
struct StageSurface: UIViewRepresentable {
    @ObservedObject var game: GameState
    let link: StageLink
    let covered: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Director { Director(game: game, link: link) }

    func makeUIView(context: Context) -> StageView {
        let stage = StageView(frame: .zero)
        let director = context.coordinator
        director.stage = stage
        stage.delegate = director
        link.putBack = { [weak stage] in stage?.toggleInspect() }
        link.pickUp = { [weak stage] in stage?.toggleInspect() }
        link.turnOnce = { [weak stage] in stage?.playTurn() ?? false }
        return stage
    }

    func updateUIView(_ stage: StageView, context: Context) {
        let director = context.coordinator
        stage.feel.volume = game.muted ? 0 : game.soundVolume
        stage.feel.hapticsOn = game.hapticsEnabled
        stage.set(night: scheme == .dark)
        stage.set(covered: covered || phase != .active)
        stage.set(foreground: phase != .background)
        stage.accessibilityLabel = game.interactionLabel
        stage.accessibilityValue = "上手第 \(game.days(with: game.item)) 天"
        director.label(stage)
        director.follow(game)
    }

    static func dismantleUIView(_ stage: StageView, coordinator: Director) {
        stage.close()
    }

    @MainActor final class Director: StageDelegate {
        weak var stage: StageView?
        private let game: GameState
        private let link: StageLink
        private var subject: StageSubject?
        private var strikes = 0
        private var raised = false

        init(game: GameState, link: StageLink) {
            self.game = game
            self.link = link
            strikes = game.woodenFishMeritCount
        }

        func follow(_ game: GameState) {
            let next = StageSubject(game.item, game.strandMaterial)
            if next != subject {
                subject = next
                strikes = game.woodenFishMeritCount
                set(\.fetching, true)
                stage?.show(next, patina: game.patina)
            } else if !link.touching {
                stage?.set(patina: game.patina)
            }
            if game.woodenFishMeritCount != strikes {
                strikes = game.woodenFishMeritCount
                if game.isWoodenFish { stage?.strike() }
            }
        }

        func label(_ stage: StageView) {
            if game.isWoodenFish {
                stage.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "敲一下") { [weak game] _ in game?.hitWoodenFish(); return true }]
            } else {
                stage.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "盘一圈") { [weak stage] _ in stage?.playTurn() ?? false },
                                                    UIAccessibilityCustomAction(name: raised ? "放回去" : "拿起来看") { [weak stage] _ in stage?.toggleInspect(); return true }]
            }
        }

        func stage(shown subject: StageSubject) {
            guard subject == self.subject else { return }
            set(\.shown, true)
            set(\.fetching, false)
        }

        func stage(failed error: Error) {
            subject = nil
            stage(touching: false)
            stage(inspecting: false)
            set(\.fetching, false)
            set(\.failed, true)
        }

        func stage(touching: Bool) {
            set(\.touching, touching)
            game.stageTouching(touching)
            if !touching { stage?.set(patina: game.patina) }
        }

        func stage(turned degrees: Double, beads: Int) {
            if degrees > 0 { game.stageTurned(degrees: degrees) }
            if beads > 0 { game.stagePassed(beads: beads) }
        }

        func stage(inspecting: Bool) {
            if raised != inspecting {
                raised = inspecting
                if let stage { label(stage) }
                UIAccessibility.post(notification: .announcement, argument: inspecting ? "已拿到眼前" : "已放回去")
            }
            set(\.inspecting, inspecting)
        }

        func stageTapped() { game.hitWoodenFish() }

        private func set(_ path: ReferenceWritableKeyPath<StageLink, Bool>, _ value: Bool) {
            let link = link
            Task { @MainActor in if link[keyPath: path] != value { link[keyPath: path] = value } }
        }
    }
}
