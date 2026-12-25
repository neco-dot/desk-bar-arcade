import SwiftUI
import Combine

// MARK: - 方块形状

private let tetrominoes: [[[Int]]] = [
    // I
    [[0, 0, 0, 0],
     [1, 1, 1, 1],
     [0, 0, 0, 0],
     [0, 0, 0, 0]],
    // J
    [[1, 0, 0, 0],
     [1, 1, 1, 0],
     [0, 0, 0, 0],
     [0, 0, 0, 0]],
    // L
    [[0, 0, 1, 0],
     [1, 1, 1, 0],
     [0, 0, 0, 0],
     [0, 0, 0, 0]],
    // O
    [[1, 1, 0, 0],
     [1, 1, 0, 0],
     [0, 0, 0, 0],
     [0, 0, 0, 0]],
    // S
    [[0, 1, 1, 0],
     [1, 1, 0, 0],
     [0, 0, 0, 0],
     [0, 0, 0, 0]],
    // T
    [[0, 1, 0, 0],
     [1, 1, 1, 0],
     [0, 0, 0, 0],
     [0, 0, 0, 0]],
    // Z
    [[1, 1, 0, 0],
     [0, 1, 1, 0],
     [0, 0, 0, 0],
     [0, 0, 0, 0]]
]

private let tetroColors: [Color] = [
    Color(hex: 0x4FD8E8),   // I  天青
    Color(hex: 0xF7C948),   // O  明黄
    Color(hex: 0x5BE39C),   // S  青绿
    Color(hex: 0xBC8CFF),   // T  亮紫
    Color(hex: 0xFF7189),   // Z  桃红
    Color(hex: 0x74A2FF),   // J  亮蓝
    Color(hex: 0xFFA155)    // L  橘
]

private func rotate(_ matrix: [[Int]]) -> [[Int]] {
    var out = matrix
    for r in 0..<4 {
        for c in 0..<4 {
            out[r][c] = matrix[3 - c][r]
        }
    }
    return out
}

private func shapeCells(_ index: Int, _ rotation: Int) -> [(Int, Int)] {
    var matrix = tetrominoes[index]
    for _ in 0..<(rotation % 4) { matrix = rotate(matrix) }
    var cells: [(Int, Int)] = []
    for r in 0..<4 {
        for c in 0..<4 where matrix[r][c] == 1 {
            cells.append((r, c))
        }
    }
    return cells
}

// MARK: - 俄罗斯方块

struct TetrisView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    private let cols = 10
    private let rows = 20
    /// 格子大小按可用空间算：宽度给侧栏留 92+14，高度扣掉状态栏，取整后夹在 22...34
    private func cellSize(_ available: CGSize) -> CGFloat {
        let byWidth = (available.width - 32 - 92 - 14) / CGFloat(cols)
        let byHeight = (available.height - 34) / CGFloat(rows)
        return max(22, min(34, floor(min(byWidth, byHeight))))
    }

    @State private var board: [[Int]] = []
    @State private var shape = 0
    @State private var rotation = 0
    @State private var px = 3
    @State private var py = 0
    @State private var nextShape = 0
    @State private var bag: [Int] = []
    @State private var score = 0
    @State private var lines = 0
    @State private var over = false
    @State private var paused = false
    @State private var dropAccum = 0.0

    private let ticker = Timer.publish(every: 0.02, on: .main, in: .common).autoconnect()

    private var level: Int { lines / 8 + 1 }
    private var dropInterval: Double { max(0.07, 0.5 - Double(level - 1) * 0.045) }

    var body: some View {
        GameShell(game: .tetris,
                  hint: "← → 移动 · ↑ 旋转 · ↓ 加速 · 空格 落下 · P 暂停 · R 重开",
                  onBack: onBack,
                  onRestart: { newGame() }) {
            ZStack {
                VStack(spacing: 10) {
                    statusBar
                    GeometryReader { geo in
                        let cell = cellSize(geo.size)
                        HStack(alignment: .top, spacing: 14) {
                            TetrisBoard(cells: displayCells, cell: cell, cols: cols, rows: rows,
                                        activeTint: tetroColors[shape])
                                .frame(width: CGFloat(cols) * cell, height: CGFloat(rows) * cell)
                            sidePanel
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

                if over { overOverlay }
                if paused && !over { pauseOverlay }
            }
        }
        .onAppear {
            if board.isEmpty { newGame() }
        }
        .onReceive(ticker) { _ in
            guard !over, !paused else { return }
            dropAccum += 0.02
            let soft = KeyRouter.shared.isHeld(125)
            let interval = soft ? 0.04 : dropInterval
            if dropAccum >= interval {
                dropAccum = 0
                stepDown(softDrop: soft)
            }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { newGame(); return }
            if event.chars.lowercased() == "p" {
                if !over { paused.toggle() }
                return
            }
            guard !over, !paused else { return }
            if event.isLeft { move(-1) }
            else if event.isRight { move(1) }
            else if event.isUp || event.chars.lowercased() == "x" { spin(1) }
            else if event.chars.lowercased() == "z" { spin(-1) }
            else if event.isSpace { hardDrop() }
        }
    }

    // MARK: 视图

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "star.fill", value: "\(score)", tint: .gold)
            CountBadge(icon: "square.grid.3x1.below.line.grid.1x2", value: "\(lines)", tint: .mint)
            Spacer()
            Text("第 \(level) 关")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.muted)
        }
    }

    private var sidePanel: some View {
        VStack(spacing: 10) {
            VStack(spacing: 6) {
                Text("NEXT")
                    .font(.system(size: 8, weight: .black, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(Color.cream.opacity(0.62))
                TetrisBoard(cells: previewCells, cell: 16, cols: 4, rows: 4,
                            activeTint: tetroColors[nextShape], compact: true)
                    .frame(width: 64, height: 64)
            }
            .padding(.vertical, 10)
            .frame(width: 92)
            .panel(radius: 10, fill: Color.black.opacity(0.26))

            VStack(spacing: 4) {
                Text("最高")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.cream.opacity(0.62))
                Text("\(max(store.best(.tetris) ?? 0, score))")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.cream)
            }
            .frame(width: 92)
            .padding(.vertical, 8)
            .panel(radius: 10, fill: Color.black.opacity(0.26))

            Spacer(minLength: 0)
        }
    }

    private var pauseOverlay: some View {
        VStack(spacing: 8) {
            Text("暂停")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("按 P 继续")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private var overOverlay: some View {
        VStack(spacing: 10) {
            Text("堆满了")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("得分 \(score) · 消除 \(lines) 行")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.gold)
            SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) { newGame() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.gold.opacity(0.28), lineWidth: 1))
    }

    // MARK: 渲染数据

    /// 0 = 空，1...7 = 已固定的方块，8 = 当前方块，9 = 落点影子
    private var displayCells: [[Int]] {
        var grid = board.isEmpty ? emptyBoard() : board
        guard !over else { return grid }

        let landing = landingRow()
        for (r, c) in shapeCells(shape, rotation) {
            let y = landing + r
            let x = px + c
            if y >= 0, y < rows, x >= 0, x < cols, grid[y][x] == 0 {
                grid[y][x] = 9
            }
        }
        for (r, c) in shapeCells(shape, rotation) {
            let y = py + r
            let x = px + c
            if y >= 0, y < rows, x >= 0, x < cols {
                grid[y][x] = 8
            }
        }
        return grid
    }

    private var previewCells: [[Int]] {
        var grid = [[Int]](repeating: [Int](repeating: 0, count: 4), count: 4)
        for (r, c) in shapeCells(nextShape, 0) {
            grid[r][c] = 8
        }
        return grid
    }

    // MARK: 逻辑

    private func emptyBoard() -> [[Int]] {
        [[Int]](repeating: [Int](repeating: 0, count: cols), count: rows)
    }

    private func collides(_ x: Int, _ y: Int, _ shape: Int, _ rotation: Int) -> Bool {
        for (r, c) in shapeCells(shape, rotation) {
            let nx = x + c
            let ny = y + r
            if nx < 0 || nx >= cols || ny >= rows { return true }
            if ny >= 0 && !board.isEmpty && board[ny][nx] != 0 { return true }
        }
        return false
    }

    private func landingRow() -> Int {
        var y = py
        while !collides(px, y + 1, shape, rotation) { y += 1 }
        return y
    }

    private func move(_ dx: Int) {
        if !collides(px + dx, py, shape, rotation) { px += dx }
    }

    private func spin(_ dir: Int) {
        let next = (rotation + dir + 4) % 4
        for kick in [0, -1, 1, -2, 2] {
            if !collides(px + kick, py, shape, next) {
                px += kick
                rotation = next
                return
            }
        }
    }

    private func stepDown(softDrop: Bool) {
        if !collides(px, py + 1, shape, rotation) {
            py += 1
            if softDrop { score += 1 }
        } else {
            lockPiece()
        }
    }

    private func hardDrop() {
        let target = landingRow()
        score += max(0, target - py) * 2
        py = target
        lockPiece()
    }

    private func lockPiece() {
        guard !board.isEmpty else { return }
        for (r, c) in shapeCells(shape, rotation) {
            let y = py + r
            let x = px + c
            if y >= 0, y < rows, x >= 0, x < cols {
                board[y][x] = shape + 1
            }
        }
        clearLines()
        spawn()
    }

    private func clearLines() {
        var kept = board.filter { row in row.contains(0) }
        let cleared = rows - kept.count
        guard cleared > 0 else { return }
        let blank = [Int](repeating: 0, count: cols)
        kept = Array(repeating: blank, count: cleared) + kept
        board = kept
        lines += cleared
        let table = [0, 100, 300, 500, 800]
        score += table[min(cleared, 4)] * level
    }

    private func pickShape() -> Int {
        if bag.isEmpty {
            bag = Array(0..<7).shuffled()
        }
        return bag.removeLast()
    }

    private func spawn() {
        shape = nextShape
        nextShape = pickShape()
        rotation = 0
        px = 3
        py = 0
        dropAccum = 0
        if collides(px, py, shape, rotation) {
            over = true
            store.submit(.tetris, value: score)
            store.addCoins(score / 60 + lines)
        }
    }

    private func newGame() {
        board = emptyBoard()
        score = 0
        lines = 0
        over = false
        paused = false
        dropAccum = 0
        bag = Array(0..<7).shuffled()
        shape = bag.removeLast()
        nextShape = bag.removeLast()
        rotation = 0
        px = 3
        py = 0
    }
}

struct TetrisBoard: View {
    let cells: [[Int]]
    let cell: CGFloat
    let cols: Int
    let rows: Int
    var activeTint: Color = .mint
    /// NEXT 小窗：不画网格，只画块
    var compact: Bool = false

    private var corner: CGFloat { compact ? 6 : 10 }

    var body: some View {
        Canvas { context, size in
            let w = CGFloat(cols) * cell
            let h = CGFloat(rows) * cell

            // 台面底色：接近纯黑，让色块弹出来
            if !compact {
                context.fill(
                    Path(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: corner),
                    with: .linearGradient(Gradient(colors: [Color(hex: 0x12100E), Color(hex: 0x070605)]),
                                          startPoint: .zero,
                                          endPoint: CGPoint(x: 0, y: h))
                )

                var grid = Path()
                for c in 1..<cols {
                    grid.move(to: CGPoint(x: CGFloat(c) * cell, y: 0))
                    grid.addLine(to: CGPoint(x: CGFloat(c) * cell, y: h))
                }
                for r in 1..<rows {
                    grid.move(to: CGPoint(x: 0, y: CGFloat(r) * cell))
                    grid.addLine(to: CGPoint(x: w, y: CGFloat(r) * cell))
                }
                context.stroke(grid, with: .color(.white.opacity(0.055)), lineWidth: 0.5)

                // 台口描边，让棋盘边界清楚
                let rim = Path(roundedRect: CGRect(x: 0.5, y: 0.5, width: w - 1, height: h - 1),
                               cornerRadius: corner)
                context.stroke(rim, with: .color(Color(hex: 0xF6E3BE).opacity(0.22)), lineWidth: 1)
            }

            let gap: CGFloat = compact ? 0.9 : 1.1
            for r in 0..<min(rows, cells.count) {
                for c in 0..<min(cols, cells[r].count) {
                    let value = cells[r][c]
                    guard value != 0 else { continue }
                    let rect = CGRect(x: CGFloat(c) * cell + gap,
                                      y: CGFloat(r) * cell + gap,
                                      width: cell - gap * 2,
                                      height: cell - gap * 2)
                    let radius = max(2, cell * 0.17)
                    let path = Path(roundedRect: rect, cornerRadius: radius)

                    // 落点提示：虚线框
                    if value == 9 {
                        context.stroke(path,
                                       with: .color(Color(hex: 0xF6E3BE).opacity(0.38)),
                                       style: StrokeStyle(lineWidth: 1.4, dash: [3.6, 3.2]))
                        continue
                    }

                    let tint = value == 8
                        ? activeTint
                        : tetroColors[max(0, min(tetroColors.count - 1, value - 1))]

                    // 正在落的那块：亮一圈描边，和已经堆好的块分开
                    if value == 8 {
                        context.stroke(Path(roundedRect: rect.insetBy(dx: -1.1, dy: -1.1),
                                            cornerRadius: radius + 1),
                                       with: .color(Color.white.opacity(0.85)), lineWidth: 1.4)
                    }

                    // 块体：上亮下暗的渐变 + 顶面高光 + 清晰外描边
                    context.fill(path, with: .color(tint))
                    context.fill(path, with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.30), .white.opacity(0.02),
                                          .black.opacity(0.26)]),
                        startPoint: CGPoint(x: rect.midX, y: rect.minY),
                        endPoint: CGPoint(x: rect.midX, y: rect.maxY)))

                    let glossHeight = rect.height * 0.36
                    context.fill(Path(roundedRect: CGRect(x: rect.minX + 1.6,
                                                          y: rect.minY + 1.4,
                                                          width: rect.width - 3.2,
                                                          height: glossHeight),
                                     cornerRadius: max(1.4, radius * 0.7)),
                                 with: .color(.white.opacity(0.32)))

                    context.stroke(path, with: .color(.black.opacity(0.38)), lineWidth: 1)
                }
            }
        }
        .frame(width: CGFloat(cols) * cell, height: CGFloat(rows) * cell)
    }
}
