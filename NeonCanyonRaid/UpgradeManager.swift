//
//  UpgradeManager.swift
//  Neon Canyon Raid
//
//  Progressão permanente: créditos, recorde e níveis do Hangar, salvos em UserDefaults.
//

import Foundation
import CoreGraphics
import Combine

/// Atributos da nave numa partida, já com os upgrades aplicados.
struct ShipLoadout {
    var maxEnergy: CGFloat
    var fireInterval: TimeInterval
    var bulletDamage: Int
    var magnetRadius: CGFloat
    var refuelRate: CGFloat
    var useExclusiveShip: Bool
}

enum UpgradeType: String, CaseIterable, Identifiable {
    case tank
    case weapon
    case magnet

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tank: return "Tanque de Energia"
        case .weapon: return "Canhão"
        case .magnet: return "Ímã e Recarga"
        }
    }

    var summary: String {
        switch self {
        case .tank: return "Aumenta a capacidade máxima de energia."
        case .weapon: return "Tiros mais rápidos e, nos níveis altos, mais fortes."
        case .magnet: return "Atrai créditos de mais longe e recarrega mais depressa."
        }
    }

    /// Nome do SF Symbol usado no cartão do Hangar.
    var symbol: String {
        switch self {
        case .tank: return "bolt.fill"
        case .weapon: return "scope"
        case .magnet: return "dot.radiowaves.left.and.right"
        }
    }
}

final class UpgradeManager: ObservableObject {

    static let maxLevel = 5
    /// Custo para subir do nível i para o i+1.
    private static let costs = [150, 400, 900, 1800, 3500]

    private enum Keys {
        static let credits = "ncr.credits"
        static let highScore = "ncr.highScore"
        static let levelPrefix = "ncr.level."
        static let exclusiveShip = "ncr.useExclusiveShip"
    }

    private let defaults: UserDefaults

    @Published private(set) var credits: Int
    @Published private(set) var highScore: Int
    @Published private(set) var levels: [UpgradeType: Int]
    /// Preferência do jogador; só vale se a compra única estiver liberada.
    @Published var useExclusiveShip: Bool {
        didSet { defaults.set(useExclusiveShip, forKey: Keys.exclusiveShip) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.credits = defaults.integer(forKey: Keys.credits)
        self.highScore = defaults.integer(forKey: Keys.highScore)
        var loaded: [UpgradeType: Int] = [:]
        for type in UpgradeType.allCases {
            let saved = defaults.integer(forKey: Keys.levelPrefix + type.rawValue)
            loaded[type] = min(max(saved, 0), UpgradeManager.maxLevel)
        }
        self.levels = loaded
        self.useExclusiveShip = defaults.bool(forKey: Keys.exclusiveShip)
    }

    // MARK: - Consulta

    func level(of type: UpgradeType) -> Int {
        levels[type] ?? 0
    }

    /// Custo do próximo nível, ou nil se já está no máximo.
    func cost(for type: UpgradeType) -> Int? {
        let current = level(of: type)
        guard current < UpgradeManager.maxLevel else { return nil }
        return UpgradeManager.costs[current]
    }

    func canAfford(_ type: UpgradeType) -> Bool {
        guard let price = cost(for: type) else { return false }
        return credits >= price
    }

    /// Texto curto com o valor atual do atributo, para o Hangar.
    func statText(for type: UpgradeType) -> String {
        let loadout = currentLoadout(exclusiveUnlocked: false)
        switch type {
        case .tank:
            return "Capacidade: \(Int(loadout.maxEnergy))"
        case .weapon:
            let perSecond = 1.0 / loadout.fireInterval
            return String(format: "%.1f tiros/s · dano %d", perSecond, loadout.bulletDamage)
        case .magnet:
            return "Alcance: \(Int(loadout.magnetRadius)) · recarga \(Int(loadout.refuelRate))/s"
        }
    }

    /// Converte os níveis em atributos concretos da nave.
    func currentLoadout(exclusiveUnlocked: Bool) -> ShipLoadout {
        let tank = CGFloat(level(of: .tank))
        let weapon = level(of: .weapon)
        let magnet = CGFloat(level(of: .magnet))
        return ShipLoadout(
            maxEnergy: 100 + 20 * tank,
            fireInterval: max(0.12, 0.30 - 0.035 * Double(weapon)),
            bulletDamage: 1 + weapon / 3,
            magnetRadius: 40 + 28 * magnet,
            refuelRate: 40 + 6 * magnet,
            useExclusiveShip: exclusiveUnlocked && useExclusiveShip
        )
    }

    // MARK: - Alterações

    func addCredits(_ amount: Int) {
        guard amount > 0 else { return }
        credits += amount
        defaults.set(credits, forKey: Keys.credits)
    }

    /// Compra o próximo nível. Devolve false se faltar crédito ou já estiver no máximo.
    @discardableResult
    func purchase(_ type: UpgradeType) -> Bool {
        guard let price = cost(for: type), credits >= price else { return false }
        credits -= price
        let newLevel = level(of: type) + 1
        levels[type] = newLevel
        defaults.set(credits, forKey: Keys.credits)
        defaults.set(newLevel, forKey: Keys.levelPrefix + type.rawValue)
        return true
    }

    /// Registra a pontuação da partida. Devolve true se for recorde novo.
    @discardableResult
    func registerScore(_ score: Int) -> Bool {
        guard score > highScore else { return false }
        highScore = score
        defaults.set(score, forKey: Keys.highScore)
        return true
    }
}
