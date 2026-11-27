//
//  AudioHaptics.swift
//  Neon Canyon Raid
//
//  Efeitos sonoros sintetizados (sem arquivos de áudio) e vibração.
//  Cada som é uma forma de onda calculada uma vez, guardada num buffer e tocada
//  por AVAudioPlayerNode.
//

import AVFoundation
import UIKit

enum SoundEffect: CaseIterable {
    case shoot, hit, explosion, refuel, pickup, barrier, sector, gameOver
}

final class SoundManager {

    static let shared = SoundManager()

    /// Desligue para silenciar o jogo (ex.: numa tela de ajustes futura).
    var isEnabled = true

    private let engine = AVAudioEngine()
    private let format: AVAudioFormat?
    private let sampleRate: Double = 44_100
    private var players: [AVAudioPlayerNode] = []
    private var buffers: [SoundEffect: AVAudioPCMBuffer] = [:]
    private var nextPlayer = 0

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
        guard let format = format else { return }

        // .ambient respeita a chave de silencioso e não interrompe a música do jogador.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        engine.mainMixerNode.outputVolume = 0.8
        buildBuffers(format: format)
        startEngineIfNeeded()
    }

    func play(_ effect: SoundEffect) {
        guard isEnabled, let buffer = buffers[effect], !players.isEmpty else { return }
        guard startEngineIfNeeded() else { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    /// O motor para sozinho em interrupções (ligação, Siri); religa quando preciso.
    @discardableResult
    private func startEngineIfNeeded() -> Bool {
        if engine.isRunning { return true }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Síntese

    /// Cria um buffer chamando `sample(t, progresso)` para cada amostra.
    private func makeBuffer(format: AVAudioFormat, duration: Double,
                            sample: (Double, Double) -> Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let value = sample(t, t / duration)
            channel[i] = Float(max(-1, min(1, value)))
        }
        return buffer
    }

    /// Fase de uma varredura linear de frequência de f0 a f1 ao longo de `duration`.
    private func sweepPhase(_ t: Double, f0: Double, f1: Double, duration: Double) -> Double {
        2 * Double.pi * (f0 * t + (f1 - f0) * t * t / (2 * duration))
    }

    private func square(_ phase: Double) -> Double {
        sin(phase) >= 0 ? 1 : -1
    }

    private func noise() -> Double {
        Double.random(in: -1...1)
    }

    private func buildBuffers(format: AVAudioFormat) {
        // Tiro: onda quadrada descendo rápido.
        buffers[.shoot] = makeBuffer(format: format, duration: 0.09) { t, p in
            let phase = self.sweepPhase(t, f0: 1200, f1: 300, duration: 0.09)
            return self.square(phase) * pow(1 - p, 2) * 0.16
        }
        // Acerto sem destruir.
        buffers[.hit] = makeBuffer(format: format, duration: 0.05) { t, p in
            let phase = self.sweepPhase(t, f0: 320, f1: 200, duration: 0.05)
            return self.square(phase) * (1 - p) * 0.2
        }
        // Explosão: ruído + grave caindo.
        buffers[.explosion] = makeBuffer(format: format, duration: 0.4) { t, p in
            let envelope = pow(1 - p, 2)
            let rumble = sin(self.sweepPhase(t, f0: 120, f1: 40, duration: 0.4))
            return (self.noise() * 0.45 + rumble * 0.4) * envelope
        }
        // Recarga: bipe curto subindo.
        buffers[.refuel] = makeBuffer(format: format, duration: 0.07) { t, p in
            let phase = self.sweepPhase(t, f0: 500, f1: 900, duration: 0.07)
            return sin(phase) * sin(Double.pi * p) * 0.25
        }
        // Crédito: brilho agudo.
        buffers[.pickup] = makeBuffer(format: format, duration: 0.09) { t, p in
            let phase = self.sweepPhase(t, f0: 1400, f1: 1900, duration: 0.09)
            return sin(phase) * sin(Double.pi * p) * 0.2
        }
        // Barreira destruída: explosão mais longa e grave.
        buffers[.barrier] = makeBuffer(format: format, duration: 0.6) { t, p in
            let envelope = pow(1 - p, 1.5)
            let rumble = sin(self.sweepPhase(t, f0: 200, f1: 50, duration: 0.6))
            return (self.noise() * 0.5 + rumble * 0.5) * envelope
        }
        // Novo setor: arpejo de quatro notas.
        let notes: [Double] = [523.25, 659.25, 783.99, 1046.5]
        buffers[.sector] = makeBuffer(format: format, duration: 0.48) { t, p in
            let index = min(Int(p * 4), 3)
            let local = (p * 4) - Double(index)
            return sin(2 * Double.pi * notes[index] * t) * (1 - local * 0.6) * 0.25
        }
        // Game over: serra descendo.
        buffers[.gameOver] = makeBuffer(format: format, duration: 0.8) { t, p in
            let phase = self.sweepPhase(t, f0: 400, f1: 60, duration: 0.8)
            let saw = 2 * (phase / (2 * Double.pi) - floor(phase / (2 * Double.pi) + 0.5))
            return (saw * 0.3 + self.noise() * 0.15 * (1 - p)) * (1 - p)
        }
    }
}

/// Vibração. Os geradores são reaproveitados para responder sem atraso.
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)
    private static let notification = UINotificationFeedbackGenerator()

    /// Desligue para tirar toda a vibração.
    static var isEnabled = true

    /// Tiro: bem fraco, porque repete várias vezes por segundo.
    static func shot() {
        guard isEnabled else { return }
        soft.impactOccurred(intensity: 0.35)
    }

    static func light() {
        guard isEnabled else { return }
        lightGenerator.impactOccurred()
    }

    static func medium() {
        guard isEnabled else { return }
        mediumGenerator.impactOccurred()
    }

    static func heavy() {
        guard isEnabled else { return }
        heavyGenerator.impactOccurred()
    }

    static func success() {
        guard isEnabled else { return }
        notification.notificationOccurred(.success)
    }

    static func warning() {
        guard isEnabled else { return }
        notification.notificationOccurred(.warning)
    }

    static func failure() {
        guard isEnabled else { return }
        notification.notificationOccurred(.error)
    }
}
