import SwiftUI
import Combine

// MARK: - 关卡

// MARK: - 随机关卡

struct SokobanMap {
    var walls: Set<Int> = []
    var targets: Set<Int> = []
    var boxes: Set<Int> = []
    var player: (row: Int, col: Int) = (0, 0)
    var rows = 0
    var cols = 0
    var par = 0
}

/// 轻量随机数（xorshift），够用且不引入依赖
private struct SokobanRNG {
    var s: UInt64
    init(seed: UInt64) { s = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        s ^= s << 13
        s ^= s >> 7
        s ^= s << 17
        return s
    }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }
}

/// 随机生成“保证有解”的推箱子关卡：随机房间 → BFS 验证 → 不够长就重掷
enum SokobanGen {
    private static let dirs = [(1, 0), (-1, 0), (0, 1), (0, -1)]

    static func make(level: Int) -> SokobanMap {
        let minPar = min(22, 6 + level)
        var fallback: SokobanMap?
        for attempt in 0..<48 {
            let seed = UInt64(Date().timeIntervalSince1970 * 10_000)
                ^ UInt64(level &* 7919)
                ^ UInt64(attempt &* 104_729)
                ^ (UInt64.random(in: 1...UInt64.max))
            guard var map = randomMap(level: level, seed: seed) else { continue }
            guard let par = shortest(map) else { continue }
            map.par = par
            if par >= minPar { return map }
            if fallback == nil { fallback = map }
        }
        if let fallback { return fallback }
        return classic()
    }

    /// 一个随机房间（不保证可解，交给 BFS 判定）
    private static func randomMap(level: Int, seed: UInt64) -> SokobanMap? {
        var rng = SokobanRNG(seed: seed)
        var map = SokobanMap()
        map.cols = 7 + min(2, level / 4)
        map.rows = 6 + min(2, level / 5)
        let rows = map.rows, cols = map.cols

        for r in 0..<rows {
            for c in 0..<cols where r == 0 || c == 0 || r == rows - 1 || c == cols - 1 {
                map.walls.insert(r * 100 + c)
            }
        }

        var free: [Int] = []
        for r in 1..<(rows - 1) {
            for c in 1..<(cols - 1) {
                // 少量立柱，别把房间切碎
                if rng.int(100) < 9 {
                    map.walls.insert(r * 100 + c)
                } else {
                    free.append(r * 100 + c)
                }
            }
        }
        guard free.count >= 12 else { return nil }

        // 洗牌
        for i in stride(from: free.count - 1, to: 0, by: -1) {
            let j = rng.int(i + 1)
            free.swapAt(i, j)
        }

        let boxCount = min(3, 1 + (level + 1) / 2)
        guard free.count > boxCount * 2 + 1 else { return nil }

        map.boxes = Set(free[0..<boxCount])
        map.targets = Set(free[boxCount..<(boxCount * 2)])
        let p = free[boxCount * 2]
        map.player = (p / 100, p % 100)

        // 提前剔掉明显死锁：箱子被夹在非目标的墙角
        for b in map.boxes where !map.targets.contains(b) {
            let r = b / 100, c = b % 100
            let up = map.walls.contains((r - 1) * 100 + c)
            let down = map.walls.contains((r + 1) * 100 + c)
            let left = map.walls.contains(r * 100 + c - 1)
            let right = map.walls.contains(r * 100 + c + 1)
            if (up || down) && (left || right) { return nil }
        }
        return map
    }

    /// BFS 求最短步数；超过搜索上限判定为“过于复杂/无解”
    static func shortest(_ map: SokobanMap, limit: Int = 90_000) -> Int? {
        let startKey = map.player.row * 100 + map.player.col
        var boxes = map.boxes.sorted()
        var visited = Set<[Int]>()
        var first = [startKey]
        first.append(contentsOf: boxes)
        visited.insert(first)

        var queueKeys: [Int] = [startKey]
        var queueBoxes: [[Int]] = [boxes]
        var queueDist: [Int] = [0]
        var head = 0
        let rows = map.rows, cols = map.cols

        while head < queueKeys.count {
            if visited.count > limit { return nil }
            let p = queueKeys[head]
            let bx = queueBoxes[head]
            let d = queueDist[head]
            head += 1
            let pr = p / 100, pc = p % 100

            for (dr, dc) in dirs {
                let nr = pr + dr, nc = pc + dc
                if nr < 0 || nc < 0 || nr >= rows || nc >= cols { continue }
                let nk = nr * 100 + nc
                if map.walls.contains(nk) { continue }
                var moved = bx
                if let idx = bx.firstIndex(of: nk) {
                    let br = nr + dr, bc = nc + dc
                    if br < 0 || bc < 0 || br >= rows || bc >= cols { continue }
                    let beyond = br * 100 + bc
                    if map.walls.contains(beyond) || bx.contains(beyond) { continue }
                    moved = bx
                    moved[idx] = beyond
                    moved.sort()
                    if Set(moved) == map.targets { return d + 1 }
                }
                var key = [nk]
                key.append(contentsOf: moved)
                if visited.insert(key).inserted {
                    queueKeys.append(nk)
                    queueBoxes.append(moved)
                    queueDist.append(d + 1)
                }
            }
        }
        return nil
    }

    /// 兜底：一张手写的小关卡
    static func classic() -> SokobanMap {
        var map = SokobanMap()
        let rows = ["#######", "#     #", "# @$. #", "#     #", "#######"]
        map.rows = rows.count
        map.cols = 7
        for (r, line) in rows.enumerated() {
            for (c, ch) in line.enumerated() {
                let key = r * 100 + c
                switch ch {
                case "#": map.walls.insert(key)
                case ".": map.targets.insert(key)
                case "$": map.boxes.insert(key)
                case "@": map.player = (r, c)
                default: break
                }
            }
        }
        map.par = 1
        return map
    }
}

// MARK: - 推箱子

struct SokobanView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    /// 按关卡尺寸自适应：小关卡放大，大关卡不越界
    private var cell: CGFloat {
        guard cols > 0, rows > 0 else { return 38 }
        return min(56, min(424 / CGFloat(cols), 470 / CGFloat(rows)))
    }

    @State private var levelIndex = 0
    @State private var walls: Set<Int> = []
    @State private var targets: Set<Int> = []
    @State private var boxes: Set<Int> = []
    @State private var player = (0, 0)
    @State private var rows = 0
    @State private var cols = 0
    @State private var moves = 0
    @State private var par = 0
    @State private var solved = false
    @State private var cleared = 0
    @State private var message = "把木箱推到酒桶位（金色圆点）上"

    var body: some View {
        GameShell(game: .sokoban,
                  hint: "方向键 走 · R 换一局 · N 下一关 · Esc 返回",
                  onBack: onBack,
                  onRestart: { load(levelIndex) }) {
            ZStack {
                VStack(spacing: 8) {
                    statusBar
                    Spacer(minLength: 0)
                    ZStack {
                        SokobanBoard(walls: walls,
                                     targets: targets,
                                     boxes: boxes,
                                     player: player,
                                     rows: rows,
                                     cols: cols,
                                     cell: cell)
                        .frame(width: CGFloat(cols) * cell, height: CGFloat(rows) * cell)

                        if solved { solvedOverlay }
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
            if walls.isEmpty { load(levelIndex) }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { load(levelIndex); return }
            if event.chars.lowercased() == "n" {
                if solved { nextLevel() }
                return
            }
            if solved {
                if event.isSpace || event.isReturn { nextLevel() }
                return
            }
            if event.isUp { step(-1, 0) }
            else if event.isDown { step(1, 0) }
            else if event.isLeft { step(0, -1) }
            else if event.isRight { step(0, 1) }
        }
    }

    // MARK: 视图

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "square.stack.3d.up.fill",
                       value: "第 \(levelIndex + 1) 关",
                       tint: .gold)
            CountBadge(icon: "figure.walk", value: "\(moves) 步", tint: .mint)
            Spacer()
            Text("已通过 \(cleared) 关")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.muted)
        }
    }

    private var solvedOverlay: some View {
        VStack(spacing: 8) {
            Text("过关")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.gold)
            Text(par > 0 ? "用了 \(moves) 步 · 理论最少 \(par) 步" : "用了 \(moves) 步")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
            SoftButton(title: "下一关",
                       icon: "arrow.right",
                       tint: .gold) { nextLevel() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.ink.opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.gold.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: 逻辑

    private func load(_ index: Int) {
        let map = SokobanGen.make(level: index)
        walls = map.walls
        targets = map.targets
        boxes = map.boxes
        player = (map.player.row, map.player.col)
        rows = map.rows
        cols = map.cols
        par = max(0, map.par)
        moves = 0
        solved = false
        levelIndex = index
        message = index == 0 ? "把木箱推上金色酒桶位 · 每次开局都是新地图"
                                : "把木箱推上金色酒桶位（第 \(index + 1) 关）"
    }

    private func nextLevel() {
        load(levelIndex + 1)
    }

    private func step(_ dr: Int, _ dc: Int) {
        let nr = player.0 + dr
        let nc = player.1 + dc
        let key = nr * 100 + nc
        if walls.contains(key) { return }

        if boxes.contains(key) {
            let br = nr + dr
            let bc = nc + dc
            let beyond = br * 100 + bc
            if walls.contains(beyond) || boxes.contains(beyond) { return }
            boxes.remove(key)
            boxes.insert(beyond)
        }

        player = (nr, nc)
        moves += 1
        checkSolved()
    }

    private func checkSolved() {
        guard boxes == targets || boxes.isSubset(of: targets) else { return }
        solved = true
        cleared += 1
        store.submit(.sokoban, value: cleared)
        store.addCoins(40)
        message = "过关，按 N 进入下一关"
    }
}

// MARK: - 棋盘绘制

struct SokobanBoard: View {
    let walls: Set<Int>
    let targets: Set<Int>
    let boxes: Set<Int>
    let player: (Int, Int)
    let rows: Int
    let cols: Int
    let cell: CGFloat

    var body: some View {
        Canvas { context, size in
            let board = CGRect(x: 0, y: 0, width: CGFloat(cols) * cell, height: CGFloat(rows) * cell)
            context.fill(Path(roundedRect: board, cornerRadius: 12),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0x1B1511), Color(hex: 0x0E0B09)]),
                                               startPoint: .zero,
                                               endPoint: CGPoint(x: 0, y: board.height)))

            for r in 0..<rows {
                for c in 0..<cols {
                    let key = r * 100 + c
                    let rect = CGRect(x: CGFloat(c) * cell + 1,
                                      y: CGFloat(r) * cell + 1,
                                      width: cell - 2,
                                      height: cell - 2)

                    // 吧台台面：每格一点点暖光，形成隐约的格子
                    if !walls.contains(key) {
                        let floor = Path(roundedRect: rect, cornerRadius: 3)
                        context.fill(floor, with: .color(Color(hex: 0x54402F).opacity(0.92)))
                        context.stroke(floor, with: .color(Color.white.opacity(0.05)), lineWidth: 0.8)
                    }

                    // 墙：木柜块
                    if walls.contains(key) {
                        let path = Path(roundedRect: rect, cornerRadius: 3.5)
                        context.fill(path, with: .linearGradient(Gradient(colors: [Color(hex: 0x231C17), Color(hex: 0x120E0B)]),
                                                                 startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                                 endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                        // 顶部高光
                        var top = Path()
                        top.move(to: CGPoint(x: rect.minX + 3, y: rect.minY + 1.5))
                        top.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.minY + 1.5))
                        context.stroke(top, with: .color(Color(hex: 0x7A6650).opacity(0.75)), lineWidth: 1.2)
                        context.stroke(path, with: .color(Color.black.opacity(0.55)), lineWidth: 1)
                        continue
                    }

                    // 酒桶位：金色圆环
                    if targets.contains(key) {
                        let ring = CGRect(x: rect.midX - cell * 0.24, y: rect.midY - cell * 0.24,
                                          width: cell * 0.48, height: cell * 0.48)
                        context.fill(Path(ellipseIn: ring.insetBy(dx: cell * 0.1, dy: cell * 0.1)),
                                     with: .color(Color.gold.opacity(0.18)))
                        context.stroke(Path(ellipseIn: ring), with: .color(Color.gold.opacity(0.85)), lineWidth: 2)
                    }

                    // 木箱
                    if boxes.contains(key) {
                        let inset = cell * 0.1
                        let boxRect = rect.insetBy(dx: inset, dy: inset)
                        let box = Path(roundedRect: boxRect, cornerRadius: 4)
                        let onTarget = targets.contains(key)
                        context.fill(box, with: .linearGradient(Gradient(colors: onTarget
                                                                          ? [Color.mint.opacity(0.95), Color.mint.opacity(0.65)]
                                                                          : [Color(hex: 0xD09A5E), Color(hex: 0xA86F38)]),
                                                                startPoint: CGPoint(x: boxRect.minX, y: boxRect.minY),
                                                                endPoint: CGPoint(x: boxRect.maxX, y: boxRect.maxY)))
                        context.stroke(box, with: .color(Color.black.opacity(0.35)), lineWidth: 1)
                        // 木箱对角木条
                        var cross = Path()
                        cross.move(to: CGPoint(x: boxRect.minX + 2, y: boxRect.minY + 2))
                        cross.addLine(to: CGPoint(x: boxRect.maxX - 2, y: boxRect.maxY - 2))
                        cross.move(to: CGPoint(x: boxRect.maxX - 2, y: boxRect.minY + 2))
                        cross.addLine(to: CGPoint(x: boxRect.minX + 2, y: boxRect.maxY - 2))
                        context.stroke(cross, with: .color(Color.black.opacity(0.16)), lineWidth: 1.2)
                    }
                }
            }

            // 调酒师（玩家）
            let center = CGPoint(x: CGFloat(player.1) * cell + cell / 2,
                                 y: CGFloat(player.0) * cell + cell / 2)
            let body = CGRect(x: center.x - cell * 0.29, y: center.y - cell * 0.29,
                              width: cell * 0.58, height: cell * 0.58)
            context.fill(Path(ellipseIn: body.insetBy(dx: -1.5, dy: -1.5)),
                         with: .color(Color.gold.opacity(0.28)))
            context.fill(Path(ellipseIn: body), with: .color(Color(hex: 0xF6EFE3)))
            context.stroke(Path(ellipseIn: body), with: .color(Color.gold.opacity(0.9)), lineWidth: 1.6)
            let inner = body.insetBy(dx: cell * 0.14, dy: cell * 0.14)
            context.stroke(Path(ellipseIn: inner), with: .color(Color(hex: 0x8A6A46)), lineWidth: 1.4)
            context.fill(Path(ellipseIn: inner.insetBy(dx: cell * 0.06, dy: cell * 0.06)),
                         with: .color(Color(hex: 0xC99A63).opacity(0.5)))
        }
        .frame(width: CGFloat(cols) * cell, height: CGFloat(rows) * cell)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: Color.black.opacity(0.35), radius: 8, y: 4)
    }
}
