//
//  CanyonGenerator.swift
//  Neon Canyon Raid
//
//  Geração procedural do cânion. Este arquivo é só lógica (não desenha nada):
//  devolve descrições de segmentos que a GameScene transforma em nós e corpos físicos.
//

import CoreGraphics

/// O que pode nascer dentro de um segmento.
enum SpawnKind {
    case mine          // drone estático
    case patroller     // vai de uma margem à outra
    case interceptor   // cruza a tela em diagonal
    case fuel          // célula de energia
    case credit        // ficha de crédito (atraída pelo ímã)
}

/// Um objeto a criar, em coordenadas de MUNDO (y cresce conforme a nave avança).
struct SpawnDescriptor {
    let kind: SpawnKind
    let position: CGPoint
    /// Limites de patrulha (só usados pelo patrulheiro).
    var minX: CGFloat = 0
    var maxX: CGFloat = 0
}

/// Fatia de uma ilha central dentro de um segmento.
struct IslandSlice {
    let center: CGFloat
    let half0: CGFloat   // meia-largura na base do segmento
    let half1: CGFloat   // meia-largura no topo do segmento
}

/// Um trecho vertical do cânion. As margens são retas entre a base (0) e o topo (1).
struct CanyonSegment {
    let index: Int
    let sector: Int
    let y: CGFloat          // base do segmento, em coordenadas de mundo
    let height: CGFloat
    let left0: CGFloat      // margem esquerda na base
    let left1: CGFloat      // margem esquerda no topo
    let right0: CGFloat     // margem direita na base
    let right1: CGFloat     // margem direita no topo
    let island: IslandSlice?
    let hasBarrier: Bool
    var spawns: [SpawnDescriptor]

    /// Margens esquerda e direita na fração `t` (0 = base, 1 = topo).
    func bounds(at t: CGFloat) -> (left: CGFloat, right: CGFloat) {
        (left0 + (left1 - left0) * t, right0 + (right1 - right0) * t)
    }

    /// Faixas navegáveis na fração `t`: uma só, ou duas quando há ilha.
    func passages(at t: CGFloat) -> [ClosedRange<CGFloat>] {
        let b = bounds(at: t)
        guard let island = island else {
            return b.left < b.right ? [b.left...b.right] : []
        }
        let half = island.half0 + (island.half1 - island.half0) * t
        let islandLeft = island.center - half
        let islandRight = island.center + half
        var result: [ClosedRange<CGFloat>] = []
        if b.left < islandLeft { result.append(b.left...islandLeft) }
        if islandRight < b.right { result.append(islandRight...b.right) }
        return result
    }
}

/// Gera segmentos infinitos, um por chamada de `nextSegment()`.
final class CanyonGenerator {

    static let segmentHeight: CGFloat = 120
    /// Segmentos por setor. Os 3 últimos formam o gargalo com a barreira.
    static let segmentsPerSector = 26

    let width: CGFloat
    private(set) var nextIndex = 0

    private var left: CGFloat
    private var right: CGFloat

    private var islandQueue: [(half0: CGFloat, half1: CGFloat)] = []
    private var islandCenter: CGFloat = 0
    private var segmentsSinceIsland = 0
    private var segmentsSinceFuel = 0

    init(width: CGFloat) {
        self.width = width
        self.left = width * 0.12
        self.right = width * 0.88
    }

    /// Y de mundo onde o próximo segmento vai começar.
    var nextY: CGFloat { CGFloat(nextIndex) * Self.segmentHeight }

    func nextSegment() -> CanyonSegment {
        let h = Self.segmentHeight
        let n = Self.segmentsPerSector
        let w = width

        let index = nextIndex
        let sector = index / n + 1
        let pos = index % n
        // Dificuldade de 0 a 10, cresce a cada setor.
        let d = CGFloat(min(sector - 1, 10))

        let margin = w * 0.05
        let gateHalf = w * 0.19

        let l0 = left
        let r0 = right
        var l1 = l0
        var r1 = r0
        var island: IslandSlice? = nil
        var hasBarrier = false

        if pos >= n - 3 {
            // Gargalo: afunila até o portão e mantém reto; a barreira fica no meio.
            l1 = w / 2 - gateHalf
            r1 = w / 2 + gateHalf
            hasBarrier = (pos == n - 2)
            islandQueue.removeAll()
        } else if pos < 2 {
            // Respiro depois da barreira (e no começo da partida).
            l1 = w * 0.12
            r1 = w * 0.88
        } else if !islandQueue.isEmpty {
            // Ilha em andamento: o cânion fica largo e o rio se bifurca.
            let slice = islandQueue.removeFirst()
            island = IslandSlice(center: islandCenter, half0: slice.half0, half1: slice.half1)
            l1 = margin
            r1 = w - margin
            segmentsSinceIsland = 0
        } else if let length = islandLengthIfStarting(pos: pos, d: d) {
            // Segmento de entrada: abre o cânion antes de a ilha aparecer.
            l1 = margin
            r1 = w - margin
            planIsland(length: length)
        } else {
            // Passeio aleatório das margens, mais estreito e mais brusco a cada setor.
            segmentsSinceIsland += 1
            let minWidth = max(w * 0.36, w * (0.62 - 0.026 * d))
            let maxWidth = w * 0.86
            let targetWidth = CGFloat.random(in: minWidth...maxWidth)
            let maxShift = h * (0.38 + 0.03 * d)

            let lowCenter = margin + targetWidth / 2
            let highCenter = w - margin - targetWidth / 2
            var center = (l0 + r0) / 2 + CGFloat.random(in: -maxShift...maxShift)
            center = min(max(center, lowCenter), highCenter)

            var nl = center - targetWidth / 2
            var nr = center + targetWidth / 2
            // Limita a inclinação das paredes para o trecho ser sempre pilotável.
            nl = min(max(nl, l0 - maxShift), l0 + maxShift)
            nr = min(max(nr, r0 - maxShift), r0 + maxShift)
            if nr - nl < minWidth {
                let mid = (nl + nr) / 2
                nl = mid - minWidth / 2
                nr = mid + minWidth / 2
            }
            l1 = max(nl, margin)
            r1 = min(nr, w - margin)
        }

        var segment = CanyonSegment(
            index: index, sector: sector, y: CGFloat(index) * h, height: h,
            left0: l0, left1: l1, right0: r0, right1: r1,
            island: island, hasBarrier: hasBarrier, spawns: []
        )

        // Nada nasce no gargalo, no primeiro segmento do setor nem na largada.
        let isStartOfRun = (sector == 1 && pos < 3)
        if pos >= 1 && pos < n - 3 && !isStartOfRun {
            segment.spawns = makeSpawns(for: segment, d: d, sector: sector)
        }

        left = l1
        right = r1
        nextIndex += 1
        return segment
    }

    // MARK: - Ilhas

    /// Decide se uma ilha começa agora; devolve o comprimento dela em segmentos.
    private func islandLengthIfStarting(pos: Int, d: CGFloat) -> Int? {
        guard segmentsSinceIsland >= 5 else { return nil }
        guard CGFloat.random(in: 0...1) < 0.22 + 0.02 * d else { return nil }
        let length = Int.random(in: 3...5)
        // A ilha precisa terminar antes do gargalo (1 segmento de entrada + ilha).
        guard pos + 1 + length < Self.segmentsPerSector - 3 else { return nil }
        return length
    }

    private func planIsland(length: Int) {
        let maxHalf = width * CGFloat.random(in: 0.10...0.17)
        let tip: CGFloat = 3
        // Perfil: ponta fina, corpo largo, ponta fina.
        var profile: [CGFloat] = [tip]
        for _ in 0..<(length - 1) { profile.append(maxHalf) }
        profile.append(tip)

        islandQueue.removeAll()
        for i in 0..<length {
            islandQueue.append((half0: profile[i], half1: profile[i + 1]))
        }
        islandCenter = width / 2 + CGFloat.random(in: -width * 0.05...width * 0.05)
        segmentsSinceIsland = 0
    }

    // MARK: - Objetos

    private func makeSpawns(for segment: CanyonSegment, d: CGFloat, sector: Int) -> [SpawnDescriptor] {
        var result: [SpawnDescriptor] = []
        let midY = segment.y + segment.height * 0.5

        // Só usa faixas com espaço para o objeto e para a nave desviar.
        var free = segment.passages(at: 0.5)
            .filter { $0.upperBound - $0.lowerBound > 70 }
            .shuffled()
        guard !free.isEmpty else { return [] }

        // 1) Célula de energia: mais rara a cada setor, mas nunca rara demais.
        segmentsSinceFuel += 1
        let fuelGap = 4 + Int(d / 3)
        let fuelIsDue = segmentsSinceFuel >= fuelGap
        let fuelIsOverdue = segmentsSinceFuel >= fuelGap + 3
        if fuelIsDue && (fuelIsOverdue || CGFloat.random(in: 0...1) < 0.55) {
            let p = free.removeFirst()
            let x = CGFloat.random(in: (p.lowerBound + 28)...(p.upperBound - 28))
            result.append(SpawnDescriptor(kind: .fuel, position: CGPoint(x: x, y: midY)))
            segmentsSinceFuel = 0
        }

        // 2) Inimigo.
        let enemyChance = min(0.40 + 0.045 * d, 0.85)
        if CGFloat.random(in: 0...1) < enemyChance {
            let roll = CGFloat.random(in: 0...1)
            if sector >= 2 && roll < 0.22 {
                // O interceptador vem de fora da tela; não ocupa faixa.
                let fromLeft = Bool.random()
                let x = fromLeft ? -40 : width + 40
                result.append(SpawnDescriptor(kind: .interceptor, position: CGPoint(x: x, y: midY)))
            } else if let p = free.first {
                free.removeFirst()
                let lower = p.lowerBound + 24
                let upper = p.upperBound - 24
                let x = CGFloat.random(in: lower...upper)
                let kind: SpawnKind = roll < 0.6 ? .patroller : .mine
                result.append(SpawnDescriptor(kind: kind, position: CGPoint(x: x, y: midY),
                                              minX: lower, maxX: upper))
            }
        }

        // 3) Fichas de crédito: numa faixa livre, ou em segmento vazio.
        if let p = free.first, CGFloat.random(in: 0...1) < 0.5 {
            let x = (p.lowerBound + p.upperBound) / 2
            for offset in [-32, 0, 32] as [CGFloat] {
                result.append(SpawnDescriptor(kind: .credit, position: CGPoint(x: x, y: midY + offset)))
            }
        }

        return result
    }
}
