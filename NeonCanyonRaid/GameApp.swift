//
//  GameApp.swift
//  Neon Canyon Raid
//
//  Ponto de entrada do app. Cria o estado central e o distribui para as telas.
//

import SwiftUI

@main
struct NeonCanyonRaidApp: App {

    @StateObject private var gameState = GameState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(gameState)
                .environmentObject(gameState.upgrades)
                .environmentObject(gameState.monetization)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}
