//
//  GameScene.swift
//  Neon Canyon Raid
//
//  Motor do jogo em SpriteKit. Tudo é desenhado com formas vetoriais (sem imagens).
//
//  Coordenadas: `worldNode` guarda o cenário em coordenadas de MUNDO e desce conforme
//  `distance` cresce. A nave e os tiros ficam em coordenadas de TELA.
//  Y de tela de um objeto do mundo = position.y - distance.
//

import SpriteKit
import UIKit

// MARK: - Categorias de colisão

struct PhysicsCategory {
    static let none: UInt32 = 0
    static let ship: UInt32 = 1 << 0      // Nave
    static let bullet: UInt32 = 1 << 1    // Tiro
    static let wall: UInt32 = 1 << 2      // Parede do cânion e ilhas
    static let enemy: UInt32 = 1 << 3     // Inimigo
    static let fuel: UInt32 = 1 << 4      // Célula de energia
    static let barrier: UInt32 = 1 << 5   // Barreira de setor
}

// MARK: - Nós com estado

/// Inimigo: guarda vida e movimento.
final class EnemyNode: SKNode {
    let kind: SpawnKind
    var hp: Int
    var vx: CGFloat = 0
    var vy: CGFloat = 0
    var minX: CGFloat = 0
    var maxX: CGFloat = 0
    var activated = false

    init(kind: SpawnKind, hp: Int) {
        self.kind = kind
        self.hp = hp
        super.init()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) não é usado")
    }
}

/// Barreira de setor: precisa de vários tiros.
final class BarrierNode: SKNode {
    var hp: Int

    init(hp: Int) {
        self.hp = hp
        super.init()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) não é usado")
    }
}

// MARK: - Paleta

private enum Palette {
    static let background = SKColor(red: 0.03, green: 0.02, blue: 0.09, alpha: 1)
    static let wallFill = SKColor(red: 0.11, green: 0.03, blue: 0.22, alpha: 1)
    static let wallEdge = SKColor(red: 1.00, green: 0.18, blue: 0.75, alpha: 1)
    static let ship = SKColor(red: 0.15, green: 0.95, blue: 1.00, alpha: 1)
    static let shipExclusive = SKColor(red: 1.00, green: 0.82, blue: 0.25, alpha: 1)
    static let bullet = SKColor(red: 0.85, green: 1.00, blue: 1.00, alpha: 1)
    static let mine = SKColor(red: 1.00, green: 0.25, blue: 0.30, alpha: 1)
    static let patroller = SKColor(red: 1.00, green: 0.55, blue: 0.15, alpha: 1)
    static let interceptor = SKColor(red: 0.70, green: 0.40, blue: 1.00, alpha: 1)
    static let fuel = SKColor(red: 0.25, green: 1.00, blue: 0.55, alpha: 1)
    static let credit = SKColor(red: 1.00, green: 0.90, blue: 0.30, alpha: 1)
    static let barrier = SKColor(red: 1.00, green: 0.75, blue: 0.10, alpha: 1)
}

private func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T {
    min(max(value, low), high)
}

// MARK: - Cena

final class GameScene: SKScene, SKPhysicsContactDelegate {

    weak var gameState: GameState?

    private enum Phase { case running, paused, dead }
    private var phase: Phase = .running

    private let loadout: ShipLoadout
    private var didSetup = false

    // Camadas
    private let starLayer = SKNode()
    private let worldNode = SKNode()
    private let bulletLayer = SKNode()
    private let ship = SKNode()
    private var flame: SKShapeNode?

    // Cenário
    private var generator = CanyonGenerator(width: 390)
    private var segments: [(data: CanyonSegment, node: SKNode)] = []
    private var stars: [SKSpriteNode] = []

    // Entidades vivas
    private var enemies: [EnemyNode] = []
    private var barriers: [BarrierNode] = []
    private var credits: [SKNode] = []
    private var bullets: [SKSpriteNode] = []

    // Contatos em andamento (avaliados a cada quadro)
    private var hazardContacts = Set<SKNode>()
    private var fuelContacts = Set<SKNode>()

    // Estado da partida
    private var distance: CGFloat = 0
    private let baseSpeed: CGFloat = 230
    private var currentSpeed: CGFloat = 230
    private var throttle: CGFloat = 0
    private var targetThrottle: CGFloat = 0
    private var targetX: CGFloat = 0
    private var energy: CGFloat = 100
    private var scoreValue: CGFloat = 0
    private var creditsCollected = 0
    private var sector = 1
    private var invulnerableTime: CGFloat = 0

    // Temporizadores
    private var lastUpdate: TimeInterval = 0
    private var fireTimer: TimeInterval = 0
    private var hudTimer: CGFloat = 0
    private var refuelBlipTimer: CGFloat = 0

    // Toque
    private var activeTouch: UITouch?
    private var touchOrigin: CGPoint = .zero
    private var lastTouchX: CGFloat = 0

    // MARK: Inicialização

    init(size: CGSize, loadout: ShipLoadout) {
        self.loadout = loadout
        super.init(size: size)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) não é usado")
    }

    override func didMove(to view: SKView) {
        guard !didSetup else { return }
        didSetup = true

        backgroundColor = Palette.background
        physicsWorld.gravity = .zero
        physicsWorld.contactDelegate = self
        view.isMultipleTouchEnabled = false

        generator = CanyonGenerator(width: size.width)
        energy = loadout.maxEnergy
        targetX = size.width / 2
        currentSpeed = baseSpeed

        starLayer.zPosition = -10
        worldNode.zPosition = 0
        bulletLayer.zPosition = 5
        addChild(starLayer)
        addChild(worldNode)
        addChild(bulletLayer)

        buildStars()
        buildShip()
        fillSegments()
    }

    // MARK: Construção dos elementos fixos

    private func buildStars() {
        for _ in 0..<36 {
            let side = CGFloat.random(in: 1...2.5)
            let star = SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
            star.alpha = CGFloat.random(in: 0.15...0.55)
            star.position = CGPoint(x: CGFloat.random(in: 0...size.width),
                                    y: CGFloat.random(in: 0...size.height))
            starLayer.addChild(star)
            stars.append(star)
        }
    }

    private func buildShip() {
        let color = loadout.useExclusiveShip ? Palette.shipExclusive : Palette.ship

        // Chama do motor (atrás do casco).
        let flamePath = polygonPath([CGPoint(x: -5, y: -10), CGPoint(x: 5, y: -10), CGPoint(x: 0, y: -26)])
        let flameNode = SKShapeNode(path: flamePath)
        flameNode.fillColor = SKColor(red: 1.0, green: 0.6, blue: 0.2, alpha: 0.9)
        flameNode.strokeColor = .clear
        flameNode.lineWidth = 0
        flameNode.zPosition = 0
        ship.addChild(flameNode)
        flame = flameNode

        // Casco: a nave exclusiva tem asas em flecha dupla.
        let hullPoints: [CGPoint]
        if loadout.useExclusiveShip {
            hullPoints = [
                CGPoint(x: 0, y: 22), CGPoint(x: 7, y: 2), CGPoint(x: 18, y: -6),
                CGPoint(x: 16, y: -15), CGPoint(x: 5, y: -9), CGPoint(x: 0, y: -13),
                CGPoint(x: -5, y: -9), CGPoint(x: -16, y: -15), CGPoint(x: -18, y: -6),
                CGPoint(x: -7, y: 2)
            ]
        } else {
            hullPoints = [
                CGPoint(x: 0, y: 20), CGPoint(x: 14, y: -14),
                CGPoint(x: 0, y: -7), CGPoint(x: -14, y: -14)
            ]
        }
        let hull = SKShapeNode(path: polygonPath(hullPoints))
        hull.fillColor = color.withAlphaComponent(0.22)
        hull.strokeColor = color
        hull.lineWidth = 2
        hull.glowWidth = 3
        hull.zPosition = 1
        ship.addChild(hull)

        // Cabine.
        let cockpit = SKShapeNode(circleOfRadius: 3)
        cockpit.fillColor = .white
        cockpit.strokeColor = .clear
        cockpit.lineWidth = 0
        cockpit.position = CGPoint(x: 0, y: 3)
        cockpit.zPosition = 2
        ship.addChild(cockpit)

        // Corpo físico um pouco menor que o desenho, para ser justo com o jogador.
        // Triângulo convexo em sentido anti-horário.
        let bodyPath = polygonPath([CGPoint(x: 0, y: 17), CGPoint(x: -11, y: -12), CGPoint(x: 11, y: -12)])
        let body = SKPhysicsBody(polygonFrom: bodyPath)
        body.isDynamic = true
        body.affectedByGravity = false
        body.allowsRotation = false
        body.categoryBitMask = PhysicsCategory.ship
        body.collisionBitMask = PhysicsCategory.none
        body.contactTestBitMask = PhysicsCategory.wall | PhysicsCategory.enemy
            | PhysicsCategory.fuel | PhysicsCategory.barrier
        ship.physicsBody = body

        ship.position = CGPoint(x: size.width / 2, y: size.height * 0.20)
        ship.zPosition = 10
        addChild(ship)
    }

    // MARK: Cenário procedural

    /// Garante segmentos até um pouco acima da tela e descarta os que ficaram para trás.
    private func fillSegments() {
        let h = CanyonGenerator.segmentHeight
        while generator.nextY < distance + size.height + h * 2 {
            let segment = generator.nextSegment()
            let node = buildSegmentNode(segment)
            worldNode.addChild(node)
            segments.append((data: segment, node: node))
            for spawn in segment.spawns { spawnEntity(spawn, sector: segment.sector) }
            if segment.hasBarrier { spawnBarrier(in: segment) }
        }
        while let first = segments.first, first.data.y + first.data.height < distance - h {
            first.node.removeFromParent()
            segments.removeFirst()
        }
    }

    private func polygonPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// Pedaço sólido de parede (trapézio convexo, anti-horário) com corpo físico.
    private func wallNode(_ points: [CGPoint]) -> SKShapeNode {
        let path = polygonPath(points)
        let node = SKShapeNode(path: path)
        node.fillColor = Palette.wallFill
        node.strokeColor = .clear
        node.lineWidth = 0
        node.zPosition = 1

        let body = SKPhysicsBody(polygonFrom: path)
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.wall
        body.collisionBitMask = PhysicsCategory.none
        body.contactTestBitMask = PhysicsCategory.ship | PhysicsCategory.bullet
        node.physicsBody = body
        return node
    }

    /// Linha de neon na borda da parede (só visual).
    private func edgeNode(from a: CGPoint, to b: CGPoint) -> SKShapeNode {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        let node = SKShapeNode(path: path)
        node.strokeColor = Palette.wallEdge
        node.lineWidth = 2.5
        node.glowWidth = 4
        node.lineCap = .round
        node.zPosition = 2
        return node
    }

    private func buildSegmentNode(_ s: CanyonSegment) -> SKNode {
        let node = SKNode()
        node.position = CGPoint(x: 0, y: s.y)

        let h = s.height
        let top = h + 1          // 1 pt de sobra evita frestas entre segmentos
        let outside: CGFloat = 60
        let w = size.width

        // Margem esquerda.
        node.addChild(wallNode([
            CGPoint(x: -outside, y: 0), CGPoint(x: s.left0, y: 0),
            CGPoint(x: s.left1, y: top), CGPoint(x: -outside, y: top)
        ]))
        node.addChild(edgeNode(from: CGPoint(x: s.left0, y: 0), to: CGPoint(x: s.left1, y: h)))

        // Margem direita.
        node.addChild(wallNode([
            CGPoint(x: s.right0, y: 0), CGPoint(x: w + outside, y: 0),
            CGPoint(x: w + outside, y: top), CGPoint(x: s.right1, y: top)
        ]))
        node.addChild(edgeNode(from: CGPoint(x: s.right0, y: 0), to: CGPoint(x: s.right1, y: h)))

        // Ilha central (bifurcação).
        if let island = s.island {
            let c = island.center
            node.addChild(wallNode([
                CGPoint(x: c - island.half0, y: 0), CGPoint(x: c + island.half0, y: 0),
                CGPoint(x: c + island.half1, y: top), CGPoint(x: c - island.half1, y: top)
            ]))
            node.addChild(edgeNode(from: CGPoint(x: c - island.half0, y: 0),
                                   to: CGPoint(x: c - island.half1, y: h)))
            node.addChild(edgeNode(from: CGPoint(x: c + island.half0, y: 0),
                                   to: CGPoint(x: c + island.half1, y: h)))
        }
        return node
    }

    // MARK: Criação de entidades

    private func spawnEntity(_ spawn: SpawnDescriptor, sector spawnSector: Int) {
        let d = CGFloat(min(spawnSector - 1, 10))
        switch spawn.kind {
        case .mine:
            spawnMine(spawn)
        case .patroller:
            spawnPatroller(spawn, difficulty: d)
        case .interceptor:
            spawnInterceptor(spawn, difficulty: d)
        case .fuel:
            spawnFuel(spawn)
        case .credit:
            spawnCredit(spawn)
        }
    }

    private func configureEnemyBody(_ body: SKPhysicsBody) {
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.enemy
        body.collisionBitMask = PhysicsCategory.none
        body.contactTestBitMask = PhysicsCategory.ship | PhysicsCategory.bullet
    }

    /// Drone estático: losango com espinhos, girando devagar.
    private func spawnMine(_ spawn: SpawnDescriptor) {
        let enemy = EnemyNode(kind: .mine, hp: 1)
        enemy.position = spawn.position
        enemy.zPosition = 3

        var points: [CGPoint] = []
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4
            let radius: CGFloat = (i % 2 == 0) ? 15 : 7
            points.append(CGPoint(x: cos(angle) * radius, y: sin(angle) * radius))
        }
        let shape = SKShapeNode(path: polygonPath(points))
        shape.fillColor = Palette.mine.withAlphaComponent(0.25)
        shape.strokeColor = Palette.mine
        shape.lineWidth = 2
        shape.glowWidth = 3
        shape.run(.repeatForever(.rotate(byAngle: .pi * 2, duration: 4)))
        enemy.addChild(shape)

        let body = SKPhysicsBody(circleOfRadius: 12)
        configureEnemyBody(body)
        enemy.physicsBody = body

        worldNode.addChild(enemy)
        enemies.append(enemy)
    }

    /// Patrulheiro: vai e volta entre as margens da faixa onde nasceu.
    private func spawnPatroller(_ spawn: SpawnDescriptor, difficulty d: CGFloat) {
        let enemy = EnemyNode(kind: .patroller, hp: 1)
        enemy.position = spawn.position
        enemy.zPosition = 3
        enemy.minX = spawn.minX
        enemy.maxX = spawn.maxX
        let speed = 70 + 12 * d
        enemy.vx = Bool.random() ? speed : -speed

        let shape = SKShapeNode(path: polygonPath([
            CGPoint(x: -18, y: 0), CGPoint(x: -8, y: 8), CGPoint(x: 8, y: 8),
            CGPoint(x: 18, y: 0), CGPoint(x: 8, y: -8), CGPoint(x: -8, y: -8)
        ]))
        shape.fillColor = Palette.patroller.withAlphaComponent(0.25)
        shape.strokeColor = Palette.patroller
        shape.lineWidth = 2
        shape.glowWidth = 3
        enemy.addChild(shape)

        let eye = SKShapeNode(rectOf: CGSize(width: 12, height: 3), cornerRadius: 1.5)
        eye.fillColor = Palette.patroller
        eye.strokeColor = .clear
        eye.lineWidth = 0
        eye.zPosition = 1
        enemy.addChild(eye)

        let body = SKPhysicsBody(rectangleOf: CGSize(width: 32, height: 14))
        configureEnemyBody(body)
        enemy.physicsBody = body

        worldNode.addChild(enemy)
        enemies.append(enemy)
    }

    /// Interceptador: espera fora da tela e cruza em diagonal quando entra em cena.
    private func spawnInterceptor(_ spawn: SpawnDescriptor, difficulty d: CGFloat) {
        let enemy = EnemyNode(kind: .interceptor, hp: 2)
        enemy.position = spawn.position
        enemy.zPosition = 3
        let fromLeft = spawn.position.x < size.width / 2
        let speed = 150 + 15 * d
        enemy.vx = fromLeft ? speed : -speed
        enemy.vy = -90

        // Desenhado apontando para cima; gira para a direção do voo na tela.
        let shape = SKShapeNode(path: polygonPath([
            CGPoint(x: 0, y: 18), CGPoint(x: 12, y: -12),
            CGPoint(x: 0, y: -5), CGPoint(x: -12, y: -12)
        ]))
        shape.fillColor = Palette.interceptor.withAlphaComponent(0.25)
        shape.strokeColor = Palette.interceptor
        shape.lineWidth = 2
        shape.glowWidth = 3
        shape.zRotation = atan2(enemy.vy - baseSpeed, enemy.vx) - .pi / 2
        enemy.addChild(shape)

        let body = SKPhysicsBody(circleOfRadius: 13)
        configureEnemyBody(body)
        enemy.physicsBody = body

        worldNode.addChild(enemy)
        enemies.append(enemy)
    }

    /// Célula de energia: recarrega ao sobrevoar; se levar tiro, some e vira pontos.
    private func spawnFuel(_ spawn: SpawnDescriptor) {
        let node = SKNode()
        node.name = "fuel"
        node.position = spawn.position
        node.zPosition = 3

        let cellSize = CGSize(width: 36, height: 78)
        let shape = SKShapeNode(rectOf: cellSize, cornerRadius: 8)
        shape.fillColor = Palette.fuel.withAlphaComponent(0.18)
        shape.strokeColor = Palette.fuel
        shape.lineWidth = 2
        shape.glowWidth = 3
        node.addChild(shape)

        // "FUEL" escrito de cima para baixo, uma letra por linha.
        let letters = ["F", "U", "E", "L"]
        for (i, letter) in letters.enumerated() {
            let label = SKLabelNode(fontNamed: "Menlo-Bold")
            label.text = letter
            label.fontSize = 13
            label.fontColor = Palette.fuel
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
            label.position = CGPoint(x: 0, y: 24 - CGFloat(i) * 16)
            label.zPosition = 1
            node.addChild(label)
        }

        let body = SKPhysicsBody(rectangleOf: cellSize)
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.fuel
        body.collisionBitMask = PhysicsCategory.none
        body.contactTestBitMask = PhysicsCategory.ship | PhysicsCategory.bullet
        node.physicsBody = body

        worldNode.addChild(node)
    }

    /// Ficha de crédito. Não usa física: a coleta é por distância (ver `updateCredits`).
    private func spawnCredit(_ spawn: SpawnDescriptor) {
        let shape = SKShapeNode(path: polygonPath([
            CGPoint(x: 0, y: 8), CGPoint(x: 6, y: 0), CGPoint(x: 0, y: -8), CGPoint(x: -6, y: 0)
        ]))
        shape.fillColor = Palette.credit.withAlphaComponent(0.35)
        shape.strokeColor = Palette.credit
        shape.lineWidth = 1.5
        shape.glowWidth = 2
        shape.position = spawn.position
        shape.zPosition = 3
        shape.run(.repeatForever(.sequence([
            .scaleX(to: 0.3, duration: 0.4),
            .scaleX(to: 1.0, duration: 0.4)
        ])))
        worldNode.addChild(shape)
        credits.append(shape)
    }

    /// Barreira de setor: fecha o portão do gargalo de margem a margem.
    private func spawnBarrier(in segment: CanyonSegment) {
        let b = segment.bounds(at: 0.5)
        let width = b.right - b.left
        let barrier = BarrierNode(hp: min(3 + segment.sector, 12))
        barrier.position = CGPoint(x: (b.left + b.right) / 2, y: segment.y + segment.height / 2)
        barrier.zPosition = 3

        let barSize = CGSize(width: width, height: 22)
        let shape = SKShapeNode(rectOf: barSize, cornerRadius: 4)
        shape.name = "shape"
        shape.fillColor = Palette.barrier.withAlphaComponent(0.30)
        shape.strokeColor = Palette.barrier
        shape.lineWidth = 2.5
        shape.glowWidth = 5
        barrier.addChild(shape)

        // Listras internas, para parecer uma comporta.
        let stripes = max(Int(width / 18), 2)
        for i in 1..<stripes {
            let x = -width / 2 + CGFloat(i) * (width / CGFloat(stripes))
            let stripe = SKSpriteNode(color: Palette.barrier, size: CGSize(width: 2, height: 14))
            stripe.position = CGPoint(x: x, y: 0)
            stripe.zPosition = 1
            barrier.addChild(stripe)
        }

        let body = SKPhysicsBody(rectangleOf: barSize)
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.barrier
        body.collisionBitMask = PhysicsCategory.none
        body.contactTestBitMask = PhysicsCategory.ship | PhysicsCategory.bullet
        barrier.physicsBody = body

        worldNode.addChild(barrier)
        barriers.append(barrier)
    }

    // MARK: Toque (1 dedo)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard phase == .running, activeTouch == nil, let touch = touches.first else { return }
        activeTouch = touch
        let p = touch.location(in: self)
        touchOrigin = p
        lastTouchX = p.x
        fireTimer = 0   // atira já no primeiro toque
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard phase == .running, let touch = activeTouch, touches.contains(touch) else { return }
        let p = touch.location(in: self)
        // Movimento relativo: a nave anda o quanto o dedo andou, não pula para o dedo.
        targetX = clamp(targetX + (p.x - lastTouchX) * 1.2, 16, size.width - 16)
        lastTouchX = p.x
        // Vertical em relação ao ponto onde o dedo encostou: acima acelera, abaixo freia.
        targetThrottle = clamp((p.y - touchOrigin.y) / 100, -1, 1)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseTouch(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseTouch(touches)
    }

    private func releaseTouch(_ touches: Set<UITouch>) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        targetThrottle = 0
    }

    // MARK: Laço principal

    override func update(_ currentTime: TimeInterval) {
        let elapsed = lastUpdate == 0 ? 0 : min(currentTime - lastUpdate, 1.0 / 30.0)
        lastUpdate = currentTime
        guard phase == .running, elapsed > 0 else { return }
        let dt = CGFloat(elapsed)

        // 1) Velocidade: setor multiplica; dedo para cima acelera, para baixo freia.
        throttle += (targetThrottle - throttle) * min(1, dt * 6)
        let sectorMultiplier = min(1 + 0.08 * CGFloat(sector - 1), 2.0)
        let throttleFactor = throttle >= 0 ? 1 + 0.65 * throttle : 1 + 0.45 * throttle
        let targetSpeed = baseSpeed * sectorMultiplier * throttleFactor
        currentSpeed += (targetSpeed - currentSpeed) * min(1, dt * 5)

        // 2) Rolagem do mundo.
        distance += currentSpeed * dt
        worldNode.position.y = -distance
        for star in stars {
            star.position.y -= currentSpeed * 0.25 * dt
            if star.position.y < -4 {
                star.position.y += size.height + 8
                star.position.x = CGFloat.random(in: 0...size.width)
            }
        }

        // 3) Nave: segue o alvo com suavidade e inclina na curva.
        let previousX = ship.position.x
        ship.position.x += (targetX - previousX) * min(1, dt * 14)
        ship.zRotation = clamp(-(targetX - ship.position.x) * 0.012, -0.35, 0.35)
        flame?.yScale = max(0.4, 1 + throttle * 0.7 + CGFloat.random(in: -0.1...0.1))

        // 4) Tiro automático enquanto o dedo está na tela.
        if activeTouch != nil {
            fireTimer -= elapsed
            if fireTimer <= 0 {
                fire()
                fireTimer = loadout.fireInterval
            }
        }

        updateBullets(dt)
        updateEnemies(dt)
        updateCredits(dt)
        updateBarriers()
        updateEnergy(dt)

        // 5) Pontos por distância; voar acelerado rende mais.
        scoreValue += currentSpeed * dt * 0.06 * (1 + 0.5 * max(throttle, 0))

        // 6) Colisões fatais (ignoradas durante a invulnerabilidade pós-recarga).
        if invulnerableTime > 0 { invulnerableTime -= dt }
        hazardContacts = hazardContacts.filter { $0.scene != nil }
        if phase == .running && invulnerableTime <= 0 && !hazardContacts.isEmpty {
            die()
        }

        fillSegments()

        // 7) HUD em SwiftUI: 10 atualizações por segundo bastam.
        hudTimer += dt
        if hudTimer >= 0.1 {
            hudTimer = 0
            pushHUD()
        }
    }

    private func pushHUD() {
        gameState?.updateHUD(score: Int(scoreValue),
                             energyFraction: Double(max(energy, 0) / loadout.maxEnergy),
                             sector: sector)
    }

    // MARK: Atualizações por quadro

    private func fire() {
        let bullet = SKSpriteNode(color: Palette.bullet, size: CGSize(width: 4, height: 16))
        bullet.position = CGPoint(x: ship.position.x, y: ship.position.y + 26)

        let body = SKPhysicsBody(rectangleOf: bullet.size)
        body.isDynamic = true
        body.affectedByGravity = false
        body.usesPreciseCollisionDetection = true
        body.categoryBitMask = PhysicsCategory.bullet
        body.collisionBitMask = PhysicsCategory.none
        body.contactTestBitMask = PhysicsCategory.wall | PhysicsCategory.enemy
            | PhysicsCategory.fuel | PhysicsCategory.barrier
        bullet.physicsBody = body

        bulletLayer.addChild(bullet)
        bullets.append(bullet)
        SoundManager.shared.play(.shoot)
        Haptics.shot()
    }

    private func updateBullets(_ dt: CGFloat) {
        var kept: [SKSpriteNode] = []
        for bullet in bullets {
            guard bullet.parent != nil else { continue }
            bullet.position.y += 900 * dt
            if bullet.position.y > size.height + 20 {
                bullet.removeFromParent()
            } else {
                kept.append(bullet)
            }
        }
        bullets = kept
    }

    private func updateEnemies(_ dt: CGFloat) {
        var kept: [EnemyNode] = []
        for enemy in enemies {
            guard enemy.parent != nil else { continue }
            let screenY = enemy.position.y - distance

            switch enemy.kind {
            case .patroller:
                if enemy.maxX - enemy.minX > 10 {
                    enemy.position.x += enemy.vx * dt
                    if enemy.position.x <= enemy.minX {
                        enemy.position.x = enemy.minX
                        enemy.vx = abs(enemy.vx)
                    } else if enemy.position.x >= enemy.maxX {
                        enemy.position.x = enemy.maxX
                        enemy.vx = -abs(enemy.vx)
                    }
                }
            case .interceptor:
                if !enemy.activated && screenY < size.height * 0.92 {
                    enemy.activated = true
                }
                if enemy.activated {
                    enemy.position.x += enemy.vx * dt
                    enemy.position.y += enemy.vy * dt
                }
            default:
                break
            }

            let goneBelow = screenY < -100
            let goneSideways = enemy.activated
                && (enemy.position.x < -90 || enemy.position.x > size.width + 90)
            if goneBelow || goneSideways {
                enemy.removeFromParent()
            } else {
                kept.append(enemy)
            }
        }
        enemies = kept
    }

    /// Ímã de créditos: puxa as fichas dentro do alcance e coleta ao encostar.
    private func updateCredits(_ dt: CGFloat) {
        let shipWorld = CGPoint(x: ship.position.x, y: distance + ship.position.y)
        var kept: [SKNode] = []
        for chip in credits {
            guard chip.parent != nil else { continue }
            let dx = shipWorld.x - chip.position.x
            let dy = shipWorld.y - chip.position.y
            let dist = sqrt(dx * dx + dy * dy)

            if dist < 24 {
                chip.removeFromParent()
                creditsCollected += 1
                SoundManager.shared.play(.pickup)
                Haptics.light()
                continue
            }
            if dist < loadout.magnetRadius {
                let step = min((520 + currentSpeed) * dt, dist)
                chip.position.x += dx / dist * step
                chip.position.y += dy / dist * step
            }
            if chip.position.y - distance < -60 {
                chip.removeFromParent()
            } else {
                kept.append(chip)
            }
        }
        credits = kept
    }

    /// Se a nave atravessou uma barreira viva (só acontece invulnerável), o setor avança sem prêmio.
    private func updateBarriers() {
        var kept: [BarrierNode] = []
        var passed = 0
        for barrier in barriers {
            guard barrier.scene != nil else { continue }
            if barrier.position.y - distance < ship.position.y - 70 {
                passed += 1
            } else {
                kept.append(barrier)
            }
        }
        barriers = kept
        for _ in 0..<passed { advanceSector() }
    }

    private func updateEnergy(_ dt: CGFloat) {
        // Gasto: maior acelerando, um pouco menor freando.
        let drain = 4.0 * (1 + 0.8 * max(throttle, 0) - 0.15 * max(-throttle, 0))
        energy -= drain * dt

        // Recarga gradual enquanto a nave estiver sobre uma célula.
        fuelContacts = fuelContacts.filter { $0.scene != nil }
        if !fuelContacts.isEmpty && energy < loadout.maxEnergy {
            energy = min(loadout.maxEnergy, energy + loadout.refuelRate * dt)
            refuelBlipTimer -= dt
            if refuelBlipTimer <= 0 {
                refuelBlipTimer = 0.12
                SoundManager.shared.play(.refuel)
                Haptics.light()
            }
        } else {
            refuelBlipTimer = 0
        }

        if energy <= 0 {
            energy = 0
            die()
        }
    }

    // MARK: Contatos físicos

    func didBegin(_ contact: SKPhysicsContact) {
        // Ordena pelo valor da categoria para tratar cada par uma vez só.
        let first: SKPhysicsBody
        let second: SKPhysicsBody
        if contact.bodyA.categoryBitMask <= contact.bodyB.categoryBitMask {
            first = contact.bodyA
            second = contact.bodyB
        } else {
            first = contact.bodyB
            second = contact.bodyA
        }
        guard let nodeA = first.node, let nodeB = second.node else { return }

        switch (first.categoryBitMask, second.categoryBitMask) {

        case (PhysicsCategory.ship, PhysicsCategory.wall),
             (PhysicsCategory.ship, PhysicsCategory.enemy),
             (PhysicsCategory.ship, PhysicsCategory.barrier):
            hazardContacts.insert(nodeB)

        case (PhysicsCategory.ship, PhysicsCategory.fuel):
            fuelContacts.insert(nodeB)

        case (PhysicsCategory.bullet, PhysicsCategory.wall):
            guard nodeA.parent != nil else { return }
            nodeA.removeFromParent()

        case (PhysicsCategory.bullet, PhysicsCategory.enemy):
            guard nodeA.parent != nil, let enemy = nodeB as? EnemyNode, enemy.parent != nil else { return }
            nodeA.removeFromParent()
            hit(enemy)

        case (PhysicsCategory.bullet, PhysicsCategory.fuel):
            guard nodeA.parent != nil, nodeB.parent != nil else { return }
            nodeA.removeFromParent()
            // Risco e recompensa: pontos agora, mas a recarga se perde.
            explode(at: nodeB.position, color: Palette.fuel)
            nodeB.removeFromParent()
            scoreValue += 80
            SoundManager.shared.play(.explosion)
            Haptics.medium()

        case (PhysicsCategory.bullet, PhysicsCategory.barrier):
            guard nodeA.parent != nil, let barrier = nodeB as? BarrierNode, barrier.parent != nil else { return }
            nodeA.removeFromParent()
            hit(barrier)

        default:
            break
        }
    }

    func didEnd(_ contact: SKPhysicsContact) {
        let shipIsA = contact.bodyA.categoryBitMask == PhysicsCategory.ship
        let shipIsB = contact.bodyB.categoryBitMask == PhysicsCategory.ship
        guard shipIsA || shipIsB else { return }
        let other = shipIsA ? contact.bodyB : contact.bodyA
        guard let node = other.node else { return }
        hazardContacts.remove(node)
        fuelContacts.remove(node)
    }

    private func hit(_ enemy: EnemyNode) {
        enemy.hp -= loadout.bulletDamage
        if enemy.hp > 0 {
            flash(enemy)
            SoundManager.shared.play(.hit)
            return
        }
        let color: SKColor
        let points: CGFloat
        switch enemy.kind {
        case .patroller:
            color = Palette.patroller
            points = 60
        case .interceptor:
            color = Palette.interceptor
            points = 100
        default:
            color = Palette.mine
            points = 30
        }
        explode(at: enemy.position, color: color)
        enemy.removeFromParent()
        scoreValue += points
        SoundManager.shared.play(.explosion)
        Haptics.medium()
    }

    private func hit(_ barrier: BarrierNode) {
        barrier.hp -= loadout.bulletDamage
        if barrier.hp > 0 {
            flash(barrier)
            SoundManager.shared.play(.hit)
            Haptics.light()
            return
        }
        // Explosão em três pontos ao longo da barreira.
        let half = barrier.calculateAccumulatedFrame().width / 2
        for offset in [-half * 0.6, 0, half * 0.6] {
            explode(at: CGPoint(x: barrier.position.x + offset, y: barrier.position.y), color: Palette.barrier)
        }
        barrier.removeFromParent()
        scoreValue += 500
        SoundManager.shared.play(.barrier)
        Haptics.heavy()
        advanceSector()
    }

    private func advanceSector() {
        sector += 1
        SoundManager.shared.play(.sector)
        gameState?.showBanner("SETOR \(sector)")
        pushHUD()
    }

    // MARK: Efeitos

    private func flash(_ node: SKNode) {
        node.removeAction(forKey: "flash")
        node.run(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.04),
            .fadeAlpha(to: 1.0, duration: 0.08)
        ]), withKey: "flash")
    }

    /// Explosão vetorial em coordenadas de mundo (acompanha a rolagem).
    private func explode(at worldPoint: CGPoint, color: SKColor) {
        let ring = SKShapeNode(circleOfRadius: 8)
        ring.position = worldPoint
        ring.strokeColor = color
        ring.fillColor = .clear
        ring.lineWidth = 3
        ring.glowWidth = 4
        ring.zPosition = 6
        worldNode.addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 4.5, duration: 0.3), .fadeOut(withDuration: 0.3)]),
            .removeFromParent()
        ]))

        for _ in 0..<10 {
            let spark = SKSpriteNode(color: color, size: CGSize(width: 4, height: 4))
            spark.position = worldPoint
            spark.zPosition = 6
            worldNode.addChild(spark)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let reach = CGFloat.random(in: 30...80)
            let move = SKAction.move(by: CGVector(dx: cos(angle) * reach, dy: sin(angle) * reach), duration: 0.4)
            move.timingMode = .easeOut
            spark.run(.sequence([
                .group([move, .fadeOut(withDuration: 0.4)]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: Fim de partida, recarga de emergência e pausa

    private func die() {
        guard phase == .running else { return }
        phase = .dead
        activeTouch = nil
        targetThrottle = 0

        let color = loadout.useExclusiveShip ? Palette.shipExclusive : Palette.ship
        explode(at: CGPoint(x: ship.position.x, y: distance + ship.position.y), color: color)
        ship.isHidden = true
        SoundManager.shared.play(.gameOver)
        Haptics.failure()
        pushHUD()

        let finalScore = Int(scoreValue)
        let finalCredits = creditsCollected
        // Deixa a explosão aparecer antes de abrir a tela de Game Over.
        run(.sequence([
            .wait(forDuration: 0.9),
            .run { [weak self] in
                self?.gameState?.runEnded(score: finalScore, pickupCredits: finalCredits)
            }
        ]))
    }

    /// Recarga de emergência (anúncio recompensado): continua a mesma partida.
    func revive() {
        guard phase == .dead else { return }

        // Tira da tela os inimigos próximos para a volta ser justa.
        var kept: [EnemyNode] = []
        for enemy in enemies {
            let screenY = enemy.position.y - distance
            if screenY > -120 && screenY < size.height + 120 {
                enemy.removeFromParent()
            } else {
                kept.append(enemy)
            }
        }
        enemies = kept

        // Recoloca a nave no meio da faixa navegável mais larga.
        let x = safeX()
        ship.position.x = x
        targetX = x
        ship.zRotation = 0
        ship.isHidden = false

        energy = max(energy, loadout.maxEnergy * 0.6)
        throttle = 0
        targetThrottle = 0
        invulnerableTime = 2.5
        ship.removeAction(forKey: "blink")
        ship.alpha = 1
        ship.run(.repeat(.sequence([
            .fadeAlpha(to: 0.3, duration: 0.125),
            .fadeAlpha(to: 1.0, duration: 0.125)
        ]), count: 10), withKey: "blink")

        lastUpdate = 0
        phase = .running
        pushHUD()
    }

    /// Centro da faixa mais larga na altura da nave.
    private func safeX() -> CGFloat {
        let worldY = distance + ship.position.y
        for entry in segments {
            let s = entry.data
            guard worldY >= s.y && worldY < s.y + s.height else { continue }
            let t = (worldY - s.y) / s.height
            let widest = s.passages(at: t).max { a, b in
                (a.upperBound - a.lowerBound) < (b.upperBound - b.lowerBound)
            }
            if let p = widest {
                return (p.lowerBound + p.upperBound) / 2
            }
        }
        return size.width / 2
    }

    /// Pausa ou retoma a partida (botão do HUD e saída do app).
    func setGamePaused(_ paused: Bool) {
        guard phase != .dead else { return }
        phase = paused ? .paused : .running
        isPaused = paused
        lastUpdate = 0
        activeTouch = nil
        targetThrottle = 0
    }
}
