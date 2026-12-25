import SwiftUI
import Combine

// MARK: - 酒窖地牢（实时肉鸽：自动锁敌 + 自动开火）

struct RFoe {
    var x: CGFloat
    var y: CGFloat
    var hp: Double
    var maxHp: Double
    var speed: CGFloat
    var radius: CGFloat
    var kind: Int          // 0 鼠 1 虫 2 鬼 3 醉汉
    var hitFlash: Double = 0
    var wobble: Double = 0
}

struct RBullet {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var life: Double = 1.6
}

struct RGem {
    var x: CGFloat
    var y: CGFloat
    var vy: CGFloat = 0
    var value: Int = 1
}

struct RSpark {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var life: CGFloat
    var tint: Color
}

struct RPillar {
    var x: CGFloat
    var y: CGFloat
    var w: CGFloat
    var h: CGFloat
}

final class RogueEngine: ObservableObject {
    let width: CGFloat = 420
    let height: CGFloat = 566

    var px: CGFloat = 210
    var py: CGFloat = 330
    var hp: Int = 5
    var maxHp: Int = 5
    var level: Int = 1
    var xp: Double = 0
    var xpNeed: Double = 4
    var kills: Int = 0
    var over = false
    var paused = false
    var time: Double = 0

    // 成长
    var damage: Double = 1
    var cooldown: Double = 0.40
    var lanes: Int = 1
    var moveSpeed: CGFloat = 134

    var aim: Double = -.pi / 2
    var targetIndex: Int? = nil
    var flash: Double = 0
    var toast: String = ""
    var toastTime: Double = 0
    var invuln: Double = 0

    private var fireTimer: Double = 0
    private var spawnTimer: Double = 1.4

    var foes: [RFoe] = []
    var bullets: [RBullet] = []
    var gems: [RGem] = []
    var sparks: [RSpark] = []

    /// 地窖里的酒桶石柱（固定布局，撞不穿）
    let pillars: [RPillar] = [
        RPillar(x: 70, y: 132, w: 58, h: 36),
        RPillar(x: 292, y: 132, w: 58, h: 36),
        RPillar(x: 182, y: 218, w: 58, h: 36),
        RPillar(x: 58, y: 330, w: 42, h: 60),
        RPillar(x: 320, y: 330, w: 42, h: 60),
        RPillar(x: 182, y: 452, w: 58, h: 36)
    ]

    private func refresh() { objectWillChange.send() }

    func reset() {
        px = 210; py = 330
        hp = 5; maxHp = 5
        level = 1; xp = 0; xpNeed = 4
        kills = 0
        over = false; paused = false
        time = 0
        damage = 1; cooldown = 0.40; lanes = 1; moveSpeed = 134
        aim = -.pi / 2
        targetIndex = nil
        flash = 0; toast = ""; toastTime = 0; invuln = 0
        fireTimer = 0; spawnTimer = 0.7
        foes = []; bullets = []; gems = []; sparks = []
        refresh()
    }

    // MARK: 移动

    func move(dx: CGFloat, dy: CGFloat, dt: Double) {
        guard !over, !paused else { return }
        var vx = dx, vy = dy
        let len = sqrt(vx * vx + vy * vy)
        guard len > 0 else { return }
        vx /= len; vy /= len
        let step = moveSpeed * CGFloat(dt)

        // 分轴各试一次：撞柱时还能贴着边滑过去
        let nx = px + vx * step
        if !blocked(nx, py, r: 11) { px = nx }
        let ny = py + vy * step
        if !blocked(px, ny, r: 11) { py = ny }
    }

    private func blocked(_ x: CGFloat, _ y: CGFloat, r: CGFloat) -> Bool {
        if x < r + 8 || x > width - r - 8 || y < r + 8 || y > height - r - 8 { return true }
        for p in pillars {
            let cx = min(max(x, p.x), p.x + p.w)
            let cy = min(max(y, p.y), p.y + p.h)
            if (x - cx) * (x - cx) + (y - cy) * (y - cy) < r * r { return true }
        }
        return false
    }

    // MARK: 主循环

    func tick(_ dt: Double) {
        guard !over, !paused else { return }
        time += dt
        if invuln > 0 { invuln -= dt }
        if flash > 0 { flash -= dt }
        if toastTime > 0 { toastTime -= dt }

        // 自动锁敌：最近的怪，锁住了就往它身上打
        var best: Int? = nil
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (i, f) in foes.enumerated() {
            let d = (f.x - px) * (f.x - px) + (f.y - py) * (f.y - py)
            if d < bestDist { bestDist = d; best = i }
        }
        targetIndex = best
        if let i = best {
            let f = foes[i]
            let wanted = atan2(Double(f.y - py), Double(f.x - px))
            // 转塔有个小延迟，锁敌才有"转过去"的手感
            var diff = wanted - aim
            while diff > .pi { diff -= 2 * .pi }
            while diff < -.pi { diff += 2 * .pi }
            aim += diff * min(1, dt * 14)
        }

        fireTimer -= dt
        if let i = best, bestDist < 300 * 300, fireTimer <= 0 {
            fireTimer = cooldown
            shoot(at: foes[i])
        }

        // 刷怪：时间越久越密
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawnTimer = max(0.22, 1.15 - time * 0.012)
            spawn()
            if time > 26 && Double.random(in: 0..<1) < 0.35 { spawn() }
        }

        // 怪物追人
        for i in foes.indices {
            foes[i].wobble += dt * 6
            if foes[i].hitFlash > 0 { foes[i].hitFlash -= dt }
            var dx = px - foes[i].x
            var dy = py - foes[i].y
            let d = max(0.001, sqrt(dx * dx + dy * dy))
            dx /= d; dy /= d
            // 稍微绕一点，别一条直线糊上来
            let sway = sin(foes[i].wobble * 0.8) * 0.28
            let mx = dx + (-dy) * CGFloat(sway)
            let my = dy + dx * CGFloat(sway)
            let step = foes[i].speed * CGFloat(dt)
            let nx = foes[i].x + mx * step
            if !blocked(nx, foes[i].y, r: foes[i].radius) { foes[i].x = nx }
            let ny = foes[i].y + my * step
            if !blocked(foes[i].x, ny, r: foes[i].radius) { foes[i].y = ny }
            _ = d
        }

        // 子弹
        for i in bullets.indices {
            bullets[i].x += bullets[i].vx * CGFloat(dt)
            bullets[i].y += bullets[i].vy * CGFloat(dt)
            bullets[i].life -= dt
        }

        // 命中的怪
        var deadFoes = Set<Int>()
        var deadBullets = Set<Int>()
        for (bi, b) in bullets.enumerated() {
            for (fi, f) in foes.enumerated() where !deadFoes.contains(fi) {
                if (b.x - f.x) * (b.x - f.x) + (b.y - f.y) * (b.y - f.y) < (f.radius + 4) * (f.radius + 4) {
                    deadBullets.insert(bi)
                    foes[fi].hp -= damage
                    foes[fi].hitFlash = 0.12
                    burst(b.x, b.y, .gold, 3)
                    if foes[fi].hp <= 0 {
                        deadFoes.insert(fi)
                        kills += 1
                        burst(f.x, f.y, f.kind == 3 ? .rose : .violet, 9)
                        let drops = f.kind == 3 ? 3 : (f.kind == 2 ? 2 : 1)
                        for _ in 0..<drops {
                            gems.append(RGem(x: f.x + CGFloat.random(in: -8...8),
                                             y: f.y + CGFloat.random(in: -8...8)))
                        }
                    }
                    break
                }
            }
        }
        bullets = bullets.enumerated()
            .filter { !deadBullets.contains($0.offset) && $0.element.life > 0 }
            .map(\.element)
            .filter { $0.x > -10 && $0.x < width + 10 && $0.y > -10 && $0.y < height + 10 }
        foes = foes.enumerated().filter { !deadFoes.contains($0.offset) }.map(\.element)

        // 经验宝石：靠近就吸过来
        var eaten = Set<Int>()
        for (i, g) in gems.enumerated() {
            let dx = px - g.x
            let dy = py - g.y
            let d = max(0.001, sqrt(dx * dx + dy * dy))
            if d < 16 {
                eaten.insert(i)
                gainXP(g.value)
            } else if d < 120 {
                let pull = 300 * CGFloat(dt)
                gems[i].x += dx / d * pull
                gems[i].y += dy / d * pull
            }
        }
        if !eaten.isEmpty {
            gems = gems.enumerated().filter { !eaten.contains($0.offset) }.map(\.element)
        }

        // 贴脸掉血
        if invuln <= 0 {
            for f in foes where sqrt((f.x - px) * (f.x - px) + (f.y - py) * (f.y - py)) < f.radius + 13 {
                hp -= 1
                invuln = 1.0
                flash = 0.3
                burst(px, py, .rose, 14)
                if hp <= 0 { hp = 0; over = true }
                break
            }
        }

        for i in sparks.indices {
            sparks[i].x += sparks[i].vx * CGFloat(dt)
            sparks[i].y += sparks[i].vy * CGFloat(dt)
            sparks[i].life -= CGFloat(dt) * 2.4
        }
        sparks.removeAll { $0.life <= 0 }

        refresh()
    }

    private func shoot(at foe: RFoe) {
        _ = foe
        let base = aim
        let spread: [Double]
        switch lanes {
        case 1: spread = [0]
        case 2: spread = [-0.06, 0.06]
        case 3: spread = [-0.16, 0, 0.16]
        case 4: spread = [-0.24, -0.08, 0.08, 0.24]
        default: spread = [-0.32, -0.16, 0, 0.16, 0.32]
        }
        for a in spread {
            let angle = base + a
            bullets.append(RBullet(x: px + cos(angle) * 14,
                                   y: py + sin(angle) * 14,
                                   vx: cos(angle) * 470,
                                   vy: sin(angle) * 470))
        }
        burst(px + cos(base) * 16, py + sin(base) * 16, .cream, 2)
    }

    private func gainXP(_ n: Int) {
        xp += Double(n)
        while xp >= xpNeed {
            xp -= xpNeed
            level += 1
            xpNeed = (xpNeed * 1.32).rounded()
            levelUp()
        }
    }

    private func levelUp() {
        burst(px, py, .mint, 16)
        switch Int.random(in: 0..<6) {
        case 0:
            damage += 1
            toast = "伤害 +1"
        case 1:
            cooldown = max(0.10, cooldown * 0.84)
            toast = "射速提升"
        case 2:
            if lanes < 5 { lanes += 1 }
            toast = "多向弹 ×\(lanes)"
        case 3:
            moveSpeed += 14
            toast = "脚步更快"
        case 4:
            maxHp += 1; hp = min(maxHp, hp + 2)
            toast = "补血 +2"
        default:
            damage += 0.6
            cooldown = max(0.10, cooldown * 0.92)
            toast = "酒劲上头"
        }
        toastTime = 1.4
    }

    private func spawn() {
        // 从四面进场
        var x: CGFloat = 0, y: CGFloat = 0
        switch Int.random(in: 0..<4) {
        case 0: x = CGFloat.random(in: 32...(width - 32)); y = 30
        case 1: x = CGFloat.random(in: 32...(width - 32)); y = height - 30
        case 2: x = 30; y = CGFloat.random(in: 32...(height - 32))
        default: x = width - 30; y = CGFloat.random(in: 32...(height - 32))
        }
        if blocked(x, y, r: 12) { return }

        let roll = Double.random(in: 0..<1)
        let kind: Int
        if time > 40 && roll < 0.22 { kind = 3 }
        else if time > 18 && roll < 0.46 { kind = 2 }
        else if roll < 0.68 { kind = 0 }
        else { kind = 1 }

        let hpv: Double = [1, 2, 4, 7][kind]
        let grow = 1 + time / 70
        let radius: CGFloat = [9, 11, 13, 15][kind]
        let speed: CGFloat = [86, 60, 48, 40][kind] * CGFloat(min(1.6, 0.92 + time / 160))
        foes.append(RFoe(x: x, y: y,
                         hp: hpv * grow, maxHp: hpv * grow,
                         speed: speed, radius: radius, kind: kind))
    }

    private func burst(_ x: CGFloat, _ y: CGFloat, _ tint: Color, _ n: Int) {
        for _ in 0..<n {
            sparks.append(RSpark(x: x, y: y,
                                vx: CGFloat.random(in: -110...110),
                                vy: CGFloat.random(in: -110...110),
                                life: 1,
                                tint: tint))
        }
    }
}

// MARK: - 界面

struct RogueView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore
    @StateObject private var engine = RogueEngine()

    private let ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GameShell(game: .rogue,
                  hint: "WASD / 方向键走位 · 自动锁敌开火 · P 暂停 · R 重开",
                  onBack: onBack,
                  onRestart: { engine.reset() }) {
            ZStack {
                RogueStage(engine: engine)
                    .frame(width: engine.width, height: engine.height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

                if engine.over { overCard }
                if engine.paused && !engine.over { pauseCard }
            }
        }
        .onReceive(ticker) { _ in
            let held = KeyRouter.shared
            var dx: CGFloat = 0, dy: CGFloat = 0
            if held.isHeld(123, 0) { dx -= 1 }
            if held.isHeld(124, 2) { dx += 1 }
            if held.isHeld(126, 13) { dy -= 1 }
            if held.isHeld(125, 1) { dy += 1 }
            let dt = 1.0 / 60.0
            engine.move(dx: dx, dy: dy, dt: dt)
            engine.tick(dt)
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { engine.reset() }
            if event.chars.lowercased() == "p" { engine.paused.toggle() }
        }
        .onDisappear { store.submit(.rogue, value: engine.kills) }
    }

    private var overCard: some View {
        VStack(spacing: 8) {
            Text("醉倒在地窖")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("击杀 \(engine.kills) · 等级 \(engine.level) · 撑了 \(Int(engine.time)) 秒")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color.gold)
            SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .violet) { engine.reset() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .glassCard(radius: 16, tint: .violet, strength: 0.5)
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
        .glassCard(radius: 14, tint: .violet, strength: 0.5)
    }
}

// MARK: - 画面

struct RogueStage: View {
    @ObservedObject var engine: RogueEngine

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                draw(ctx, size)
            }
            .drawingGroup()

            VStack(spacing: 6) {
                HStack(spacing: 7) {
                    Text("LV \(engine.level)")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(Color.mint)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.mint.opacity(0.14)))
                    Text("击杀 \(engine.kills)")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(Color.gold)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.gold.opacity(0.14)))
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(0..<engine.maxHp, id: \.self) { i in
                            Image(systemName: i < engine.hp ? "heart.fill" : "heart")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(i < engine.hp ? Color.rose : Color.white.opacity(0.22))
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)

                // 经验条
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.black.opacity(0.45))
                        Capsule()
                            .fill(LinearGradient(colors: [Color.mint.opacity(0.85), Color.gold.opacity(0.9)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(2, geo.size.width * CGFloat(min(1, engine.xp / engine.xpNeed))))
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 10)

                Spacer()

                if engine.toastTime > 0 {
                    Text("升级 · \(engine.toast)")
                        .font(.system(size: 11.5, weight: .black, design: .rounded))
                        .foregroundStyle(Color(hex: 0x1A1206))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(Capsule().fill(Color.mint.opacity(0.92)))
                        .shadow(color: .mint.opacity(0.5), radius: 10)
                        .padding(.bottom, 10)
                }
            }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        // 地窖地面：方砖 + 砖缝
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .color(Color(hex: 0x141020)))
        let tile: CGFloat = 29
        var x: CGFloat = 0
        var row = 0
        while x < size.width {
            var y: CGFloat = 0
            var col = 0
            while y < size.height {
                let rect = CGRect(x: x + 0.8, y: y + 0.8, width: tile - 1.6, height: tile - 1.6)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 2),
                         with: .color((row + col) % 2 == 0 ? Color(hex: 0x322748) : Color(hex: 0x271F37)))
                y += tile; col += 1
            }
            x += tile; row += 1
        }

        // 四周石壁，把场地框住
        var wall = Path()
        wall.addRect(CGRect(origin: .zero, size: size))
        wall.addRect(CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 16))
        ctx.fill(wall, with: .color(Color(hex: 0x0B0813)), style: FillStyle(eoFill: true))
        ctx.stroke(Path(CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 16)),
                   with: .color(.gold.opacity(0.22)), lineWidth: 1.2)

        // 酒桶石柱
        for p in engine.pillars {
            let r = CGRect(x: p.x, y: p.y, width: p.w, height: p.h)
            ctx.fill(Path(roundedRect: r, cornerRadius: 6),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x3B2B22), Color(hex: 0x241A14)]),
                                           startPoint: CGPoint(x: r.minX, y: r.minY),
                                           endPoint: CGPoint(x: r.maxX, y: r.maxY)))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 6),
                       with: .color(.white.opacity(0.10)), lineWidth: 1)
        }

        // 火花
        for s in engine.sparks {
            let rr = max(0.7, 2.2 * s.life)
            ctx.fill(Path(ellipseIn: CGRect(x: s.x - rr, y: s.y - rr, width: rr * 2, height: rr * 2)),
                     with: .color(s.tint.opacity(Double(min(1, s.life)))))
        }

        // 经验宝石
        for g in engine.gems {
            var p = Path()
            p.move(to: CGPoint(x: g.x, y: g.y - 4))
            p.addLine(to: CGPoint(x: g.x + 3.4, y: g.y))
            p.addLine(to: CGPoint(x: g.x, y: g.y + 4))
            p.addLine(to: CGPoint(x: g.x - 3.4, y: g.y))
            p.closeSubpath()
            ctx.fill(p, with: .color(.mint))
        }

        // 锁敌标记：目标身上一个方框 + 一条极淡的瞄准线
        if let i = engine.targetIndex, i < engine.foes.count {
            let f = engine.foes[i]
            var line = Path()
            line.move(to: CGPoint(x: engine.px, y: engine.py))
            line.addLine(to: CGPoint(x: f.x, y: f.y))
            ctx.stroke(line, with: .color(.gold.opacity(0.16)), lineWidth: 1)
            let s = f.radius + 7
            let box = CGRect(x: f.x - s, y: f.y - s, width: s * 2, height: s * 2)
            ctx.stroke(Path(roundedRect: box, cornerRadius: 4),
                       with: .color(.gold.opacity(0.75)), lineWidth: 1.2)
        }

        // 怪物
        for f in engine.foes {
            let tint: Color = [Color.mint, Color.violet, Color(hex: 0x7FB4FF), Color.rose][min(3, f.kind)]
            let body = CGRect(x: f.x - f.radius, y: f.y - f.radius,
                              width: f.radius * 2, height: f.radius * 2)
            ctx.fill(Path(ellipseIn: body),
                     with: .color(f.hitFlash > 0 ? .white : tint.opacity(0.94)))
            ctx.stroke(Path(ellipseIn: body), with: .color(.black.opacity(0.35)), lineWidth: 1)
            // 眼睛
            let eye: CGFloat = max(1.6, f.radius * 0.16)
            for sign in [-1.0, 1.0] {
                let e = CGRect(x: f.x + CGFloat(sign) * f.radius * 0.34 - eye,
                               y: f.y - f.radius * 0.18 - eye,
                               width: eye * 2, height: eye * 2)
                ctx.fill(Path(ellipseIn: e), with: .color(.black.opacity(0.72)))
            }
            if f.maxHp > 2 {
                let w = f.radius * 2
                let hpw = w * CGFloat(max(0, f.hp / f.maxHp))
                let bar = CGRect(x: f.x - w / 2, y: f.y - f.radius - 6, width: w, height: 2.4)
                ctx.fill(Path(roundedRect: bar, cornerRadius: 1.2), with: .color(.black.opacity(0.5)))
                ctx.fill(Path(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: hpw, height: 2.4),
                              cornerRadius: 1.2),
                         with: .color(tint))
            }
        }

        // 子弹
        for b in engine.bullets {
            ctx.fill(Path(ellipseIn: CGRect(x: b.x - 3, y: b.y - 3, width: 6, height: 6)),
                     with: .color(.gold))
            ctx.fill(Path(ellipseIn: CGRect(x: b.x - 5.5, y: b.y - 5.5, width: 11, height: 11)),
                     with: .color(.gold.opacity(0.18)))
        }

        // 玩家
        let blink = engine.invuln > 0 && Int(engine.time * 14) % 2 == 0
        if !blink {
            let body = CGRect(x: engine.px - 12.5, y: engine.py - 12.5, width: 25, height: 25)
            ctx.fill(Path(ellipseIn: body),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0xFFEFD2), Color(hex: 0xE0B478)]),
                                           startPoint: CGPoint(x: engine.px, y: engine.py - 12.5),
                                           endPoint: CGPoint(x: engine.px, y: engine.py + 12.5)))
            ctx.stroke(Path(ellipseIn: body), with: .color(.white.opacity(0.75)), lineWidth: 1.2)
            // 枪管
            var barrel = Path()
            barrel.move(to: CGPoint(x: engine.px, y: engine.py))
            barrel.addLine(to: CGPoint(x: engine.px + cos(engine.aim) * 24,
                                       y: engine.py + sin(engine.aim) * 24))
            ctx.stroke(barrel, with: .color(.gold), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            // 眼睛
            for sign in [-1.0, 1.0] {
                let e = CGRect(x: engine.px + CGFloat(sign) * 4 - 1.6, y: engine.py - 3, width: 3.2, height: 3.2)
                ctx.fill(Path(ellipseIn: e), with: .color(Color(hex: 0x1A1206)))
            }
        }

        // 受伤红边
        if engine.flash > 0 {
            ctx.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                       with: .color(.rose.opacity(Double(engine.flash) * 1.6)), lineWidth: 3)
        }
    }
}
