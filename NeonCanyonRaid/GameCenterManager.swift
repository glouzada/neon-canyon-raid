//
//  GameCenterManager.swift
//  Neon Canyon Raid
//
//  Game Center: autentica o jogador, envia o recorde e abre o ranking.
//  Para funcionar de verdade é preciso (1) ligar a capability "Game Center" no alvo
//  do Xcode e (2) criar um ranking no App Store Connect com o ID abaixo.
//  Sem isso, a autenticação apenas falha em silêncio e o jogo segue normal.
//

import GameKit
import UIKit

final class GameCenterManager: NSObject, ObservableObject, GKGameCenterControllerDelegate {

    /// Troque pelo ID do ranking criado no App Store Connect.
    static let leaderboardID = "com.seudominio.neoncanyonraid.highscore"

    @Published private(set) var isAuthenticated = false

    /// Chame uma vez, ao abrir o app.
    func authenticate() {
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
            DispatchQueue.main.async {
                if let viewController = viewController {
                    // O sistema pede para mostrar a tela de login do Game Center.
                    GameCenterManager.topViewController()?.present(viewController, animated: true)
                    return
                }
                self?.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                if let error = error {
                    print("Game Center: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Envia a pontuação ao ranking (o Game Center guarda só a melhor).
    func submit(score: Int) {
        guard GKLocalPlayer.local.isAuthenticated, score > 0 else { return }
        GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local,
                                  leaderboardIDs: [GameCenterManager.leaderboardID]) { error in
            if let error = error {
                print("Game Center (envio): \(error.localizedDescription)")
            }
        }
    }

    /// Abre o ranking. Devolve false se o jogador não está autenticado.
    @discardableResult
    func showLeaderboard() -> Bool {
        guard GKLocalPlayer.local.isAuthenticated,
              let presenter = GameCenterManager.topViewController() else { return false }
        let controller = GKGameCenterViewController(leaderboardID: GameCenterManager.leaderboardID,
                                                    playerScope: .global,
                                                    timeScope: .allTime)
        controller.gameCenterDelegate = self
        presenter.present(controller, animated: true)
        return true
    }

    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        gameCenterViewController.dismiss(animated: true)
    }

    /// Controlador mais ao topo da janela principal, para apresentar telas do sistema.
    private static func topViewController() -> UIViewController? {
        let root = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?
            .rootViewController
        var top = root
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
