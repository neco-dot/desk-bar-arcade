import SwiftUI
import Combine

// MARK: - 酒吧坦克（Tank Trouble 式：子弹弹墙、会打死自己）

struct TBullet {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var owner: Int
    var bounces: Int = 5
    var age: Double = 0
}

struct TTank {
    var x: CGFloat
    var y: CGFloat
    var angle: Double
    var cooldown: Double = 0
    var alive: Bool = true
    var isBot: Bool = true
    var color: Color = .rose
    var think: Double = 0
    var stuck: Double = 0
    var target: Int = 0
}

struct TSpark {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var life: CGFloat
    var tint: Color
}

final class TankEngine: ObservableObject {
    let width: CGFloat = 420
    let height: CGFloat = 508
    let radius: CGFloat = 13
    let speed: CGFloat = 96
    let turnRate: Double = 3.0
    let bulletSpeed: CGFloat = 205

    var walls: [CGRect] = []
    var tanks: [TTank] = []
    var bullets: [TBullet] = []
    var sparks: [TSpark] = []

    var round = 1
    var wins = 0
    var over = false
    var paused = false
    var roundBanner: String = ""
    var bannerTime: Double = 0
    var lives: Int = 3
    var invuln: Double = 0
    var respawn: Double = -1
    var selfKilled = false
    var roundTime: Double = 0

    private var botSpawnTimer: Double = 0

    private var maxBounces: Int { 7 }

    private func refresh() { objectWillChange.send() }

    init() {
        newRound(first: true)
    }

    func reset() {
        round = 1
        wins = 0
        lives = 3
        invuln = 0
        respawn = -1
        over = false
        paused = false
        newRound(first: true)
    }

    // MARK: 场地

    private func newRound(first: Bool = false) {
        bullets = []
        sparks = []
        tanks = []
        walls = makeWalls()

        // 四个角各一辆，你永远在左下
        let m: CGFloat = 52
        let spots: [(CGFloat, CGFloat, Double)] = [
            (m, height - m, -Double.pi / 4),             // 玩家（左下，朝右上）
            (width - m, m, Double.pi * 3 / 4),           // 右上
            (width - m, height - m, Double.pi * 5 / 4),  // 右下
            (m, m, Double.pi / 4)                        // 左上
        ]
        let colors: [Color] = [.gold, .rose, .mint, .violet]
        for (i, s) in spots.enumerated() {
            tanks.append(TTank(x: s.0, y: s.1, angle: s.2,
                               isBot: i != 0, color: colors[i]))
        }
        tanks[0].isBot = false

        if !first {
            round += 1
            showBanner("第 \(round) 关")
        } else {
            showBanner("开打！")
        }
        respawn = -1
        roundTime = 0
        selfKilled = false
        refresh()
    }

    private func makeWalls() -> [CGRect] {
        var out: [CGRect] = []
        let t: CGFloat = 18
        // 外墙
        out.append(CGRect(x: 0, y: 0, width: width, height: t))
        out.append(CGRect(x: 0, y: height - t, width: width, height: t))
        out.append(CGRect(x: 0, y: 0, width: t, height: height))
        out.append(CGRect(x: width - t, y: 0, width: t, height: height))

        // 内部随机方块：四角留空给出生点
        var tries = 0
        while out.count < 12 && tries < 200 {
            tries += 1
            let bw = CGFloat.random(in: 1...2) * 42
            let bh = CGFloat.random(in: 1...2) * 42
            let x = CGFloat.random(in: 0...(width - bw)).rounded()
            let y = CGFloat.random(in: 0...(height - bh)).rounded()
            let rect = CGRect(x: x, y: y, width: bw, height: bh)
            // 不压出生角
            let corners = [
                CGRect(x: 20, y: height - 90, width: 90, height: 90),
                CGRect(x: width - 110, y: 20, width: 90, height: 90),
                CGRect(x: width - 110, y: height - 110, width: 90, height: 90),
                CGRect(x: 20, y: 20, width: 90, height: 90)
            ]
            if corners.contains(where: { $0.intersects(rect.insetBy(dx: -6, dy: -6)) }) { continue }
            if out.contains(where: { $0.insetBy(dx: -14, dy: -14).intersects(rect) }) { continue }
            out.append(rect)
        }
        return out
    }

    // MARK: 碰撞

    private func circleHitsWall(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Bool {
        for w in walls {
            let cx = min(max(x, w.minX), w.maxX)
            let cy = min(max(y, w.minY), w.maxY)
            if (x - cx) * (x - cx) + (y - cy) * (y - cy) < r * r { return true }
        }
        return false
    }

    // MARK: 操作

    func turn(_ dir: Double, dt: Double) {
        guard !over, !paused, tanks[0].alive else { return }
        tanks[0].angle += dir * turnRate * dt
    }

    func drive(_ sign: CGFloat, dt: Double) {
        guard !over, !paused, tanks[0].alive else { return }
        let step = speed * sign * CGFloat(dt)
        let nx = tanks[0].x + cos(tanks[0].angle) * step
        let ny = tanks[0].y + sin(tanks[0].angle) * step
        if !circleHitsWall(nx, tanks[0].y, radius) { tanks[0].x = nx }
        if !circleHitsWall(tanks[0].x, ny, radius) { tanks[0].y = ny }
    }

    func fire() {
        guard !over, !paused, tanks[0].alive, tanks[0].cooldown <= 0 else { return }
        let owned = bullets.filter { $0.owner == 0 }.count
        guard owned < 5 else { return }
        tanks[0].cooldown = 0.22
        spawnBullet(from: tanks[0], owner: 0)
    }

    private func spawnBullet(from t: TTank, owner: Int) {
        let muzzle = radius + 7
        bullets.append(TBullet(x: t.x + cos(t.angle) * muzzle,
                               y: t.y + sin(t.angle) * muzzle,
                               vx: cos(t.angle) * bulletSpeed,
                               vy: sin(t.angle) * bulletSpeed,
                               owner: owner))
        burst(t.x + cos(t.angle) * muzzle, t.y + sin(t.angle) * muzzle, t.color, 3)
    }

    // MARK: 主循环

    func tick(_ dt: Double) {
        guard !over, !paused else { return }
        if bannerTime > 0 { bannerTime -= dt }
        roundTime += dt

        for i in tanks.indices where tanks[i].cooldown > 0 {
            tanks[i].cooldown -= dt
        }

        updateBots(dt)
        updateBullets(dt)

        for i in sparks.indices {
            sparks[i].x += sparks[i].vx * CGFloat(dt)
            sparks[i].y += sparks[i].vy * CGFloat(dt)
            sparks[i].life -= CGFloat(dt) * 2.4
        }
        sparks.removeAll { $0.life <= 0 }

        if invuln > 0 { invuln -= dt }
        if !tanks[0].alive {
            if respawn < 0 { respawn = 1.1 } else { respawn -= dt }
            if respawn <= 0 && lives > 0 {
                revivePlayer()
            }
        }

        refresh()
    }

    private func updateBots(_ dt: Double) {
        for i in 1..<tanks.count where tanks[i].alive {
            // 目标随机挑：一半概率盯着你，一半去和别的机器人互相拆台
            if tanks[i].think <= 0 || !tanks[tanks[i].target].alive || Int.random(in: 0..<1) == 0 {
                var pool = tanks.indices.filter { $0 != i && tanks[$0].alive }
                if tanks[0].alive && Double.random(in: 0..<1) < 0.5 {
                    pool = [0]
                }
                tanks[i].target = pool.randomElement() ?? 0
            }
            let t = tanks[tanks[i].target]
            tanks[i].think -= dt

            let wanted = atan2(t.y - tanks[i].y, t.x - tanks[i].x)
            var diff = wanted - tanks[i].angle
            while diff > .pi { diff -= 2 * .pi }
            while diff < -.pi { diff += 2 * .pi }

            // 转角
            let turnStep = min(abs(diff), turnRate * 0.62 * dt)
            tanks[i].angle += diff > 0 ? turnStep : -turnStep

            let d = sqrt((t.x - tanks[i].x) * (t.x - tanks[i].x) + (t.y - tanks[i].y) * (t.y - tanks[i].y))

            // 正对着目标、且中间不太挡就慢慢往前顶
            if abs(diff) < 0.5 && d > 70 {
                let step = speed * 0.6 * CGFloat(dt)
                let nx = tanks[i].x + cos(tanks[i].angle) * step
                let ny = tanks[i].y + sin(tanks[i].angle) * step
                var moved = false
                if !circleHitsWall(nx, tanks[i].y, radius) { tanks[i].x = nx; moved = true }
                if !circleHitsWall(tanks[i].x, ny, radius) { tanks[i].y = ny; moved = true }
                if !moved { tanks[i].stuck += dt } else { tanks[i].stuck = 0 }
            }

            // 卡住了就乱转一会儿
            if tanks[i].stuck > 0.4 {
                tanks[i].angle += Double.random(in: -1.8...1.8)
                tanks[i].stuck = 0
            }

            // 开火：要对得比较准才打，别当狙击手
            guard roundTime > 4.0 else { continue }
            let mine = bullets.filter { $0.owner == i }.count
            if tanks[i].cooldown <= 0 && mine < 3 {
                if d < 230 && abs(diff) < 0.30 {
                    tanks[i].cooldown = Double.random(in: 2.6...4.2)
                    botsFire(i, error: 0.22)
                } else if d < 95 && abs(diff) < 0.55 {
                    tanks[i].cooldown = 2.2
                    botsFire(i, error: 0.28)
                }
            }
        }
    }

    /// 机器人开火：给一点瞄偏，别当狙击手
    private func botsFire(_ i: Int, error: Double) {
        let saved = tanks[i].angle
        tanks[i].angle += Double.random(in: -error...error)
        spawnBullet(from: tanks[i], owner: i)
        tanks[i].angle = saved
    }

    private func updateBullets(_ dt: Double) {
        var dead = Set<Int>()
        for bi in bullets.indices {
            bullets[bi].age += dt
            // 分小步走，避免穿墙
            var remain = bulletSpeed * CGFloat(dt)
            while remain > 0 && !dead.contains(bi) {
                let step = min(4, remain)
                remain -= step
                let dx = bullets[bi].vx / bulletSpeed * step
                let dy = bullets[bi].vy / bulletSpeed * step

                let nx = bullets[bi].x + dx
                if circleHitsWall(nx, bullets[bi].y, 2.6) {
                    bullets[bi].vx = -bullets[bi].vx
                    bullets[bi].bounces -= 1
                    burst(nx, bullets[bi].y, .cream, 2)
                } else {
                    bullets[bi].x = nx
                }

                let ny = bullets[bi].y + dy
                if circleHitsWall(bullets[bi].x, ny, 2.6) {
                    bullets[bi].vy = -bullets[bi].vy
                    bullets[bi].bounces -= 1
                    burst(bullets[bi].x, ny, .cream, 2)
                } else {
                    bullets[bi].y = ny
                }

                if bullets[bi].bounces < 0 {
                    dead.insert(bi)
                    break
                }

                // 打到坦克（含自己打出去的弹，弹回来就自杀）
                let owner = bullets[bi].owner
                for ti in tanks.indices where tanks[ti].alive {
                    if ti == 0 && invuln > 0 { continue }
                    if ti == owner && bullets[bi].age < 0.12 { continue }
                    let bx = bullets[bi].x - tanks[ti].x
                    let by = bullets[bi].y - tanks[ti].y
                    if bx * bx + by * by < (radius + 2) * (radius + 2) {
                        dead.insert(bi)
                        kill(ti, by: owner)
                        break
                    }
                }
            }
        }
        if !dead.isEmpty {
            bullets = bullets.enumerated().filter { !dead.contains($0.offset) }.map(\.element)
        }

        // 判定过关
        let alive = tanks.filter { $0.alive }
        if alive.count <= 1 && !over {
            if alive.first?.isBot == false {
                wins += 1
                showBanner("过关！")
                newRound()
            }
        }
    }

    private func kill(_ index: Int, by owner: Int) {
        guard tanks[index].alive else { return }
        if index == 0 && invuln > 0 { return }
        tanks[index].alive = false
        burst(tanks[index].x, tanks[index].y, tanks[index].color, 22)
        if index == 0 {
            lives -= 1
            respawn = -1
            selfKilled = owner == 0
            if lives <= 0 {
                over = true
                showBanner(selfKilled ? "打到自己了" : "被轰穿了")
            } else {
                showBanner(selfKilled ? "打到自己了 · 还有 \(lives) 条命" : "被轰了 · 还有 \(lives) 条命")
            }
        }
    }

    /// 复活在离敌人最远的那个角，并给两秒护盾
    private func revivePlayer() {
        let corners: [(CGFloat, CGFloat, Double)] = [
            (52, height - 52, -Double.pi / 4),
            (width - 52, 52, Double.pi * 3 / 4),
            (width - 52, height - 52, Double.pi * 5 / 4),
            (52, 52, Double.pi / 4)
        ]
        var best = corners[0]
        var bestDist = -CGFloat.greatestFiniteMagnitude
        for c in corners {
            var nearest = CGFloat.greatestFiniteMagnitude
            for t in tanks.dropFirst() where t.alive {
                let d = (t.x - c.0) * (t.x - c.0) + (t.y - c.1) * (t.y - c.1)
                nearest = min(nearest, d)
            }
            if nearest > bestDist { bestDist = nearest; best = c }
        }
        tanks[0].x = best.0
        tanks[0].y = best.1
        tanks[0].angle = best.2
        tanks[0].alive = true
        tanks[0].cooldown = 0.3
        invuln = 2.0
        burst(tanks[0].x, tanks[0].y, .gold, 10)
        respawn = -1
    }

    private func showBanner(_ text: String) {
        roundBanner = text
        bannerTime = 1.6
    }

    private func burst(_ x: CGFloat, _ y: CGFloat, _ tint: Color, _ n: Int) {
        for _ in 0..<n {
            sparks.append(TSpark(x: x, y: y,
                                 vx: CGFloat.random(in: -120...120),
                                 vy: CGFloat.random(in: -120...120),
                                 life: 1,
                                 tint: tint))
        }
    }
}

// MARK: - 界面

struct TankView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore
    @StateObject private var engine = TankEngine()

    private let ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GameShell(game: .tank,
                  hint: "← → 转向 · ↑ 前进 · ↓ 倒车 · 空格开炮 · R 重开",
                  onBack: onBack,
                  onRestart: { engine.reset() }) {
            ZStack {
                TankStage(engine: engine)
                    .frame(width: engine.width, height: engine.height + 38)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

                if engine.over { overCard }
                if engine.paused && !engine.over { pauseCard }
            }
        }
        .onReceive(ticker) { _ in
            let held = KeyRouter.shared
            let dt = 1.0 / 60.0
            var turnDir: Double = 0
            if held.isHeld(123, 0) { turnDir -= 1 }
            if held.isHeld(124, 2) { turnDir += 1 }
            if turnDir != 0 { engine.turn(turnDir, dt: dt) }

            if held.isHeld(126, 13) { engine.drive(1, dt: dt) }
            if held.isHeld(125, 1) { engine.drive(-1, dt: dt) }

            engine.tick(dt)
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isSpace { engine.fire() }
            if event.isR { engine.reset() }
            if event.chars.lowercased() == "p" { engine.paused.toggle() }
        }
        .onDisappear { store.submit(.tank, value: engine.wins) }
    }

    private var overCard: some View {
        VStack(spacing: 8) {
            Text(engine.selfKilled ? "被自己的弹片打死" : "坦克被轰穿了")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("过了 \(engine.wins) 关 · 第 \(engine.round) 关倒下")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color.gold)
            SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) { engine.reset() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .glassCard(radius: 16, tint: .gold, strength: 0.5)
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

struct TankStage: View {
    @ObservedObject var engine: TankEngine

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                CountBadge(icon: "trophy.fill", value: "过 \(engine.wins) 关", tint: .gold)
                CountBadge(icon: "flag.checkered", value: "第 \(engine.round) 关", tint: .mint)
                Spacer()
                HStack(spacing: 3) {
                    ForEach(0..<max(0, engine.lives), id: \.self) { _ in
                        Image(systemName: "heart.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.rose)
                    }
                }
            }
            .padding(.horizontal, 12)

            ZStack {
                Canvas { ctx, size in
                    draw(ctx, size)
                }
                .drawingGroup()

                if engine.bannerTime > 0 && !engine.over {
                    Text(engine.roundBanner)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color(hex: 0x1A1206))
                        .padding(.horizontal, 16)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.gold.opacity(0.94)))
                        .shadow(color: .gold.opacity(0.5), radius: 12)
                        .offset(y: -engine.height / 2 + 46)
                }
            }
            .frame(width: engine.width, height: engine.height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        // 台面：绿灰格，弹道看得清
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Color(hex: 0x243328), Color(hex: 0x16211B)]),
                                       startPoint: .zero,
                                       endPoint: CGPoint(x: size.width, y: size.height)))
        var grid = Path()
        var gx: CGFloat = 0
        while gx < size.width {
            grid.move(to: CGPoint(x: gx, y: 0))
            grid.addLine(to: CGPoint(x: gx, y: size.height))
            gx += 42
        }
        var gy: CGFloat = 0
        while gy < size.height {
            grid.move(to: CGPoint(x: 0, y: gy))
            grid.addLine(to: CGPoint(x: size.width, y: gy))
            gy += 42
        }
        ctx.stroke(grid, with: .color(.white.opacity(0.035)), lineWidth: 1)

        // 墙块：木纹质感，子弹弹上去肉眼可辨
        for w in engine.walls {
            let r = w.insetBy(dx: 0.5, dy: 0.5)
            ctx.fill(Path(roundedRect: r, cornerRadius: 2),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x6C7078), Color(hex: 0x3E424B)]),
                                           startPoint: CGPoint(x: r.minX, y: r.minY),
                                           endPoint: CGPoint(x: r.maxX, y: r.maxY)))
            // 顶面亮边 + 底部暗边，看着有厚度
            ctx.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: 2.5)),
                     with: .color(.white.opacity(0.22)))
            ctx.fill(Path(CGRect(x: r.minX, y: r.maxY - 3, width: r.width, height: 3)),
                     with: .color(.black.opacity(0.30)))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 2),
                       with: .color(.black.opacity(0.35)), lineWidth: 1)
        }

        // 火花
        for s in engine.sparks {
            let rr = max(0.7, 2.6 * s.life)
            ctx.fill(Path(ellipseIn: CGRect(x: s.x - rr, y: s.y - rr, width: rr * 2, height: rr * 2)),
                     with: .color(s.tint.opacity(Double(min(1, s.life)))))
        }

        // 子弹：带一小段拖尾
        for b in engine.bullets {
            let len = sqrt(b.vx * b.vx + b.vy * b.vy)
            var tail = Path()
            tail.move(to: CGPoint(x: b.x, y: b.y))
            tail.addLine(to: CGPoint(x: b.x - b.vx / len * 10, y: b.y - b.vy / len * 10))
            ctx.stroke(tail, with: .color(.gold.opacity(0.35)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: b.x - 3, y: b.y - 3, width: 6, height: 6)),
                     with: .color(.gold))
            ctx.fill(Path(ellipseIn: CGRect(x: b.x - 6, y: b.y - 6, width: 12, height: 12)),
                     with: .color(.gold.opacity(0.18)))
        }

        // 坦克
        for t in engine.tanks where t.alive {
            drawTank(ctx, t)
        }
    }

    private func drawTank(_ ctx: GraphicsContext, _ t: TTank) {
        let body = CGRect(x: t.x - 13, y: t.y - 13, width: 26, height: 26)
        // 履带
        for side in [-1.0, 1.0] {
            let cx = t.x + cos(t.angle + .pi / 2) * CGFloat(side) * 11
            let cy = t.y + sin(t.angle + .pi / 2) * CGFloat(side) * 11
            let track = CGRect(x: cx - 4.5, y: cy - 4.5, width: 9, height: 9)
            ctx.fill(Path(track), with: .color(.black.opacity(0.55)))
        }
        // 车身
        ctx.fill(Path(roundedRect: body, cornerRadius: 7),
                 with: .linearGradient(Gradient(colors: [t.color, t.color.opacity(0.68)]),
                                       startPoint: CGPoint(x: body.minX, y: body.minY),
                                       endPoint: CGPoint(x: body.maxX, y: body.maxY)))
        ctx.stroke(Path(roundedRect: body, cornerRadius: 7),
                   with: .color(.white.opacity(t.isBot ? 0.28 : 0.7)),
                   lineWidth: t.isBot ? 1 : 1.6)
        // 炮管
        var barrel = Path()
        barrel.move(to: CGPoint(x: t.x, y: t.y))
        barrel.addLine(to: CGPoint(x: t.x + cos(t.angle) * 21, y: t.y + sin(t.angle) * 21))
        ctx.stroke(barrel, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        ctx.stroke(barrel, with: .color(t.color), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        // 炮塔
        ctx.fill(Path(ellipseIn: CGRect(x: t.x - 6, y: t.y - 6, width: 12, height: 12)),
                 with: .color(t.color.opacity(0.95)))
        ctx.stroke(Path(ellipseIn: CGRect(x: t.x - 6, y: t.y - 6, width: 12, height: 12)),
                   with: .color(.white.opacity(0.5)), lineWidth: 1)
        // 你：一圈金环
        if !t.isBot {
            ctx.stroke(Path(ellipseIn: CGRect(x: t.x - 17, y: t.y - 17, width: 34, height: 34)),
                       with: .color(.gold.opacity(0.45)), lineWidth: 1.2)
        }
    }
}
