//
//  GameState.swift
//  Neon Canyon Raid
//
//  Estado central do app: liga as telas em SwiftUI à cena do SpriteKit e aos gerentes
//  (upgrades, monetização, Game Center).
//

import SwiftUI
import SpriteKit

enum AppScreen {
    case home
    case hangar
    case playing
    case gameOver
}

final class GameState: ObservableObject {

    // Navegação
    @Published var screen: AppScreen = .home

    // HUD (a cena atualiza ~10 vezes por segundo)
    @Published private(set) var score = 0
    @Published private(set) var energyFraction: Double = 1
    @Published private(set) var sector = 1
    @Published private(set) var banner: String?
    @Published private(set) var isPaused = false

    // Fim de partida
    @Published private(set) var runCredits = 0
    @Published private(set) var canRevive = true
    @Published private(set) var didDoubleCredits = false
    @Published private(set) var isNewRecord = false

    // Cena atual; `runID` muda a cada partida para o SwiftUI recriar o SpriteView.
    @Published private(set) var scene: GameScene?
    @Published private(set) var runID = UUID()

    /// Tamanho da tela inteira, informado pela ContentView.
    var viewSize = CGSize(width: 390, height: 844)

    let upgrades: UpgradeManager
    let monetization: MonetizationManager
    let gameCenter: GameCenterManager

    /// Créditos desta partida que já foram para a carteira (evita pagar duas vezes após reviver).
    private var committedCredits = 0
    private var bannerToken = 0

    init(upgrades: UpgradeManager = UpgradeManager(),
         monetization: MonetizationManager = MonetizationManager(),
         gameCenter: GameCenterManager = GameCenterManager()) {
        self.upgrades = upgrades
        self.monetization = monetization
        self.gameCenter = gameCenter
    }

    // MARK: - Partida

    func startGame() {
        let loadout = upgrades.currentLoadout(exclusiveUnlocked: monetization.isAdFreeUnlocked)
        let newScene = GameScene(size: viewSize, loadout: loadout)
        newScene.scaleMode = .aspectFill
        newScene.gameState = self

        score = 0
        energyFraction = 1
        sector = 1
        isPaused = false
        runCredits = 0
        committedCredits = 0
        canRevive = true
        didDoubleCredits = false
        isNewRecord = false

        scene = newScene
        runID = UUID()
        screen = .playing
        showBanner("SETOR 1")
        monetization.preloadAds()
    }

    /// Chamado pela cena, no máximo 10 vezes por segundo.
    func updateHUD(score newScore: Int, energyFraction newEnergy: Double, sector newSector: Int) {
        if score != newScore { score = newScore }
        if abs(energyFraction - newEnergy) > 0.004 { energyFraction = newEnergy }
        if sector != newSector { sector = newSector }
    }

    /// Mostra um aviso grande no meio da tela por um instante ("SETOR 2").
    func showBanner(_ text: String) {
        banner = text
        bannerToken += 1
        let token = bannerToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self = self, self.bannerToken == token else { return }
            self.banner = nil
        }
    }

    /// Chamado pela cena quando a nave é destruída ou fica sem energia.
    func runEnded(score finalScore: Int, pickupCredits: Int) {
        score = finalScore

        // Pontos viram créditos (10 pontos = 1 crédito) + fichas coletadas.
        let total = finalScore / 10 + pickupCredits
        upgrades.addCredits(max(0, total - committedCredits))
        committedCredits = total
        runCredits = total

        if upgrades.registerScore(finalScore) {
            isNewRecord = true
        }
        gameCenter.submit(score: finalScore)

        isPaused = false
        screen = .gameOver
    }

    // MARK: - Recompensas

    /// "Recarga de Emergência": 1 vez por partida, depois de um anúncio recompensado.
    func reviveWithAd() {
        guard canRevive, screen == .gameOver else { return }
        monetization.showRewarded(.revive) { [weak self] rewarded in
            guard let self = self, rewarded, self.canRevive, self.screen == .gameOver else { return }
            self.canRevive = false
            self.screen = .playing
            self.scene?.revive()
            Haptics.success()
        }
    }

    /// "Dobrar Créditos da Rodada": paga de novo o total da partida.
    func doubleCreditsWithAd() {
        guard !didDoubleCredits, screen == .gameOver, runCredits > 0 else { return }
        monetization.showRewarded(.doubleCredits) { [weak self] rewarded in
            guard let self = self, rewarded, !self.didDoubleCredits, self.screen == .gameOver else { return }
            self.upgrades.addCredits(self.runCredits)
            self.runCredits *= 2
            self.didDoubleCredits = true
            // Depois de dobrar, a rodada está fechada: não dá mais para reviver.
            self.canRevive = false
            Haptics.success()
        }
    }

    // MARK: - Pausa e navegação

    func togglePause() {
        guard screen == .playing else { return }
        isPaused.toggle()
        scene?.setGamePaused(isPaused)
    }

    /// Pausa ao sair do app ou receber uma ligação.
    func pauseIfPlaying() {
        guard screen == .playing, !isPaused else { return }
        isPaused = true
        scene?.setGamePaused(true)
    }

    /// Abandona a partida pausada; os créditos ganhos até aqui são mantidos.
    func quitRun() {
        guard screen == .playing else { return }
        let total = score / 10
        upgrades.addCredits(max(0, total - committedCredits))
        upgrades.registerScore(score)
        gameCenter.submit(score: score)
        goHome()
    }

    func goHome() {
        scene = nil
        isPaused = false
        banner = nil
        screen = .home
    }

    func openHangar() {
        screen = .hangar
    }
}
