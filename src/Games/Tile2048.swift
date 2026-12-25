import SwiftUI

private enum MoveDir { case left, right, up, down }

struct Tile2048View: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    @State private var board: [[Int]] = Array(repeating: Array(repeating: 0, count: 4), count: 4)
    @State private var score = 0
    @State private var bestScore = 0
    @State private var over = false
    @State private var reached2048 = false
    @State private var spawned: Int? = nil

    private let cell: CGFloat = 92
    private let gap: CGFloat = 8

    var body: some View {
        GameShell(game: .tile2048,
                  hint: "方向键 / WASD 合并 · R 重开 · Esc 返回",
                  onBack: onBack,
                  onRestart: { newGame() }) {
            ZStack {
                VStack(spacing: 12) {
                    statusBar
                    Spacer(minLength: 0)
                    boardView
                    Spacer(minLength: 0)
                    legend
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if over { overOverlay }
            }
        }
        .onAppear {
            if board.allSatisfy({ $0.allSatisfy { $0 == 0 } }) { newGame() }
            bestScore = store.best(.tile2048) ?? 0
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isUp { move(.up) }
            else if event.isDown { move(.down) }
            else if event.isLeft { move(.left) }
            else if event.isRight { move(.right) }
            else if event.isR { newGame() }
        }
    }

    // MARK: 视图

    private var statusBar: some View {
        HStack(spacing: 8) {
            scoreBox(label: "得分", value: "\(score)", tint: .gold)
            scoreBox(label: "最高", value: "\(max(bestScore, score))", tint: .mint)
            Spacer()
            Text(reached2048 ? "已达成 2048" : "目标 2048")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(reached2048 ? Color.mint : Color.muted)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Capsule().fill(Color.white.opacity(0.05)))
        }
    }

    private func scoreBox(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: -1) {
            Text(label)
                .font(.system(size: 8, weight: .black, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.muted)
            Text(value)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .frame(minWidth: 62, alignment: .leading)
        .panel(radius: 9, fill: Color.white.opacity(0.04))
    }

    private var boardView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x241C14), Color(hex: 0x17110C)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                )

            VStack(spacing: gap) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<4, id: \.self) { col in
                            TileCell(value: board[row][col],
                                     size: cell,
                                     isNew: spawned == row * 4 + col)
                        }
                    }
                }
            }
            .padding(gap + 4)
        }
        .frame(width: cell * 4 + gap * 3 + (gap + 4) * 2,
               height: cell * 4 + gap * 3 + (gap + 4) * 2)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if abs(dx) > abs(dy) {
                        move(dx > 0 ? .right : .left)
                    } else {
                        move(dy > 0 ? .down : .up)
                    }
                }
        )
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Image(systemName: "lightbulb.fill")
                .font(.system(size: 9))
                .foregroundStyle(Color.gold.opacity(0.8))
            Text("相同数字相撞会合并，尽量把大数字留在角落")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .panel(radius: 9, fill: Color.white.opacity(0.03))
        .padding(.bottom, 6)
    }

    private var overOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 9) {
                Text("没有可走的步了")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.cream)
                Text("本局得分 \(score)")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.gold)
                SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) {
                    newGame()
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
            .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
        }
        .transition(.opacity)
    }

    // MARK: 逻辑

    private func newGame() {
        board = Array(repeating: Array(repeating: 0, count: 4), count: 4)
        score = 0
        over = false
        reached2048 = false
        spawned = nil
        spawn()
        spawn()
    }

    private func spawn() {
        var empties: [(Int, Int)] = []
        for r in 0..<4 {
            for c in 0..<4 where board[r][c] == 0 {
                empties.append((r, c))
            }
        }
        guard let pick = empties.randomElement() else { return }
        board[pick.0][pick.1] = Int.random(in: 0..<10) == 9 ? 4 : 2
        spawned = pick.0 * 4 + pick.1
    }

    private func slideLine(_ line: [Int]) -> ([Int], Int) {
        let values = line.filter { $0 != 0 }
        var result: [Int] = []
        var gained = 0
        var i = 0
        while i < values.count {
            if i + 1 < values.count && values[i] == values[i + 1] {
                let merged = values[i] * 2
                result.append(merged)
                gained += merged
                i += 2
            } else {
                result.append(values[i])
                i += 1
            }
        }
        while result.count < 4 { result.append(0) }
        return (result, gained)
    }

    private func move(_ dir: MoveDir) {
        guard !over else { return }
        var next = board
        var gained = 0
        var changed = false

        for i in 0..<4 {
            var line: [Int] = []
            switch dir {
            case .left: line = (0..<4).map { board[i][$0] }
            case .right: line = (0..<4).reversed().map { board[i][$0] }
            case .up: line = (0..<4).map { board[$0][i] }
            case .down: line = (0..<4).reversed().map { board[$0][i] }
            }

            let (slid, gain) = slideLine(line)
            gained += gain
            if slid != line { changed = true }
            let target: [Int] = (dir == .right || dir == .down) ? slid.reversed() : slid

            for (k, v) in target.enumerated() {
                switch dir {
                case .left, .right: next[i][k] = v
                case .up, .down: next[k][i] = v
                }
            }
        }

        guard changed else { return }

        withAnimation(.easeOut(duration: 0.12)) {
            board = next
            spawned = nil
        }

        score += gained
        if score > bestScore {
            bestScore = score
            store.submit(.tile2048, value: score)
        }
        if gained > 0 { store.addCoins(gained / 4) }
        if board.contains(where: { $0.contains(2048) }) && !reached2048 {
            reached2048 = true
        }
        spawn()

        if !hasMoves() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                withAnimation(.easeOut(duration: 0.2)) { over = true }
                store.submit(.tile2048, value: score)
            }
        }
    }

    private func hasMoves() -> Bool {
        for r in 0..<4 {
            for c in 0..<4 {
                if board[r][c] == 0 { return true }
                if c < 3 && board[r][c] == board[r][c + 1] { return true }
                if r < 3 && board[r][c] == board[r + 1][c] { return true }
            }
        }
        return false
    }
}

// MARK: - 数字块

struct TileCell: View {
    let value: Int
    let size: CGFloat
    var isNew: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(style.background)
            if value > 0 {
                Text("\(value)")
                    .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                    .foregroundStyle(style.foreground)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(4)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(style.border, lineWidth: 1)
        )
        .shadow(color: value >= 128 ? Color.gold.opacity(0.22) : .clear, radius: 8)
        .scaleEffect(isNew && value > 0 ? 1 : 0.98)
        .animation(.spring(response: 0.28, dampingFraction: 0.6), value: isNew)
    }

    private var fontSize: CGFloat {
        switch value {
        case 0..<100: return 30
        case 100..<1000: return 26
        case 1000..<10000: return 21
        default: return 17
        }
    }

    private var style: (background: LinearGradient, foreground: Color, border: Color) {
        switch value {
        case 0:
            return (LinearGradient(colors: [Color.white.opacity(0.045), Color.white.opacity(0.025)],
                                   startPoint: .top, endPoint: .bottom),
                    .clear, Color.white.opacity(0.04))
        case 2:
            return (LinearGradient(colors: [Color(hex: 0x322A22), Color(hex: 0x2A231C)],
                                   startPoint: .top, endPoint: .bottom),
                    .cream, Color.white.opacity(0.06))
        case 4:
            return (LinearGradient(colors: [Color(hex: 0x3E3225), Color(hex: 0x32281D)],
                                   startPoint: .top, endPoint: .bottom),
                    .cream, Color.white.opacity(0.07))
        case 8:
            return (LinearGradient(colors: [Color(hex: 0x6E4A20), Color(hex: 0x5A3A18)],
                                   startPoint: .top, endPoint: .bottom),
                    .cream, Color.gold.opacity(0.2))
        case 16:
            return (LinearGradient(colors: [Color(hex: 0x8C5A22), Color(hex: 0x74481A)],
                                   startPoint: .top, endPoint: .bottom),
                    .cream, Color.gold.opacity(0.25))
        case 32:
            return (LinearGradient(colors: [Color(hex: 0xB06B26), Color(hex: 0x91551D)],
                                   startPoint: .top, endPoint: .bottom),
                    .cream, Color.gold.opacity(0.3))
        case 64:
            return (LinearGradient(colors: [Color(hex: 0xD9862C), Color(hex: 0xB56C21)],
                                   startPoint: .top, endPoint: .bottom),
                    .cream, Color.gold.opacity(0.35))
        case 128:
            return (LinearGradient(colors: [Color(hex: 0xF0A63C), Color(hex: 0xD98A28)],
                                   startPoint: .top, endPoint: .bottom),
                    Color(hex: 0x241505), Color.gold.opacity(0.45))
        case 256:
            return (LinearGradient(colors: [Color(hex: 0xF7B94F), Color(hex: 0xE49B31)],
                                   startPoint: .top, endPoint: .bottom),
                    Color(hex: 0x241505), Color.gold.opacity(0.5))
        case 512:
            return (LinearGradient(colors: [Color(hex: 0xFFCB6E), Color(hex: 0xF2AC42)],
                                   startPoint: .top, endPoint: .bottom),
                    Color(hex: 0x241505), Color.gold.opacity(0.6))
        case 1024:
            return (LinearGradient(colors: [Color(hex: 0xFFDD92), Color(hex: 0xFFC45C)],
                                   startPoint: .top, endPoint: .bottom),
                    Color(hex: 0x241505), Color.gold.opacity(0.7))
        default:
            return (LinearGradient(colors: [Color(hex: 0xFFF0C4), Color(hex: 0xFFD97F)],
                                   startPoint: .top, endPoint: .bottom),
                    Color(hex: 0x241505), Color.white.opacity(0.8))
        }
    }
}
