import SwiftUI
import Combine

// MARK: - 吧台乒乓（Pong）

final class PongEngine: ObservableObject {
    let width: CGFloat = 420
    let height: CGFloat = 400

    let paddleW: CGFloat = 11
    let paddleH: CGFloat = 66
    var playerY: CGFloat = 167
    var aiY: CGFloat = 167
    var ball = CGPoint(x: 210, y: 200)
    var velocity = CGVector(dx: 260, dy: 150)

    var playerScore = 0
    var aiScore = 0
    var best = 0
    var phase: Int = 0        // 0 等待发球 1 对打 2 结束
    var winTarget = 7
    private var serveDelay: Double = 0.8

    private func refresh() { objectWillChange.send() }

    func reset() {
        playerY = height / 2
        aiY = height / 2
        playerScore = 0
        aiScore = 0
        phase = 0
        serveDelay = 0.8
        ball = CGPoint(x: width / 2, y: height / 2)
        velocity = CGVector(dx: 260, dy: 150)
        refresh()
    }

    func move(_ dy: CGFloat) {
        playerY = min(max(playerY + dy, paddleH / 2 + 6), height - paddleH / 2 - 6)
        refresh()
    }

    func serve() {
        guard phase == 0 else { return }
        phase = 1
        let dir: CGFloat = Bool.random() ? 1 : -1
        velocity = CGVector(dx: 250 * dir, dy: CGFloat.random(in: -140...140))
        refresh()
    }

    func tick(_ dt: Double) {
        guard phase != 2 else { return }
        if phase == 0 {
            serveDelay -= dt
            if serveDelay <= 0 { serve() }
            return
        }

        ball.x += velocity.dx * CGFloat(dt)
        ball.y += velocity.dy * CGFloat(dt)

        // 上下墙
        if ball.y < 7 { ball.y = 7; velocity.dy = abs(velocity.dy) }
        if ball.y > height - 7 { ball.y = height - 7; velocity.dy = -abs(velocity.dy) }

        // 玩家拍
        let px = 16 + paddleW
        if velocity.dx < 0, ball.x - 6 <= px, ball.x > px - 14,
           abs(ball.y - playerY) < paddleH / 2 + 5 {
            ball.x = px + 6
            bounce(offset: (ball.y - playerY) / (paddleH / 2))
        }
        // 电脑拍
        let ax = width - 16 - paddleW
        if velocity.dx > 0, ball.x + 6 >= ax, ball.x < ax + 14,
           abs(ball.y - aiY) < paddleH / 2 + 5 {
            ball.x = ax - 6
            bounce(offset: (ball.y - aiY) / (paddleH / 2))
        }

        // 电脑跟球：比人慢一点，留出破绽
        let target = ball.y
        let speed: CGFloat = 210
        if abs(target - aiY) > 4 {
            aiY += min(speed * CGFloat(dt), abs(target - aiY)) * (target > aiY ? 1 : -1)
        }
        aiY = min(max(aiY, paddleH / 2 + 6), height - paddleH / 2 - 6)

        // 出界
        if ball.x < -10 {
            aiScore += 1
            point(aiScored: true)
        } else if ball.x > width + 10 {
            playerScore += 1
            best = max(best, playerScore)
            point(aiScored: false)
        }
        refresh()
    }

    private func bounce(offset: CGFloat) {
        let angle = offset * 0.95                       // -1...1
        let speed = min(hypot(velocity.dx, velocity.dy) * 1.045, 620)
        let dir: CGFloat = velocity.dx > 0 ? -1 : 1
        velocity = CGVector(dx: cos(angle) * speed * dir, dy: sin(angle) * speed)
    }

    private func point(aiScored: Bool) {
        if playerScore >= winTarget || aiScore >= winTarget {
            phase = 2
            return
        }
        phase = 0
        serveDelay = 0.7
        ball = CGPoint(x: width / 2, y: height / 2)
        velocity = .zero
        playerY = height / 2
        aiY = height / 2
    }
}

struct PongView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore
    @StateObject private var engine = PongEngine()

    let ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GameShell(game: .pong,
                  hint: "↑ ↓ 移动球拍 · 空格 发球 · R 重开",
                  onBack: onBack,
                  onRestart: { engine.reset() }) {
            ZStack {
                PongTable(engine: engine)
                    .frame(width: engine.width, height: engine.height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

                if engine.phase == 2 { overCard }
            }
        }
        .onReceive(ticker) { _ in
            let dt = 1.0 / 120.0
            let up = KeyRouter.shared.isHeld(126, 13)
            let down = KeyRouter.shared.isHeld(125, 1)
            if up && !down { engine.move(-240 * CGFloat(dt)) }
            if down && !up { engine.move(240 * CGFloat(dt)) }
            engine.tick(dt)
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { engine.reset() }
            if event.isSpace { engine.serve() }
        }
        .onDisappear { store.submit(.pong, value: engine.best) }
    }

    private var overCard: some View {
        let won = engine.playerScore > engine.aiScore
        return VStack(spacing: 8) {
            Text(won ? "赢下这一局" : "输给电脑")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("\(engine.playerScore) : \(engine.aiScore)")
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(Color.gold)
            SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: won ? .mint : .rose) { engine.reset() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .glassCard(radius: 16, tint: .mint, strength: 0.55)
    }
}

struct PongTable: View {
    @ObservedObject var engine: PongEngine

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x1B3A31), Color(hex: 0x0E211C)]),
                                           startPoint: .zero,
                                           endPoint: CGPoint(x: 0, y: size.height)))

            // 中线
            var mid = Path()
            var y: CGFloat = 12
            while y < size.height {
                mid.move(to: CGPoint(x: size.width / 2, y: y))
                mid.addLine(to: CGPoint(x: size.width / 2, y: y + 10))
                y += 20
            }
            ctx.stroke(mid, with: .color(.white.opacity(0.16)), lineWidth: 2)

            // 比分
            ctx.draw(Text("\(engine.playerScore)")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .foregroundColor(.white.opacity(0.14)),
                     at: CGPoint(x: size.width * 0.34, y: 54))
            ctx.draw(Text("\(engine.aiScore)")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .foregroundColor(.white.opacity(0.14)),
                     at: CGPoint(x: size.width * 0.66, y: 54))

            // 球拍
            let playerRect = CGRect(x: 16, y: engine.playerY - engine.paddleH / 2,
                                    width: engine.paddleW, height: engine.paddleH)
            ctx.fill(Path(roundedRect: playerRect, cornerRadius: 5), with: .color(.gold))
            let aiRect = CGRect(x: size.width - 16 - engine.paddleW,
                                y: engine.aiY - engine.paddleH / 2,
                                width: engine.paddleW, height: engine.paddleH)
            ctx.fill(Path(roundedRect: aiRect, cornerRadius: 5), with: .color(.cream.opacity(0.85)))

            // 球
            let ballRect = CGRect(x: engine.ball.x - 6, y: engine.ball.y - 6, width: 12, height: 12)
            ctx.fill(Path(ellipseIn: ballRect.insetBy(dx: -3, dy: -3)),
                     with: .color(.white.opacity(0.10)))
            ctx.fill(Path(ellipseIn: ballRect), with: .color(.white))

            if engine.phase == 0 {
                ctx.draw(Text("空格 发球")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(0.55)),
                         at: CGPoint(x: size.width / 2, y: size.height - 34))
            }
        }
    }
}
