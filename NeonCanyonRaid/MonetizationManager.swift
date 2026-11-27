//
//  MonetizationManager.swift
//  Neon Canyon Raid
//
//  Camada de monetização desacoplada do jogo. O jogo só conhece o MonetizationManager;
//  os fornecedores reais entram por dois protocolos:
//
//   • RewardedAdProvider — anúncio recompensado. Hoje: MockRewardedAdProvider (simula
//     o vídeo). Para o Google AdMob, crie uma classe que implemente este protocolo
//     usando o SDK GoogleMobileAds (carregar em `load`, apresentar em `present` e
//     chamar `completion(true)` no retorno de recompensa) e passe-a no init.
//
//   • StoreProvider — compra única. Hoje: MockStoreProvider (libera na hora).
//     StoreKitStoreProvider, logo abaixo, já é a implementação real em StoreKit 2:
//     basta cadastrar o produto no App Store Connect e trocar o padrão no init.
//

import Foundation
import Combine
import StoreKit

// MARK: - Anúncios recompensados

enum RewardedPlacement {
    case revive          // "Recarga de Emergência" (1x por partida)
    case doubleCredits   // "Dobrar Créditos da Rodada"
}

protocol RewardedAdProvider: AnyObject {
    /// Pré-carrega o anúncio para ele abrir sem espera.
    func load(_ placement: RewardedPlacement)
    /// Mostra o anúncio. `completion(true)` só se o jogador ganhou a recompensa.
    func present(_ placement: RewardedPlacement, completion: @escaping (Bool) -> Void)
}

/// Simula um vídeo recompensado: espera um instante e concede a recompensa.
final class MockRewardedAdProvider: RewardedAdProvider {
    func load(_ placement: RewardedPlacement) {
        // Nada a carregar no simulado.
    }

    func present(_ placement: RewardedPlacement, completion: @escaping (Bool) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            completion(true)
        }
    }
}

// MARK: - Loja

enum StoreError: LocalizedError {
    case productNotFound

    var errorDescription: String? {
        "Produto não encontrado na loja."
    }
}

protocol StoreProvider {
    /// Compra o produto. Devolve true se a compra foi concluída e verificada.
    func purchase(productID: String) async throws -> Bool
    /// Diz se o jogador já é dono do produto (usado em "Restaurar compras").
    func hasEntitlement(productID: String) async -> Bool
}

/// Loja simulada: toda compra dá certo. Serve para testar o fluxo no Simulador.
struct MockStoreProvider: StoreProvider {
    func purchase(productID: String) async throws -> Bool {
        try await Task.sleep(nanoseconds: 800_000_000)
        return true
    }

    func hasEntitlement(productID: String) async -> Bool {
        false
    }
}

/// Loja real em StoreKit 2.
struct StoreKitStoreProvider: StoreProvider {
    func purchase(productID: String) async throws -> Bool {
        let products = try await Product.products(for: [productID])
        guard let product = products.first else { throw StoreError.productNotFound }

        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else { return false }
            await transaction.finish()
            return true
        case .userCancelled, .pending:
            return false
        @unknown default:
            return false
        }
    }

    func hasEntitlement(productID: String) async -> Bool {
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement, transaction.productID == productID {
                return true
            }
        }
        return false
    }
}

// MARK: - Gerente

final class MonetizationManager: ObservableObject {

    /// Troque pelo identificador cadastrado no App Store Connect.
    static let adFreeProductID = "com.seudominio.neoncanyonraid.adfree"

    private static let adFreeKey = "ncr.isAdFreeUnlocked"

    /// Compra única: remove anúncios e libera a nave exclusiva.
    @Published private(set) var isAdFreeUnlocked: Bool
    /// true enquanto um anúncio ou uma compra está em andamento.
    @Published private(set) var isBusy = false
    /// Aviso curto para a tela (compra concluída, falha etc.).
    @Published var lastMessage: String?

    private let adProvider: RewardedAdProvider
    private let storeProvider: StoreProvider
    private let defaults: UserDefaults

    init(adProvider: RewardedAdProvider = MockRewardedAdProvider(),
         storeProvider: StoreProvider = MockStoreProvider(),
         defaults: UserDefaults = .standard) {
        self.adProvider = adProvider
        self.storeProvider = storeProvider
        self.defaults = defaults
        self.isAdFreeUnlocked = defaults.bool(forKey: MonetizationManager.adFreeKey)
    }

    // MARK: Anúncios

    func preloadAds() {
        guard !isAdFreeUnlocked else { return }
        adProvider.load(.revive)
        adProvider.load(.doubleCredits)
    }

    /// Mostra um anúncio recompensado. Quem comprou "sem anúncios" ganha a recompensa direto.
    func showRewarded(_ placement: RewardedPlacement, completion: @escaping (Bool) -> Void) {
        if isAdFreeUnlocked {
            completion(true)
            return
        }
        guard !isBusy else { return }
        isBusy = true
        adProvider.present(placement) { [weak self] rewarded in
            DispatchQueue.main.async {
                self?.isBusy = false
                if !rewarded {
                    self?.lastMessage = "Anúncio indisponível agora. Tente de novo."
                }
                completion(rewarded)
            }
        }
    }

    // MARK: Compra única

    func purchaseAdFree() {
        guard !isBusy, !isAdFreeUnlocked else { return }
        isBusy = true
        let provider = storeProvider
        Task { @MainActor [weak self] in
            let message: String
            var unlocked = false
            do {
                unlocked = try await provider.purchase(productID: MonetizationManager.adFreeProductID)
                message = unlocked ? "Compra concluída. Nave Phantom liberada!" : "Compra não concluída."
            } catch {
                message = "Não foi possível comprar: \(error.localizedDescription)"
            }
            self?.finishStoreOperation(unlocked: unlocked, message: message)
        }
    }

    func restorePurchases() {
        guard !isBusy else { return }
        isBusy = true
        let provider = storeProvider
        Task { @MainActor [weak self] in
            let owned = await provider.hasEntitlement(productID: MonetizationManager.adFreeProductID)
            let message = owned ? "Compra restaurada." : "Nenhuma compra para restaurar."
            self?.finishStoreOperation(unlocked: owned, message: message)
        }
    }

    private func finishStoreOperation(unlocked: Bool, message: String) {
        isBusy = false
        lastMessage = message
        if unlocked {
            isAdFreeUnlocked = true
            defaults.set(true, forKey: MonetizationManager.adFreeKey)
        }
    }
}
