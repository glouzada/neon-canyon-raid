//
//  ContentView.swift
//  Neon Canyon Raid
//
//  Todas as telas em SwiftUI: Início, Hangar, HUD sobre o jogo, Pausa e Game Over.
//

import SwiftUI
import SpriteKit

// MARK: - Estilo

extension Color {
    static let neonCyan = Color(red: 0.15, green: 0.95, blue: 1.0)
    static let neonPink = Color(red: 1.0, green: 0.18, blue: 0.75)
    static let neonYellow = Color(red: 1.0, green: 0.90, blue: 0.30)
    static let neonGreen = Color(red: 0.25, green: 1.0, blue: 0.55)
    static let neonRed = Color(red: 1.0, green: 0.25, blue: 0.30)
    static let deepSpace = Color(red: 0.03, green: 0.02, blue: 0.09)
}

struct NeonButtonStyle: ButtonStyle {
    var color: Color = .neonCyan
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold, design: .monospaced))
            .foregroundColor(filled ? .black : color)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(filled ? color : color.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(color, lineWidth: 1.5)
            )
            .shadow(color: color.opacity(0.55), radius: configuration.isPressed ? 2 : 8)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// Fundo dos menus: degradê escuro com um "sol" synthwave e linhas de horizonte.
struct MenuBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.deepSpace, Color(red: 0.12, green: 0.03, blue: 0.25), .deepSpace],
                startPoint: .top, endPoint: .bottom
            )
            VStack(spacing: 0) {
                Spacer()
                Circle()
                    .fill(LinearGradient(colors: [.neonYellow, .neonPink],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 220, height: 220)
                    .opacity(0.22)
                    .blur(radius: 2)
                VStack(spacing: 14) {
                    ForEach(0..<7, id: \.self) { i in
                        Rectangle()
                            .fill(Color.neonPink.opacity(0.10 + Double(i) * 0.04))
                            .frame(height: 1.5)
                    }
                }
                .padding(.top, -40)
                .padding(.bottom, 60)
            }
        }
    }
}

// MARK: - Raiz

struct ContentView: View {
    @EnvironmentObject private var game: GameState
    @EnvironmentObject private var monetization: MonetizationManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            // Mede a tela inteira (com as áreas seguras) para criar a cena no tamanho certo.
            GeometryReader { geo in
                Color.clear
                    .onAppear { game.viewSize = geo.size }
                    .onChange(of: geo.size) { newSize in game.viewSize = newSize }
            }
            .ignoresSafeArea()

            MenuBackground().ignoresSafeArea()

            switch game.screen {
            case .home:
                HomeView()
            case .hangar:
                HangarView()
            case .playing, .gameOver:
                GamePlayView()
            }

            if monetization.isBusy {
                BusyOverlay()
            }
        }
        .onAppear { game.gameCenter.authenticate() }
        .onChange(of: scenePhase) { phase in
            if phase != .active { game.pauseIfPlaying() }
        }
    }
}

/// Aparece enquanto um anúncio (simulado) ou uma compra está em andamento.
struct BusyOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(Color.neonCyan)
                    .scaleEffect(1.4)
                Text("Aguarde…")
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
            }
        }
    }
}

// MARK: - Início

struct HomeView: View {
    @EnvironmentObject private var game: GameState
    @EnvironmentObject private var upgrades: UpgradeManager
    @EnvironmentObject private var monetization: MonetizationManager
    @State private var rankingUnavailable = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer()

            VStack(spacing: 2) {
                Text("NEON")
                    .font(.system(size: 54, weight: .black, design: .monospaced))
                    .foregroundColor(.neonCyan)
                    .shadow(color: .neonCyan, radius: 12)
                Text("CANYON RAID")
                    .font(.system(size: 30, weight: .heavy, design: .monospaced))
                    .foregroundColor(.neonPink)
                    .shadow(color: .neonPink, radius: 10)
            }

            HStack(spacing: 12) {
                StatPill(title: "RECORDE", value: "\(upgrades.highScore)", color: .neonYellow)
                StatPill(title: "CRÉDITOS", value: "\(upgrades.credits)", color: .neonGreen)
            }
            .padding(.top, 8)

            Spacer()

            VStack(spacing: 12) {
                Button {
                    game.startGame()
                } label: {
                    Label("JOGAR", systemImage: "play.fill")
                }
                .buttonStyle(NeonButtonStyle(color: .neonCyan, filled: true))

                Button {
                    game.openHangar()
                } label: {
                    Label("HANGAR", systemImage: "wrench.and.screwdriver.fill")
                }
                .buttonStyle(NeonButtonStyle(color: .neonPink))

                Button {
                    rankingUnavailable = !game.gameCenter.showLeaderboard()
                } label: {
                    Label("RANKING", systemImage: "list.number")
                }
                .buttonStyle(NeonButtonStyle(color: .neonYellow))

                if !monetization.isAdFreeUnlocked {
                    Button {
                        monetization.purchaseAdFree()
                    } label: {
                        Label("SEM ANÚNCIOS + NAVE PHANTOM", systemImage: "star.fill")
                    }
                    .buttonStyle(NeonButtonStyle(color: .neonGreen))

                    Button("Restaurar compras") {
                        monetization.restorePurchases()
                    }
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.top, 2)
                }
            }

            // Avisos curtos (compra, ranking indisponível).
            Group {
                if rankingUnavailable {
                    Text("Entre no Game Center para ver o ranking.")
                } else if let message = monetization.lastMessage {
                    Text(message)
                } else {
                    Text(" ")
                }
            }
            .font(.system(size: 12, design: .monospaced))
            .foregroundColor(.white.opacity(0.75))
            .multilineTextAlignment(.center)
            .frame(minHeight: 32)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
    }
}

struct StatPill: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(color.opacity(0.8))
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.6), lineWidth: 1))
    }
}

// MARK: - Hangar

struct HangarView: View {
    @EnvironmentObject private var game: GameState
    @EnvironmentObject private var upgrades: UpgradeManager
    @EnvironmentObject private var monetization: MonetizationManager

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    game.goHome()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.neonCyan)
                        .frame(width: 44, height: 44)
                }
                Spacer()
                Text("HANGAR")
                    .font(.system(size: 24, weight: .heavy, design: .monospaced))
                    .foregroundColor(.neonPink)
                    .shadow(color: .neonPink, radius: 8)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }

            Text("CRÉDITOS: \(upgrades.credits)")
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .foregroundColor(.neonGreen)

            ScrollView {
                VStack(spacing: 14) {
                    ForEach(UpgradeType.allCases) { type in
                        UpgradeCard(type: type)
                    }
                    if monetization.isAdFreeUnlocked {
                        Toggle(isOn: $upgrades.useExclusiveShip) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Nave Phantom")
                                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                                    .foregroundColor(.neonYellow)
                                Text("Visual exclusivo de quem removeu os anúncios.")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                        }
                        .tint(Color.neonYellow)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.4)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.neonYellow.opacity(0.6), lineWidth: 1))
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }
}

struct UpgradeCard: View {
    let type: UpgradeType
    @EnvironmentObject private var upgrades: UpgradeManager

    var body: some View {
        let level = upgrades.level(of: type)
        let cost = upgrades.cost(for: type)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: type.symbol)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.neonCyan)
                    .frame(width: 28)
                Text(type.title)
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Spacer()
            }

            Text(type.summary)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)

            // Marcadores de nível.
            HStack(spacing: 6) {
                ForEach(0..<UpgradeManager.maxLevel, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(i < level ? Color.neonCyan : Color.white.opacity(0.15))
                        .frame(height: 8)
                }
            }

            Text(upgrades.statText(for: type))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(.neonGreen)

            Button {
                if upgrades.purchase(type) {
                    Haptics.success()
                } else {
                    Haptics.warning()
                }
            } label: {
                if let cost = cost {
                    Text("MELHORAR · \(cost) créditos")
                } else {
                    Text("NÍVEL MÁXIMO")
                }
            }
            .buttonStyle(NeonButtonStyle(color: .neonCyan, filled: upgrades.canAfford(type)))
            .disabled(!upgrades.canAfford(type))
            .opacity(cost == nil || upgrades.canAfford(type) ? 1 : 0.55)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.4)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.neonCyan.opacity(0.5), lineWidth: 1))
    }
}

// MARK: - Jogo (cena + HUD + sobreposições)

struct GamePlayView: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        ZStack {
            if let scene = game.scene {
                SpriteView(scene: scene)
                    .id(game.runID)
                    .ignoresSafeArea()
            }

            HUDView()

            if game.isPaused && game.screen == .playing {
                PauseOverlay()
            }
            if game.screen == .gameOver {
                GameOverView()
            }
        }
        // Evita que o arrasto para baixo/cima perto da borda feche o app sem querer.
        .defersSystemGestures(on: .bottom)
    }
}

struct HUDView: View {
    @EnvironmentObject private var game: GameState

    private var energyColor: Color {
        if game.energyFraction < 0.25 { return .neonRed }
        if game.energyFraction < 0.5 { return .neonYellow }
        return .neonGreen
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                // Barra de energia.
                VStack(alignment: .leading, spacing: 4) {
                    Text("ENERGIA")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(energyColor)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule()
                                .fill(energyColor)
                                .frame(width: max(6, geo.size.width * CGFloat(game.energyFraction)))
                                .shadow(color: energyColor, radius: 6)
                        }
                    }
                    .frame(height: 10)
                }
                .allowsHitTesting(false)

                Button {
                    game.togglePause()
                } label: {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                        .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                }
                .opacity(game.screen == .playing ? 1 : 0)
            }

            HStack {
                Text("\(game.score)")
                    .font(.system(size: 26, weight: .heavy, design: .monospaced))
                    .foregroundColor(.white)
                    .shadow(color: .neonCyan, radius: 6)
                Spacer()
                Text("SETOR \(game.sector)")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundColor(.neonPink)
            }
            .allowsHitTesting(false)

            Spacer()

            if let banner = game.banner, game.screen == .playing {
                Text(banner)
                    .font(.system(size: 38, weight: .black, design: .monospaced))
                    .foregroundColor(.neonYellow)
                    .shadow(color: .neonYellow, radius: 14)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            Spacer()
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .animation(.easeInOut(duration: 0.25), value: game.banner)
    }
}

struct PauseOverlay: View {
    @EnvironmentObject private var game: GameState

    var body: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("PAUSA")
                    .font(.system(size: 34, weight: .black, design: .monospaced))
                    .foregroundColor(.neonCyan)
                    .shadow(color: .neonCyan, radius: 10)
                    .padding(.bottom, 10)

                Button {
                    game.togglePause()
                } label: {
                    Label("CONTINUAR", systemImage: "play.fill")
                }
                .buttonStyle(NeonButtonStyle(color: .neonCyan, filled: true))

                Button {
                    game.quitRun()
                } label: {
                    Label("SAIR DA PARTIDA", systemImage: "house.fill")
                }
                .buttonStyle(NeonButtonStyle(color: .neonPink))
            }
            .padding(.horizontal, 40)
        }
    }
}

// MARK: - Game Over

struct GameOverView: View {
    @EnvironmentObject private var game: GameState
    @EnvironmentObject private var monetization: MonetizationManager

    /// Quem comprou "sem anúncios" recebe as recompensas sem assistir a nada.
    private var adSuffix: String {
        monetization.isAdFreeUnlocked ? "" : "\n(assistir vídeo)"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()

            VStack(spacing: 14) {
                Text("FIM DE VOO")
                    .font(.system(size: 34, weight: .black, design: .monospaced))
                    .foregroundColor(.neonRed)
                    .shadow(color: .neonRed, radius: 10)

                if game.isNewRecord {
                    Text("NOVO RECORDE!")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundColor(.neonYellow)
                }

                HStack(spacing: 12) {
                    StatPill(title: "PONTOS", value: "\(game.score)", color: .neonCyan)
                    StatPill(title: "CRÉDITOS", value: "+\(game.runCredits)", color: .neonGreen)
                }
                .padding(.vertical, 6)

                if game.canRevive {
                    Button {
                        game.reviveWithAd()
                    } label: {
                        Label("RECARGA DE EMERGÊNCIA\(adSuffix)", systemImage: "bolt.fill")
                    }
                    .buttonStyle(NeonButtonStyle(color: .neonGreen, filled: true))
                }

                if !game.didDoubleCredits && game.runCredits > 0 {
                    Button {
                        game.doubleCreditsWithAd()
                    } label: {
                        Label("DOBRAR CRÉDITOS DA RODADA\(adSuffix)", systemImage: "play.rectangle.fill")
                    }
                    .buttonStyle(NeonButtonStyle(color: .neonYellow))
                }

                Button {
                    game.startGame()
                } label: {
                    Label("JOGAR DE NOVO", systemImage: "arrow.clockwise")
                }
                .buttonStyle(NeonButtonStyle(color: .neonCyan))

                Button {
                    game.goHome()
                } label: {
                    Label("INÍCIO", systemImage: "house.fill")
                }
                .buttonStyle(NeonButtonStyle(color: .neonPink))
            }
            .padding(.horizontal, 32)
        }
    }
}
