import SwiftUI
import Combine

struct GridPoint: Equatable {
    var x: Int
    var y: Int
}

struct SnakeView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    private let grid = 20
    private let boardSide: CGFloat = 420

    @State private var snake: [GridPoint] = [GridPoint(x: 6, y: 10),
                                             GridPoint(x: 5, y: 10),
                                             GridPoint(x: 4, y: 10)]
    @State private var direction = GridPoint(x: 1, y: 0)
    @State private var pending: [GridPoint] = []
    @State private var food = GridPoint(x: 13, y: 10)
    @State private var score = 0
    @State private var best = 0
    @State private var running = false
    @State private var dead = false
    @State private var clock: Double = 0
    @State private var stamp = 0

    private let ticker = Timer.publish(every: 0.03, on: .main, in: .common).autoconnect()

    private var interval: Double {
        max(0.072, 0.145 - Double(score) * 0.004)
    }

    var body: some View {
        GameShell(game: .snake,
                  hint: "方向键 / WASD 控制 · 空格 开始或重来",
                  onBack: onBack,
                  onRestart: { reset() }) {
            ZStack {
                VStack(spacing: 12) {
                    statusBar
                    Spacer(minLength: 0)
                    SnakeBoard(snake: snake,
                               food: food,
                               head: direction,
                               grid: grid,
                               side: boardSide)
                        .id(stamp)
                    Spacer(minLength: 0)
                    legend
                }
                .padding(.top, 12)

                if !running && !dead { readyOverlay }
                if dead { deadOverlay }
            }
        }
        .onAppear {
            best = store.best(.snake) ?? 0
        }
        .onReceive(ticker) { _ in
            guard running, !dead else { return }
            clock += 0.03
            if clock >= interval {
                clock = 0
                step()
            }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isSpace {
                if dead || !running { reset() }
                running = true
                return
            }

            var newDir: GridPoint? = nil
            if event.isUp { newDir = GridPoint(x: 0, y: -1) }
            else if event.isDown { newDir = GridPoint(x: 0, y: 1) }
            else if event.isLeft { newDir = GridPoint(x: -1, y: 0) }
            else if event.isRight { newDir = GridPoint(x: 1, y: 0) }
            guard let newDir else { return }

            if !running && !dead { running = true }

            let latest = pending.last ?? direction
            if newDir.x == -latest.x && newDir.y == -latest.y { return }
            if newDir == latest { return }
            if pending.count < 3 { pending.append(newDir) }
        }
    }

    // MARK: 视图

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "leaf.fill", value: "\(score)", tint: .mint)
            CountBadge(icon: "crown.fill", value: "\(max(best, score))", tint: .gold)
            Spacer()
            Text(running ? "速度 \(String(format: "%.2f", interval))s" : (dead ? "本局结束" : "等待开始"))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.muted)
        }
        .padding(.horizontal, 20)
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 9))
                .foregroundStyle(Color.gold.opacity(0.8))
            Text("撞墙或咬到自己就结束，吃到樱桃会加速")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(height: 34)
        .padding(.bottom, 6)
    }

    private var readyOverlay: some View {
        VStack(spacing: 8) {
            Text("按方向键开始")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("← ↑ ↓ → 或 W A S D")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.55))
        )
    }

    private var deadOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 9) {
                Text("游戏结束")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.rose)
                Text("吃了 \(score) 颗樱桃")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.cream.opacity(0.85))
                SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .mint) {
                    reset()
                    running = true
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 32)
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

    // MARK: 逻辑

    private func reset() {
        snake = [GridPoint(x: 6, y: 10), GridPoint(x: 5, y: 10), GridPoint(x: 4, y: 10)]
        direction = GridPoint(x: 1, y: 0)
        pending = []
        score = 0
        dead = false
        running = false
        clock = 0
        placeFood()
    }

    private func placeFood() {
        var free: [GridPoint] = []
        for y in 0..<grid {
            for x in 0..<grid {
                let p = GridPoint(x: x, y: y)
                if !snake.contains(p) { free.append(p) }
            }
        }
        if let pick = free.randomElement() { food = pick }
    }

    private func step() {
        if let next = pending.first {
            direction = next
            pending.removeFirst()
        }

        guard let head = snake.first else { return }
        let newHead = GridPoint(x: head.x + direction.x, y: head.y + direction.y)

        if newHead.x < 0 || newHead.x >= grid || newHead.y < 0 || newHead.y >= grid {
            die()
            return
        }

        let willGrow = newHead == food
        let body = willGrow ? snake : Array(snake.dropLast())
        if body.contains(newHead) {
            die()
            return
        }

        var updated = snake
        updated.insert(newHead, at: 0)
        if !willGrow { updated.removeLast() }
        snake = updated
        stamp += 1

        if willGrow {
            score += 1
            best = max(best, score)
            store.submit(.snake, value: score)
            store.addCoins(3)
            placeFood()
        }
    }

    private func die() {
        running = false
        dead = true
        store.submit(.snake, value: score)
    }
}

// MARK: - 棋盘绘制

struct SnakeBoard: View {
    let snake: [GridPoint]
    let food: GridPoint
    let head: GridPoint
    let grid: Int
    let side: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x17251F), Color(hex: 0x0D1714)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.mint.opacity(0.16), lineWidth: 1)

            Canvas { context, size in
                let cw = size.width / CGFloat(grid)

                for i in 1..<grid {
                    var path = Path()
                    let p = CGFloat(i) * cw
                    path.move(to: CGPoint(x: p, y: 0))
                    path.addLine(to: CGPoint(x: p, y: size.height))
                    path.move(to: CGPoint(x: 0, y: p))
                    path.addLine(to: CGPoint(x: size.width, y: p))
                    context.stroke(path, with: .color(.white.opacity(0.028)), lineWidth: 0.6)
                }

                // 樱桃
                let fx = CGFloat(food.x) * cw
                let fy = CGFloat(food.y) * cw
                context.fill(Path(ellipseIn: CGRect(x: fx + cw * 0.36, y: fy - 4, width: 6, height: 9)),
                             with: .color(.mint.opacity(0.85)))
                let berry = CGRect(x: fx + 3.5, y: fy + 4, width: cw - 7, height: cw - 7)
                context.fill(Path(ellipseIn: berry), with: .color(.rose))
                context.fill(Path(ellipseIn: berry.insetBy(dx: 4, dy: 4).offsetBy(dx: -1, dy: -1.5)),
                             with: .color(.white.opacity(0.28)))

                // 蛇身
                for (i, p) in snake.enumerated() {
                    let t = Double(i) / Double(max(snake.count - 1, 1))
                    let rect = CGRect(x: CGFloat(p.x) * cw + 1.4,
                                      y: CGFloat(p.y) * cw + 1.4,
                                      width: cw - 2.8, height: cw - 2.8)
                    let isHead = i == 0
                    let color = isHead
                        ? Color(hex: 0x8DF0C4)
                        : Color(hex: 0x45D6A5).opacity(0.92 - t * 0.45)
                    context.fill(Path(roundedRect: rect, cornerRadius: isHead ? 6.5 : 5),
                                 with: .color(color))
                }

                // 眼睛
                if let first = snake.first {
                    let hx = CGFloat(first.x) * cw
                    let hy = CGFloat(first.y) * cw
                    let eyeR: CGFloat = 2.1
                    var e1 = CGPoint(x: hx + cw * 0.34, y: hy + cw * 0.34)
                    var e2 = CGPoint(x: hx + cw * 0.34, y: hy + cw * 0.66)
                    if head.x != 0 {
                        e1 = CGPoint(x: hx + cw * 0.66, y: hy + cw * 0.32)
                        e2 = CGPoint(x: hx + cw * 0.66, y: hy + cw * 0.68)
                    }
                    for e in [e1, e2] {
                        let r = CGRect(x: e.x - eyeR, y: e.y - eyeR, width: eyeR * 2, height: eyeR * 2)
                        context.fill(Path(ellipseIn: r), with: .color(Color(hex: 0x0B1A15)))
                    }
                }
            }
            .padding(2)
        }
        .frame(width: side, height: side)
    }
}
