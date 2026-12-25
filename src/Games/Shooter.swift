import SwiftUI
import Combine

// MARK: - 吧台防线（竖版射击）

struct Enemy {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var hp: Int
    var kind: Int      // 0 酒虫 1 飞蛾 2 醉汉（血厚）
    var wobble: CGFloat
    var id = UUID()
}

struct Shot {
    var x: CGFloat
    var y: CGFloat
    var vy: CGFloat
    var friendly: Bool
}

struct Pickup {
    var x: CGFloat
    var y: CGFloat
    var kind: Int      // 0 三向弹 1 加速 2 补血
}

struct Spark {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var life: CGFloat
    var tint: Color
}

final class ShooterEngine: ObservableObject {
    let width: CGFloat = 420
    let height: CGFloat = 452

    var px: CGFloat = 210
    var lives = 3
    var score = 0
    var wave = 1
    var kills = 0
    var over = false
    var paused = false

    private var autoTimer: Double = 0
    private var rate: Double = 0.26
    private var tripleTimer: Double = 0
    private var rapidTimer: Double = 0
    private var spawnTimer: Double = 0.6
    private var invuln: Double = 0

    var enemies: [Enemy] = []
    var shots: [Shot] = []
    var pickups: [Pickup] = []
    var sparks: [Spark] = []

    let stars: [(CGFloat, CGFloat, CGFloat)] = (0..<46).map { _ in
        (CGFloat.random(in: 0...420), CGFloat.random(in: 0...452), CGFloat.random(in: 0.6...1.8))
    }

    var hasTriple: Bool { tripleTimer > 0 }
    var hasRapid: Bool { rapidTimer > 0 }
    var invulnerable: Bool { invuln > 0 }

    private func refresh() { objectWillChange.send() }

    func reset() {
        px = width / 2
        lives = 3
        score = 0
        wave = 1
        kills = 0
        over = false
        paused = false
        autoTimer = 0
        rate = 0.26
        tripleTimer = 0
        rapidTimer = 0
        spawnTimer = 0.6
        invuln = 0
        enemies = []
        shots = []
        pickups = []
        sparks = []
        refresh()
    }

    func move(_ dx: CGFloat) {
        px = min(max(px + dx, 20), width - 20)
    }

    func tick(_ dt: Double, holding: Bool) {
        guard !over, !paused else { return }

        if tripleTimer > 0 { tripleTimer -= dt }
        if rapidTimer > 0 { rapidTimer -= dt }
        if invuln > 0 { invuln -= dt }

        // 自动开火：纯键盘也不用一直按空格
        autoTimer -= dt
        let interval = rapidTimer > 0 ? rate * 0.5 : rate
        if autoTimer <= 0 {
            autoTimer = interval
            fire()
        }
        if holding { fireQuick() }

        // 敌机
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawnTimer = max(0.34, 1.05 - Double(wave) * 0.05)
            spawn()
        }

        for i in enemies.indices {
            enemies[i].wobble += dt * 3
            enemies[i].x += enemies[i].vx * CGFloat(dt)
            enemies[i].y += enemies[i].vy * CGFloat(dt)
            if enemies[i].x < 16 || enemies[i].x > width - 16 { enemies[i].vx *= -1 }
        }

        // 子弹
        for i in shots.indices { shots[i].y += shots[i].vy * CGFloat(dt) }
        for i in pickups.indices { pickups[i].y += 62 * CGFloat(dt) }
        for i in sparks.indices {
            sparks[i].x += sparks[i].vx * CGFloat(dt)
            sparks[i].y += sparks[i].vy * CGFloat(dt)
            sparks[i].life -= CGFloat(dt) * 2.2
        }
        sparks.removeAll { $0.life <= 0 }

        // 命中判定
        var deadShots = Set<Int>()
        var deadEnemies = Set<Int>()
        for (si, shot) in shots.enumerated() where shot.friendly {
            for (ei, enemy) in enemies.enumerated() where !deadEnemies.contains(ei) {
                if abs(shot.x - enemy.x) < 16 && abs(shot.y - enemy.y) < 15 {
                    deadShots.insert(si)
                    enemies[ei].hp -= 1
                    burst(shot.x, shot.y, .gold, 3)
                    if enemies[ei].hp <= 0 {
                        deadEnemies.insert(ei)
                        score += enemies[ei].kind == 2 ? 30 : 12
                        kills += 1
                        burst(enemy.x, enemy.y, .rose, 12)
                        if Double.random(in: 0..<1) < 0.14 {
                            let kind = Int.random(in: 0...2)
                            pickups.append(Pickup(x: enemy.x, y: enemy.y, kind: kind))
                        }
                        if kills % 12 == 0 { wave += 1 }
                    }
                    break
                }
            }
        }
        shots = shots.enumerated().filter { !deadShots.contains($0.offset) }.map(\.element)
        shots.removeAll { $0.y < -12 || $0.y > height + 12 }
        enemies = enemies.enumerated().filter { !deadEnemies.contains($0.offset) }.map(\.element)

        // 敌机闯到底线 / 撞到调酒师
        var breached = false
        for enemy in enemies {
            if enemy.y > height - 34 && abs(enemy.x - px) < 26 { breached = true }
            if enemy.y > height + 10 { breached = true }
        }
        if breached && invuln <= 0 {
            lives -= 1
            invuln = 1.6
            burst(px, height - 40, .rose, 18)
            enemies.removeAll { $0.y > height - 60 }
            if lives <= 0 { over = true }
        }

        // 接道具
        var taken = Set<Int>()
        for (i, p) in pickups.enumerated() {
            if abs(p.x - px) < 24 && abs(p.y - (height - 36)) < 26 {
                taken.insert(i)
                switch p.kind {
                case 0: tripleTimer = 9
                case 1: rapidTimer = 9
                default: lives = min(lives + 1, 5)
                }
                burst(p.x, p.y, .mint, 8)
            }
        }
        pickups = pickups.enumerated().filter { !taken.contains($0.offset) }.map(\.element)
        pickups.removeAll { $0.y > height + 20 }

        refresh()
    }

    private var lastQuick: Double = 0
    private func fireQuick() { fire(force: true) }

    private func fire(force: Bool = false) {
        let y = height - 46
        if tripleTimer > 0 {
            shots.append(Shot(x: px, y: y, vy: -420, friendly: true))
            shots.append(Shot(x: px - 9, y: y + 6, vy: -400, friendly: true))
            shots.append(Shot(x: px + 9, y: y + 6, vy: -400, friendly: true))
        } else {
            shots.append(Shot(x: px, y: y, vy: -460, friendly: true))
        }
    }

    private func spawn() {
        let kind: Int
        let roll = Double.random(in: 0..<1)
        if wave >= 3 && roll < 0.18 { kind = 2 }
        else if roll < 0.55 { kind = 0 }
        else { kind = 1 }
        let hp = kind == 2 ? 3 : 1
        let speed = CGFloat(34 + Double(wave) * 5) + CGFloat.random(in: 0...16)
        enemies.append(Enemy(x: CGFloat.random(in: 28...(width - 28)),
                             y: -18,
                             vx: CGFloat.random(in: -26...26),
                             vy: speed,
                             hp: hp,
                             kind: kind,
                             wobble: CGFloat.random(in: 0...6)))
    }

    private func burst(_ x: CGFloat, _ y: CGFloat, _ tint: Color, _ n: Int) {
        for _ in 0..<n {
            sparks.append(Spark(x: x, y: y,
                                vx: CGFloat.random(in: -90...90),
                                vy: CGFloat.random(in: -90...90),
                                life: 1,
                                tint: tint))
        }
    }
}

// MARK: - 界面

struct ShooterView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore
    @StateObject private var engine = ShooterEngine()

    let ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GameShell(game: .shooter,
                  hint: "← → 移动 · 自动开火 · P 暂停 · R 重开",
                  onBack: onBack,
                  onRestart: { engine.reset() }) {
            ZStack {
                ShooterStage(engine: engine)
                    .frame(width: engine.width, height: engine.height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

                if engine.over { overCard }
                if engine.paused && !engine.over { pauseCard }
            }
        }
        .onAppear { if engine.score == 0 && engine.lives == 0 { engine.reset() } }
        .onReceive(ticker) { _ in
            let left = KeyRouter.shared.isHeld(123, 0)
            let right = KeyRouter.shared.isHeld(124, 2)
            let dt = 1.0 / 60.0
            if left && !right { engine.move(-250 * CGFloat(dt)) }
            if right && !left { engine.move(250 * CGFloat(dt)) }
            engine.tick(dt, holding: false)
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { engine.reset() }
            if event.chars.lowercased() == "p" { engine.paused.toggle() }
        }
        .onDisappear { store.submit(.shooter, value: engine.score) }
    }

    private var overCard: some View {
        VStack(spacing: 8) {
            Text("吧台失守")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("得分 \(engine.score) · 第 \(engine.wave) 波")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.gold)
            SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .rose) { engine.reset() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .glassCard(radius: 16, tint: .rose, strength: 0.5)
    }

    private var pauseCard: some View {
        VStack(spacing: 6) {
            Text("暂停").font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("按 P 继续").font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassCard(radius: 14, tint: .gold, strength: 0.5)
    }
}

// MARK: - 画面

struct ShooterStage: View {
    @ObservedObject var engine: ShooterEngine

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                // 夜空
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0x141027), Color(hex: 0x08060F)]),
                                               startPoint: .zero,
                                               endPoint: CGPoint(x: 0, y: size.height)))
                for star in engine.stars {
                    ctx.fill(Path(ellipseIn: CGRect(x: star.0, y: star.1, width: star.2, height: star.2)),
                             with: .color(.white.opacity(0.35)))
                }
                // 吧台底线
                let counter = CGRect(x: 0, y: size.height - 16, width: size.width, height: 16)
                ctx.fill(Path(counter), with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x3A2718), Color(hex: 0x1A1109)]),
                    startPoint: CGPoint(x: 0, y: counter.minY),
                    endPoint: CGPoint(x: 0, y: counter.maxY)))
                ctx.stroke(Path { p in
                    p.move(to: CGPoint(x: 0, y: counter.minY))
                    p.addLine(to: CGPoint(x: size.width, y: counter.minY))
                }, with: .color(.gold.opacity(0.55)), lineWidth: 1)

                // 火花
                for spark in engine.sparks {
                    let r = max(0.8, 2.4 * spark.life)
                    ctx.fill(Path(ellipseIn: CGRect(x: spark.x - r, y: spark.y - r, width: r * 2, height: r * 2)),
                             with: .color(spark.tint.opacity(Double(min(1, spark.life)))))
                }

                // 敌机
                for enemy in engine.enemies {
                    let tint: Color = enemy.kind == 2 ? .rose : (enemy.kind == 0 ? .mint : .violet)
                    let s: CGFloat = enemy.kind == 2 ? 15 : 12
                    var body = Path()
                    body.move(to: CGPoint(x: enemy.x, y: enemy.y + s))
                    body.addLine(to: CGPoint(x: enemy.x - s, y: enemy.y - s * 0.6))
                    body.addLine(to: CGPoint(x: enemy.x + s, y: enemy.y - s * 0.6))
                    body.closeSubpath()
                    ctx.fill(body, with: .color(tint.opacity(0.92)))
                    ctx.stroke(body, with: .color(.white.opacity(0.5)), lineWidth: 1)
                    // 眼睛
                    ctx.fill(Path(ellipseIn: CGRect(x: enemy.x - 4, y: enemy.y - 1, width: 3, height: 3)),
                             with: .color(.black.opacity(0.75)))
                    ctx.fill(Path(ellipseIn: CGRect(x: enemy.x + 1, y: enemy.y - 1, width: 3, height: 3)),
                             with: .color(.black.opacity(0.75)))
                }

                // 子弹
                for shot in engine.shots {
                    let rect = CGRect(x: shot.x - 1.6, y: shot.y - 7, width: 3.2, height: 14)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1.6), with: .color(.gold))
                    ctx.fill(Path(roundedRect: rect.insetBy(dx: -1.4, dy: -1.4), cornerRadius: 3),
                             with: .color(.gold.opacity(0.22)))
                }

                // 道具
                for p in engine.pickups {
                    let tint: Color = p.kind == 0 ? .mint : (p.kind == 1 ? .gold : .rose)
                    let rect = CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(tint.opacity(0.9)))
                    ctx.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(.white.opacity(0.7)), lineWidth: 1)
                }

                // 调酒师（玩家）
                let py = size.height - 36
                if !engine.invulnerable || Int(Date().timeIntervalSince1970 * 12) % 2 == 0 {
                    var ship = Path()
                    ship.move(to: CGPoint(x: engine.px, y: py - 16))
                    ship.addLine(to: CGPoint(x: engine.px - 15, y: py + 10))
                    ship.addLine(to: CGPoint(x: engine.px + 15, y: py + 10))
                    ship.closeSubpath()
                    ctx.fill(ship, with: .linearGradient(
                        Gradient(colors: [Color(hex: 0xFFE7BC), Color.gold]),
                        startPoint: CGPoint(x: engine.px, y: py - 16),
                        endPoint: CGPoint(x: engine.px, y: py + 10)))
                    ctx.stroke(ship, with: .color(.white.opacity(0.8)), lineWidth: 1.2)
                    ctx.fill(Path(ellipseIn: CGRect(x: engine.px - 4, y: py - 4, width: 8, height: 8)),
                             with: .color(Color(hex: 0x1A1206)))
                }
            }
            .drawingGroup()

            VStack {
                HStack(spacing: 8) {
                    CountBadge(icon: "star.fill", value: "\(engine.score)", tint: .gold)
                    CountBadge(icon: "wave.3.right", value: "第 \(engine.wave) 波", tint: .violet)
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(0..<max(0, engine.lives), id: \.self) { _ in
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.rose)
                        }
                    }
                    if engine.hasTriple { TagChip(text: "三向", tint: .mint) }
                    if engine.hasRapid { TagChip(text: "速射", tint: .gold) }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                Spacer()
            }
        }
    }
}
