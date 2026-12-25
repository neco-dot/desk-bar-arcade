import SwiftUI
import Combine

struct Brick {
    var frame: CGRect
    var row: Int
    var alive = true
}

enum BallPhase { case ready, playing, over }

final class BreakoutEngine: ObservableObject {
    let width: CGFloat = 420
    let height: CGFloat = 462

    var paddleX: CGFloat = 210
    let paddleW: CGFloat = 78
    let paddleH: CGFloat = 11
    var paddleY: CGFloat { height - 26 }

    var ball = CGPoint(x: 210, y: 400)
    var velocity = CGVector(dx: 0, dy: 0)
    var radius: CGFloat = 5.2

    var bricks: [Brick] = []
    var score = 0
    var lives = 3
    var level = 1
    var phase: BallPhase = .ready
    var speed: CGFloat = 300
    var renderStamp = 0

    private func refresh() {
        renderStamp += 1
        objectWillChange.send()
    }

    var trail: [CGPoint] = []

    init() {
        buildBricks()
        resetBall()
    }

    func buildBricks() {
        let cols = 8
        let rows = min(7, 4 + level)
        let sidePad: CGFloat = 14
        let gap: CGFloat = 5
        let brickH: CGFloat = 16
        let brickW = (width - sidePad * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols)
        var result: [Brick] = []
        for r in 0..<rows {
            for c in 0..<cols {
                let x = sidePad + CGFloat(c) * (brickW + gap)
                let y = 44 + CGFloat(r) * (brickH + gap)
                result.append(Brick(frame: CGRect(x: x, y: y, width: brickW, height: brickH), row: r))
            }
        }
        bricks = result
    }

    func resetBall() {
        ball = CGPoint(x: paddleX, y: paddleY - 14)
        velocity = .zero
        phase = .ready
        trail = []
    }

    func newGame() {
        score = 0
        lives = 3
        level = 1
        speed = 300
        paddleX = width / 2
        buildBricks()
        resetBall()
        refresh()
    }

    func nextLevel() {
        level += 1
        speed += 24
        buildBricks()
        resetBall()
        refresh()
    }

    func launch() {
        guard phase == .ready else { return }
        let angle = CGFloat.random(in: -0.38...0.38)
        velocity = CGVector(dx: sin(angle) * speed, dy: -cos(angle) * speed)
        phase = .playing
        refresh()
    }

    func movePaddle(to x: CGFloat) {
        paddleX = min(max(x, paddleW / 2 + 6), width - paddleW / 2 - 6)
        if phase == .ready { ball.x = paddleX }
        refresh()
    }

    func nudgePaddle(_ dx: CGFloat) {
        movePaddle(to: paddleX + dx)
    }

    func tick(_ dt: CGFloat) {
        guard phase == .playing else { return }
        let steps = 3
        let sub = dt / CGFloat(steps)
        for _ in 0..<steps {
            step(sub)
            if phase != .playing { break }
        }
        trail.append(ball)
        if trail.count > 8 { trail.removeFirst() }
        refresh()
    }

    private func step(_ dt: CGFloat) {
        ball.x += velocity.dx * dt
        ball.y += velocity.dy * dt

        if ball.x - radius < 0 {
            ball.x = radius
            velocity.dx = abs(velocity.dx)
        }
        if ball.x + radius > width {
            ball.x = width - radius
            velocity.dx = -abs(velocity.dx)
        }
        if ball.y - radius < 0 {
            ball.y = radius
            velocity.dy = abs(velocity.dy)
        }

        // 挡板
        let paddleRect = CGRect(x: paddleX - paddleW / 2, y: paddleY - paddleH / 2,
                                width: paddleW, height: paddleH)
        if velocity.dy > 0,
           ball.y + radius >= paddleRect.minY,
           ball.y - radius <= paddleRect.maxY,
           ball.x >= paddleRect.minX - radius,
           ball.x <= paddleRect.maxX + radius {
            let rel = (ball.x - paddleX) / (paddleW / 2)
            let clamped = max(-1, min(1, rel))
            let angle = clamped * 1.05
            let newSpeed = min(speed, 620)
            velocity = CGVector(dx: sin(angle) * newSpeed, dy: -cos(angle) * newSpeed)
            ball.y = paddleRect.minY - radius - 0.5
        }

        // 砖块
        for i in bricks.indices where bricks[i].alive {
            let rect = bricks[i].frame
            let closestX = max(rect.minX, min(ball.x, rect.maxX))
            let closestY = max(rect.minY, min(ball.y, rect.maxY))
            let dx = ball.x - closestX
            let dy = ball.y - closestY
            if dx * dx + dy * dy <= radius * radius {
                bricks[i].alive = false
                score += 10 + bricks[i].row * 2
                speed = min(speed + 3, 620)

                if ball.x > rect.minX && ball.x < rect.maxX {
                    velocity.dy = -velocity.dy
                    ball.y += velocity.dy > 0 ? 1.5 : -1.5
                } else {
                    velocity.dx = -velocity.dx
                    ball.x += velocity.dx > 0 ? 1.5 : -1.5
                }
                break
            }
        }

        // 掉出底部
        if ball.y - radius > height {
            lives -= 1
            if lives <= 0 {
                phase = .over
            } else {
                resetBall()
            }
            return
        }

        if bricks.allSatisfy({ !$0.alive }) {
            nextLevel()
        }
    }

    var brickColors: [Color] {
        [.rose, .gold, .mint, .violet, .cream, .rose, .gold]
    }
}

struct BreakoutView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    @StateObject private var engine = BreakoutEngine()
    @State private var recorded = false

    private let ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GameShell(game: .breakout,
                  hint: "按住 ← → 移动挡板 · 空格 发球 · R 重开",
                  onBack: onBack,
                  onRestart: { engine.newGame() }) {
            ZStack {
                VStack(spacing: 10) {
                    statusBar
                    Spacer(minLength: 0)
                    boardView
                    Spacer(minLength: 0)
                }
                .padding(.top, 10)

                if engine.phase == .over { overOverlay }
            }
        }
        .onReceive(ticker) { _ in
            // 按住方向键（或 A / D）连续移动挡板
            let speed: CGFloat = 480
            if KeyRouter.shared.isHeld(123, 0) { engine.nudgePaddle(-speed / 60) }
            if KeyRouter.shared.isHeld(124, 2) { engine.nudgePaddle(speed / 60) }
            engine.tick(1.0 / 60.0)
            if engine.phase == .over && !recorded {
                recorded = true
                store.submit(.breakout, value: engine.score)
                store.addCoins(engine.score / 4)
            } else if engine.phase != .over {
                recorded = false
            }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { engine.newGame() }
            else if event.isSpace || event.isUp || event.isReturn {
                if engine.phase == .over { engine.newGame() } else { engine.launch() }
            }
            else if event.isLeft { engine.nudgePaddle(-18) }
            else if event.isRight { engine.nudgePaddle(18) }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "star.fill", value: "\(engine.score)", tint: .gold)
            CountBadge(icon: "heart.fill", value: "\(max(engine.lives, 0))", tint: .rose)
            Spacer()
            Text("第 \(engine.level) 关")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.muted)
        }
        .padding(.horizontal, 20)
    }

    private var boardView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x181318), Color(hex: 0x0C090C)],
                                     startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.violet.opacity(0.14), lineWidth: 1)

            Canvas { context, size in
                let scaleX = size.width / engine.width
                let scaleY = size.height / engine.height

                // 砖块
                for brick in engine.bricks where brick.alive {
                    let rect = CGRect(x: brick.frame.minX * scaleX,
                                      y: brick.frame.minY * scaleY,
                                      width: brick.frame.width * scaleX,
                                      height: brick.frame.height * scaleY)
                    let colors = engine.brickColors
                    let color = colors[brick.row % colors.count]
                    context.fill(Path(roundedRect: rect, cornerRadius: 4),
                                 with: .linearGradient(
                                    Gradient(colors: [color.opacity(0.95), color.opacity(0.62)]),
                                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
                }

                // 拖尾
                for (i, p) in engine.trail.enumerated() {
                    let alpha = Double(i) / Double(max(engine.trail.count, 1)) * 0.28
                    let r = engine.radius * (0.4 + 0.6 * CGFloat(i) / CGFloat(max(engine.trail.count, 1)))
                    let rect = CGRect(x: p.x * scaleX - r, y: p.y * scaleY - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(.gold.opacity(alpha)))
                }

                // 球
                let bx = engine.ball.x * scaleX
                let by = engine.ball.y * scaleY
                let r = engine.radius * scaleX
                context.fill(Path(ellipseIn: CGRect(x: bx - r * 2.1, y: by - r * 2.1, width: r * 4.2, height: r * 4.2)),
                             with: .radialGradient(Gradient(colors: [Color.gold.opacity(0.28), .clear]),
                                                   center: CGPoint(x: bx, y: by),
                                                   startRadius: 0, endRadius: r * 2.1))
                context.fill(Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)),
                             with: .color(Color(hex: 0xFFF3D0)))

                // 挡板
                let pw = engine.paddleW * scaleX
                let ph = engine.paddleH * scaleY
                let pr = CGRect(x: engine.paddleX * scaleX - pw / 2,
                                y: engine.paddleY * scaleY - ph / 2,
                                width: pw, height: ph)
                context.fill(Path(roundedRect: pr, cornerRadius: ph / 2),
                             with: .linearGradient(Gradient(colors: [Color(hex: 0xFFD98A), Color(hex: 0xE0912F)]),
                                                   startPoint: CGPoint(x: pr.minX, y: pr.minY),
                                                   endPoint: CGPoint(x: pr.maxX, y: pr.maxY)))
                context.fill(Path(roundedRect: CGRect(x: pr.minX, y: pr.minY - 3, width: pr.width, height: 4),
                                  cornerRadius: 2),
                             with: .color(Color.gold.opacity(0.22)))
            }
            .id(engine.renderStamp)
            .padding(1)

            if engine.phase == .ready {
                VStack(spacing: 5) {
                    Text("点击或按空格发球")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.cream.opacity(0.9))
                    Text("用挡板接住小球，打光所有砖块")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.muted)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.55)))
                .allowsHitTesting(false)
            }
        }
        .frame(width: engine.width, height: engine.height)
        .contentShape(Rectangle())
        .onTapGesture { engine.launch() }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    engine.movePaddle(to: value.location.x)
                }
                .onEnded { value in
                    if engine.phase == .ready && abs(value.translation.width) < 6 {
                        engine.launch()
                    }
                }
        )
        .onContinuousHover { phase in
            if case .active(let point) = phase {
                engine.movePaddle(to: point.x)
            }
        }
    }

    private var overOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 9) {
                Text("球都掉光了")
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.rose)
                Text("得分 \(engine.score) · 打到第 \(engine.level) 关")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.cream.opacity(0.85))
                SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) {
                    engine.newGame()
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(hex: 0x1C1712))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )
            )
        }
        .transition(.opacity)
    }
}
