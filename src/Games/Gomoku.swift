import SwiftUI
import Combine

// MARK: - 五子棋

struct GomokuView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    private let side = 11
    private let cell: CGFloat = 37

    @State private var stones: [[Int]] = []
    @State private var curRow = 5
    @State private var curCol = 5
    @State private var over = false
    @State private var winLine: [CGPoint] = []
    @State private var streak = 0
    @State private var message = "你先手，方向键选点，空格落子"
    @State private var thinking = false

    private let gold = Color(hex: 0xD8B98A)

    var body: some View {
        GameShell(game: .gomoku,
                  hint: "方向键移动 · 空格落子 · R 重开 · Esc 返回",
                  onBack: onBack,
                  onRestart: { newGame() }) {
            ZStack {
                VStack(spacing: 8) {
                    statusBar
                    Spacer(minLength: 0)
                    ZStack {
                        GomokuBoard(stones: stones,
                                    side: side,
                                    cell: cell,
                                    cursor: over ? nil : CGPoint(x: curCol, y: curRow),
                                    winLine: winLine)
                        .frame(width: CGFloat(side) * cell, height: CGFloat(side) * cell)

                        if over { resultOverlay }
                    }
                    Spacer(minLength: 0)
                    Text(message)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.muted)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 6)
            }
        }
        .onAppear {
            if stones.isEmpty { newGame() }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { newGame(); return }
            guard !over, !thinking else { return }
            // 方向键一格一格走，到边就停住（不绕圈，免得按一下跳到对面）
            if event.isUp { curRow = max(0, curRow - 1) }
            else if event.isDown { curRow = min(side - 1, curRow + 1) }
            else if event.isLeft { curCol = max(0, curCol - 1) }
            else if event.isRight { curCol = min(side - 1, curCol + 1) }
            else if event.isSpace || event.isReturn { place(curRow, curCol) }
        }
    }

    // MARK: 视图

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "flame.fill", value: "\(streak) 连胜", tint: .gold)
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(Color(hex: 0x1A1512)).frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
                Text("你")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.muted)
                Circle().fill(Color(hex: 0xF3E8D4)).frame(width: 9, height: 9)
                Text("电脑")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.muted)
            }
        }
    }

    private var resultOverlay: some View {
        let won = !winLine.isEmpty && winLine.first.map { stones[Int($0.y)][Int($0.x)] == 1 } ?? false
        return VStack(spacing: 8) {
            Text(won ? "五子连珠" : "电脑赢了")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(won ? Color.gold : Color.rose)
            Text(won ? "当前 \(streak) 连胜" : "连胜中断")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
            SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) { newGame() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.ink.opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.gold.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: 规则

    private func newGame() {
        stones = [[Int]](repeating: [Int](repeating: 0, count: side), count: side)
        curRow = side / 2
        curCol = side / 2
        over = false
        winLine = []
        thinking = false
        message = "你先手，方向键选点，空格落子"
    }

    private func place(_ r: Int, _ c: Int) {
        guard stones[r][c] == 0 else { return }
        stones[r][c] = 1
        if let line = checkWin(r, c, 1) {
            finish(playerWon: true, line: line)
            return
        }
        if isFull() {
            message = "棋盘下满了，平局"
            return
        }
        thinking = true
        message = "电脑思考中 …"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            aiMove()
        }
    }

    private func aiMove() {
        guard !over else { return }
        let (r, c) = bestMove()
        if stones[r][c] == 0 { stones[r][c] = 2 }
        thinking = false
        if let line = checkWin(r, c, 2) {
            finish(playerWon: false, line: line)
        } else if isFull() {
            message = "棋盘下满了，平局"
        } else {
            message = "你的回合"
        }
    }

    private func finish(playerWon: Bool, line: [CGPoint]) {
        winLine = line
        over = true
        if playerWon {
            streak += 1
            store.submit(.gomoku, value: streak)
            store.addCoins(30 + streak * 5)
            message = "五子连珠，连胜 \(streak)"
        } else {
            streak = 0
            message = "被电脑连成五个，再来"
        }
    }

    private func isFull() -> Bool {
        !stones.contains { $0.contains(0) }
    }

    private func checkWin(_ r: Int, _ c: Int, _ color: Int) -> [CGPoint]? {
        let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
        for (dr, dc) in dirs {
            var line = [CGPoint(x: c, y: r)]
            for sign in [1, -1] {
                var rr = r + dr * sign
                var cc = c + dc * sign
                while rr >= 0, rr < side, cc >= 0, cc < side, stones[rr][cc] == color {
                    line.append(CGPoint(x: cc, y: rr))
                    rr += dr * sign
                    cc += dc * sign
                }
            }
            if line.count >= 5 { return line }
        }
        return nil
    }

    // MARK: 电脑

    private func bestMove() -> (Int, Int) {
        var bestScore = -1.0
        var candidates: [(Int, Int)] = []
        let center = Double(side - 1) / 2

        for r in 0..<side {
            for c in 0..<side where stones[r][c] == 0 {
                let attack = pointScore(r, c, 2)
                let defend = pointScore(r, c, 1)
                let distance = abs(Double(r) - center) + abs(Double(c) - center)
                let value = attack * 1.15 + defend + (20 - distance) * 0.6 + Double.random(in: 0...3)

                if value > bestScore + 0.0001 {
                    bestScore = value
                    candidates = [(r, c)]
                } else if abs(value - bestScore) <= 0.0001 {
                    candidates.append((r, c))
                }
            }
        }
        if let pick = candidates.randomElement() { return pick }
        return (side / 2, side / 2)
    }

    /// 从这个空点出发，某一颜色的连子威胁值
    private func pointScore(_ r: Int, _ c: Int, _ color: Int) -> Double {
        let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
        var total = 0.0
        for (dr, dc) in dirs {
            var count = 1
            var open = 0

            for sign in [1, -1] {
                var rr = r + dr * sign
                var cc = c + dc * sign
                var run = 0
                while rr >= 0, rr < side, cc >= 0, cc < side, stones[rr][cc] == color {
                    run += 1
                    rr += dr * sign
                    cc += dc * sign
                }
                count += run
                if rr >= 0, rr < side, cc >= 0, cc < side, stones[rr][cc] == 0 {
                    open += 1
                }
            }

            switch count {
            case 5...: total += 500_000
            case 4: total += open == 2 ? 50_000 : (open == 1 ? 8_000 : 0)
            case 3: total += open == 2 ? 6_000 : (open == 1 ? 800 : 0)
            case 2: total += open == 2 ? 400 : (open == 1 ? 60 : 0)
            default: total += open == 2 ? 20 : 5
            }
        }
        return total
    }
}

// MARK: - 棋盘绘制

struct GomokuBoard: View {
    let stones: [[Int]]
    let side: Int
    let cell: CGFloat
    var cursor: CGPoint? = nil
    var winLine: [CGPoint] = []

    var body: some View {
        Canvas { context, size in
            let board = CGRect(x: 0, y: 0, width: CGFloat(side) * cell, height: CGFloat(side) * cell)
            context.fill(Path(roundedRect: board, cornerRadius: 10),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0xE3C79B), Color(hex: 0xCDAA79)]),
                                               startPoint: CGPoint(x: 0, y: 0),
                                               endPoint: CGPoint(x: board.width, y: board.height)))

            var grid = Path()
            for i in 0..<side {
                let p = CGFloat(i) * cell + cell / 2
                grid.move(to: CGPoint(x: cell / 2, y: p))
                grid.addLine(to: CGPoint(x: CGFloat(side) * cell - cell / 2, y: p))
                grid.move(to: CGPoint(x: p, y: cell / 2))
                grid.addLine(to: CGPoint(x: p, y: CGFloat(side) * cell - cell / 2))
            }
            context.stroke(grid, with: .color(Color(hex: 0x6B4E2E).opacity(0.55)), lineWidth: 0.8)

            // 星位（天元 + 四星）
            for (sr, sc) in [(3, 3), (3, 7), (7, 3), (7, 7), (5, 5)] {
                let center = CGPoint(x: CGFloat(sc) * cell + cell / 2,
                                     y: CGFloat(sr) * cell + cell / 2)
                let dot = CGRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)
                context.fill(Path(ellipseIn: dot), with: .color(Color(hex: 0x6B4E2E).opacity(0.75)))
            }

            for r in 0..<side {
                for c in 0..<side where stones[r][c] != 0 {
                    let center = CGPoint(x: CGFloat(c) * cell + cell / 2,
                                         y: CGFloat(r) * cell + cell / 2)
                    let rect = CGRect(x: center.x - cell * 0.4, y: center.y - cell * 0.4,
                                      width: cell * 0.8, height: cell * 0.8)
                    let path = Path(ellipseIn: rect)
                    if stones[r][c] == 1 {
                        context.fill(path, with: .color(Color(hex: 0x1B1512)))
                        context.stroke(path, with: .color(Color.black.opacity(0.5)), lineWidth: 1)
                    } else {
                        context.fill(path, with: .color(Color(hex: 0xF5EBD9)))
                        context.stroke(path, with: .color(Color(hex: 0xB39B77)), lineWidth: 1)
                    }
                }
            }

            if let cursor {
                let rect = CGRect(x: cursor.x * cell + 1.5, y: cursor.y * cell + 1.5,
                                  width: cell - 3, height: cell - 3)
                let path = Path(roundedRect: rect, cornerRadius: 5)
                context.stroke(path, with: .color(Color(hex: 0xE2574C)), lineWidth: 2)
            }

            if winLine.count >= 2 {
                let sorted = winLine
                var line = Path()
                line.move(to: CGPoint(x: sorted[0].x * cell + cell / 2, y: sorted[0].y * cell + cell / 2))
                for point in sorted.dropFirst() {
                    line.addLine(to: CGPoint(x: point.x * cell + cell / 2, y: point.y * cell + cell / 2))
                }
                context.stroke(line, with: .color(Color(hex: 0xE2574C).opacity(0.85)), lineWidth: 3)
            }
        }
        .frame(width: CGFloat(side) * cell, height: CGFloat(side) * cell)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: Color.black.opacity(0.35), radius: 8, y: 4)
    }
}
