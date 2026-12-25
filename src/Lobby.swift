import SwiftUI

struct LobbyView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var controls: WindowControls

    @State private var selected: Int
    var onPick: (GameID) -> Void

    private let games = GameID.allCases

    /// focus：从游戏返回时，焦点停在刚才玩的那款上
    init(focus: GameID? = nil, onPick: @escaping (GameID) -> Void) {
        self.onPick = onPick
        let all = GameID.allCases
        _selected = State(initialValue: focus.flatMap { all.firstIndex(of: $0) } ?? 0)
    }

    /// 列数跟着窗口宽度走：小面板 2 列，全屏 5 列
    @State private var columns = 2

    private var rows: [[GameID]] {
        stride(from: 0, to: games.count, by: columns).map {
            Array(games[$0..<min($0 + columns, games.count)])
        }
    }

    /// 第一行贴顶显示，别被"居中"推到标题栏底下
    private func anchorFor(_ index: Int, _ cols: Int) -> UnitPoint {
        index / max(1, cols) == 0 ? .top : .center
    }

    private func columnCount(for width: CGFloat) -> Int {
        let usable = width - 32
        let per = usable / 176
        return max(2, min(5, Int(per)))
    }

    var body: some View {
        GeometryReader { geo in
            let cols = columnCount(for: geo.size.width)
            // 卡片高度跟着窗口走：全屏时把纵向空间用满，不堆在顶上留一大片空
            let rowsCount = max(1, Int(ceil(Double(games.count) / Double(cols))))
            let availH = geo.size.height - 70 - 26 - 14 - CGFloat(rowsCount - 1) * 12
            let rowH = min(240, max(166, availH / CGFloat(rowsCount)))
            VStack(spacing: 0) {
                header

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                                HStack(spacing: 12) {
                                    ForEach(row) { game in
                                        LobbyTile(
                                            game: game,
                                            best: store.best(game),
                                            focused: games.firstIndex(of: game) == selected,
                                            action: { onPick(game) }
                                        )
                                        .id(games.firstIndex(of: game) ?? 0)
                                    }
                                    ForEach(0..<max(0, cols - row.count), id: \.self) { _ in
                                        Color.clear.frame(maxWidth: .infinity)
                                    }
                                }
                                .frame(height: rowH)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 22)
                        .padding(.bottom, 10)
                    }
                    .defaultScrollAnchor(.top)
                    .onAppear {
                        columns = cols
                        // 首行交给 defaultScrollAnchor 贴顶；只有从游戏返回、焦点在别处时才补一次滚动
                        guard selected != 0 else { return }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 60_000_000)
                            proxy.scrollTo(selected, anchor: anchorFor(selected, cols))
                        }
                    }
                    .onChange(of: selected) { _, value in
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(value, anchor: anchorFor(value, cols))
                        }
                    }
                }

                footer
            }
            .onAppear { columns = cols }
            .onChange(of: cols) { _, value in columns = value }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            let total = games.count
            guard total > 0 else { return }

            // 1–9、0 直选
            if let number = Int(event.chars) {
                let index = number == 0 ? 9 : number - 1
                if index >= 0 && index < total {
                    onPick(games[index])
                    return
                }
            }

            if event.isLeft { selected = max(0, selected - 1) }
            else if event.isRight { selected = min(total - 1, selected + 1) }
            else if event.isUp { selected = max(0, selected - columns) }
            else if event.isDown { selected = min(total - 1, selected + columns) }
            else if event.isReturn || event.isSpace { onPick(games[min(selected, total - 1)]) }
        }
    }

    // MARK: 顶部

    private var header: some View {
        HStack(spacing: 10) {
            DragGrip()

            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [Color.gold, Color.goldDeep],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "suit.spade.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1A1206))
            }
            .frame(width: 34, height: 34)
            .shadow(color: Color.gold.opacity(0.45), radius: 8, y: 2)

            VStack(alignment: .leading, spacing: 0) {
                Text("桌面吧台")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.cream)
                Text("DESK BAR · ARCADE")
                    .font(.system(size: 7.5, weight: .black, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(Color.gold.opacity(0.8))
            }

            Spacer(minLength: 4)

            CountBadge(icon: "sparkles", value: "\(store.coins)")

            IconButton(systemName: controls.floating ? "pin.fill" : "pin",
                       tint: controls.floating ? .gold : .muted,
                       size: 28) {
                controls.toggleFloat()
            }

            IconButton(systemName: controls.fullscreen
                       ? "arrow.down.right.and.arrow.up.left"
                       : "arrow.up.left.and.arrow.down.right",
                       tint: controls.fullscreen ? .gold : .muted,
                       size: 28) {
                controls.toggleFull()
            }

            IconButton(systemName: "xmark", tint: .muted, size: 28) {
                controls.hide()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(DragHandle())          // 标题栏空白处按住就能拖
        .glassCard(radius: 18, tint: .gold, strength: 0.42)
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: 底部

    private var footer: some View {
        HStack(spacing: 0) {
            Text("↑↓←→ 选择 · ↵ 进入 · 数字直选")
            Spacer()
            Text("拖标题栏 或 ⌥拖 移动 · ⌥⌘F 全屏 · Esc 收起")
        }
        .font(.system(size: 9.5, weight: .medium, design: .rounded))
        .foregroundStyle(Color.muted.opacity(0.75))
        .shadow(color: .black.opacity(0.7), radius: 3, y: 1)
        .padding(.horizontal, 18)
        .frame(height: 26)
        .background(DragHandle())          // 底部提示条也能拖
    }
}

// MARK: - 拖动抓手

/// 按住它就能把面板拖到任意位置（系统原生拖动，跟手不卡；⌥ + 任意处拖动也行）
struct DragGrip: View {
    @State private var hovering = false

    var body: some View {
        ZStack {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(hovering ? Color.gold : Color.muted)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.16 : 0.06)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

            // 真正的拖动层压在上面：mouseDown 直接 performDrag
            DragHandle()
                .frame(width: 28, height: 28)
        }
        .frame(width: 26, height: 26)
        .onHover { hovering = $0 }
        .help("按住拖动面板")
    }
}

// MARK: - 大厅卡片

struct LobbyTile: View {
    let game: GameID
    let best: Int?
    var focused: Bool = false
    var action: () -> Void

    @State private var hover = false

    private var active: Bool { hover || focused }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                GameArtwork(game: game)
                    .frame(maxWidth: .infinity)
                    .frame(height: 78)

                Spacer(minLength: 6)

                Text(game.title)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.cream)

                Text(game.subtitle)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.muted.opacity(0.9))
                    .lineLimit(1)
                    .padding(.top, 2)

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    Spacer(minLength: 0)
                    Image(systemName: "crown.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.muted.opacity(0.5))
                    Text(best.map { "\($0)" } ?? "—")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.muted.opacity(0.8))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .glassCard(radius: 14, tint: game.tint, strength: active ? 0.44 : 0.54, shadow: false)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(game.tint.opacity(focused ? 0.85 : (active ? 0.35 : 0.0)),
                                  lineWidth: focused ? 1.8 : 1)
            )
            .shadow(color: game.tint.opacity(active ? 0.30 : 0.0), radius: active ? 12 : 0, y: 4)
            .scaleEffect(active ? 1.018 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { hover = hovering }
        }
    }
}

// MARK: - 每款游戏的小插画

struct GameArtwork: View {
    let game: GameID

    var body: some View {
        ZStack {
            switch game {
            case .blackjack: BlackjackArt()
            case .memory: MemoryArt()
            case .tetris: TetrisArt()
            case .tile2048: TileArt()
            case .minesweeper: MinesArt()
            case .gomoku: GomokuArt()
            case .snake: SnakeArt()
            case .sokoban: SokobanArt()
            case .breakout: BreakoutArt()
            case .fifteen: FifteenArt()
            case .shooter: ShooterArt()
            case .rogue: RogueArt()
            case .pong: PongArt()
            case .pour: PourArt()
            case .typing: TypingArt()
            case .tank: TankArt()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MiniCard: View {
    let rank: String
    let suit: String
    var dark = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(dark ? Color(hex: 0x3A1717) : Color(hex: 0xF8F2E5))
            if dark {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.gold.opacity(0.35), lineWidth: 0.8)
                    .padding(2)
            }
            VStack(spacing: 0) {
                Text(rank)
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                Text(suit)
                    .font(.system(size: 12))
            }
            .foregroundStyle(dark ? Color.gold : Color(hex: 0xB23A48))
        }
        .frame(width: 30, height: 42)
        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
    }
}

private struct BlackjackArt: View {
    var body: some View {
        ZStack {
            MiniCard(rank: "A", suit: "♠")
                .rotationEffect(.degrees(-13))
                .offset(x: -12, y: 2)
            MiniCard(rank: "K", suit: "♥", dark: true)
                .rotationEffect(.degrees(11))
                .offset(x: 13, y: -1)
        }
    }
}

private struct MemoryArt: View {
    var body: some View {
        let colors: [Color] = [.gold, .rose, .mint, .violet]
        let symbols = ["star.fill", "star", "star", "star.fill"]
        return VStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { r in
                HStack(spacing: 5) {
                    ForEach(0..<2, id: \.self) { c in
                        let i = r * 2 + c
                        ZStack {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(i % 3 == 0 ? Color(hex: 0xF8F2E5) : colors[i].opacity(0.28))
                            Image(systemName: symbols[i])
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(i % 3 == 0 ? Color(hex: 0xB23A48) : colors[i])
                        }
                        .frame(width: 26, height: 30)
                    }
                }
            }
        }
    }
}

private struct TileArt: View {
    var body: some View {
        let tiles: [(String, Color)] = [("2", .gold.opacity(0.22)), ("4", .gold.opacity(0.4)),
                                        ("8", .gold.opacity(0.62)), ("16", .gold)]
        return VStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { r in
                HStack(spacing: 5) {
                    ForEach(0..<2, id: \.self) { c in
                        let item = tiles[r * 2 + c]
                        ZStack {
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(item.1)
                            Text(item.0)
                                .font(.system(size: 10, weight: .heavy, design: .rounded))
                                .foregroundStyle(item.0 == "16" ? Color(hex: 0x1A1206) : Color.cream)
                        }
                        .frame(width: 30, height: 30)
                    }
                }
            }
        }
    }
}

private struct MinesArt: View {
    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { c in
                        let index = r * 3 + c
                        ZStack {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(index == 1 ? Color.violet.opacity(0.25) : Color.white.opacity(0.07))
                            if index == 1 {
                                Image(systemName: "flag.fill")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(Color.violet)
                            } else if index == 4 {
                                Text("2").font(.system(size: 8, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Color.mint)
                            } else if index == 2 {
                                Circle().fill(Color.rose).frame(width: 4, height: 4)
                            }
                        }
                        .frame(width: 18, height: 18)
                    }
                }
            }
        }
    }
}

private struct SnakeArt: View {
    var body: some View {
        Canvas { ctx, size in
            let unit: CGFloat = 9
            let origin = CGPoint(x: 6, y: 10)
            let body: [(Int, Int)] = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (3, 2)]
            for (i, p) in body.enumerated() {
                let rect = CGRect(x: origin.x + CGFloat(p.0) * unit,
                                  y: origin.y + CGFloat(p.1) * unit,
                                  width: unit - 1.6, height: unit - 1.6)
                let color = i == body.count - 1 ? Color.mint : Color.mint.opacity(0.55)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(color))
            }
            let food = CGRect(x: origin.x + 5 * unit, y: origin.y + 0.4 * unit, width: 7, height: 7)
            ctx.fill(Path(ellipseIn: food), with: .color(.rose))
            ctx.fill(Path(ellipseIn: food.offsetBy(dx: 1, dy: -3).insetBy(dx: 2.5, dy: 1.5)),
                     with: .color(.mint.opacity(0.8)))
        }
        .frame(width: 64, height: 44)
    }
}

private struct BreakoutArt: View {
    var body: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { c in
                        RoundedRectangle(cornerRadius: 1.6)
                            .fill([Color.rose, Color.gold, Color.violet][r].opacity(0.85 - Double(c) * 0.05))
                            .frame(width: 15, height: 6)
                    }
                }
            }
            ZStack(alignment: .top) {
                Capsule().fill(Color.cream.opacity(0.9)).frame(width: 34, height: 4)
                Circle().fill(Color.gold).frame(width: 6, height: 6).offset(y: -12)
            }
            .frame(height: 20)
        }
    }
}

private struct TetrisArt: View {
    var body: some View {
        let blocks: [(Int, Int, Color)] = [(0, 0, .violet), (0, 1, .violet),
                                           (1, 1, .violet), (2, 1, .violet)]
        return ZStack {
            ForEach(0..<blocks.count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(blocks[i].2.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                    )
                    .offset(x: CGFloat(blocks[i].0 - 1) * 24 + 12,
                            y: CGFloat(blocks[i].1 - 1) * 24 + 12)
            }
        }
        .frame(width: 96, height: 96)
    }
}

private struct GomokuArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(hex: 0xD8B98A))
                .frame(width: 78, height: 78)
            Canvas { context, size in
                var path = Path()
                for i in 0..<5 {
                    let p = CGFloat(i) * size.width / 4
                    path.move(to: CGPoint(x: 0, y: p))
                    path.addLine(to: CGPoint(x: size.width, y: p))
                    path.move(to: CGPoint(x: p, y: 0))
                    path.addLine(to: CGPoint(x: p, y: size.height))
                }
                context.stroke(path, with: .color(Color(hex: 0x6B4E2E).opacity(0.5)), lineWidth: 0.8)
            }
            .frame(width: 66, height: 66)
            Circle().fill(Color(hex: 0x1B1512)).frame(width: 16, height: 16)
                .offset(x: -11, y: -11)
            Circle().fill(Color(hex: 0xF5EBD9)).frame(width: 16, height: 16)
                .offset(x: 11, y: 11)
        }
    }
}

private struct SokobanArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .frame(width: 86, height: 62)
            Circle().fill(Color.gold.opacity(0.5)).frame(width: 12, height: 12)
                .offset(x: 22, y: 0)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color(hex: 0xB5763F))
                .frame(width: 34, height: 34)
                .overlay(
                    Rectangle().fill(Color.black.opacity(0.18)).frame(height: 1)
                )
                .offset(x: -6, y: 0)
            Circle().fill(Color(hex: 0xF6EFE3)).frame(width: 13, height: 13)
                .offset(x: -30, y: 18)
        }
    }
}

private struct FifteenArt: View {
    var body: some View {
        let items: [(String, Bool)] = [("1", true), ("2", true), ("3", false), ("", false)]
        return VStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { r in
                HStack(spacing: 5) {
                    ForEach(0..<2, id: \.self) { c in
                        let item = items[r * 2 + c]
                        ZStack {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(item.0.isEmpty ? Color.white.opacity(0.03)
                                                     : Color(hex: 0x2B2318))
                            if !item.0.isEmpty {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                                Text(item.0)
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Color.cream)
                            }
                        }
                        .frame(width: 30, height: 30)
                    }
                }
            }
        }
    }
}

// MARK: - 四款新游戏的卡片插画

private struct ShooterArt: View {
    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Triangle()
                    .fill([Color.rose, Color.mint, Color.violet][i])
                    .frame(width: 16, height: 14)
                    .offset(x: CGFloat(i - 1) * 34, y: -16 + CGFloat(i % 2) * 8)
            }
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .fill(Color.gold)
                    .frame(width: 3, height: 12)
                    .offset(x: CGFloat(i - 1) * 12, y: 6)
            }
            Triangle()
                .fill(Color.cream)
                .frame(width: 20, height: 18)
                .rotationEffect(.degrees(180))
                .offset(y: 26)
        }
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct RogueArt: View {
    private let cells: [(String, Color)] = [
        ("舱", .clear), ("", .clear), ("梯", .gold),
        ("", .clear), ("酒", .cream), ("鼠", .rose),
        ("", .clear), ("药", .mint), ("", .clear)
    ]

    var body: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { col in
                        let item = cells[row * 3 + col]
                        Text(item.0)
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(item.1)
                            .frame(width: 24, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(item.0 == "舱" ? Color(hex: 0x3A2C22) : Color.white.opacity(0.06))
                            )
                    }
                }
            }
        }
    }
}

private struct PongArt: View {
    var body: some View {
        ZStack {
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 56)
            Capsule().fill(Color.gold).frame(width: 7, height: 30).offset(x: -44)
            Capsule().fill(Color.cream.opacity(0.85)).frame(width: 7, height: 30).offset(x: 44)
            Circle().fill(Color.white).frame(width: 9, height: 9)
        }
    }
}

private struct PourArt: View {
    var body: some View {
        ZStack {
            // 酒杯
            Path { p in
                p.move(to: CGPoint(x: 22, y: 0))
                p.addLine(to: CGPoint(x: 58, y: 0))
                p.addLine(to: CGPoint(x: 40, y: 34))
                p.closeSubpath()
            }
            .fill(LinearGradient(colors: [Color.mint.opacity(0.85), Color.mint.opacity(0.35)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: 80, height: 40)
            .overlay(
                Rectangle().fill(Color.cream.opacity(0.5)).frame(width: 2, height: 16).offset(y: 26)
            )
            Text("M")
                .font(.system(size: 13, weight: .black, design: .rounded))
                .foregroundStyle(Color.cream)
                .offset(y: -8)
        }
    }
}

// MARK: - 坦克插画

private struct TankArt: View {
    var body: some View {
        ZStack {
            // 三块砖
            VStack(spacing: 3) {
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(hex: 0xB4633A).opacity(0.85))
                                .frame(width: 14, height: 9)
                        }
                    }
                }
            }
            .offset(x: 18, y: -22)

            // 坦克
            VStack(spacing: 0) {
                Capsule().fill(Color(hex: 0xFFE2AE)).frame(width: 3, height: 14)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(hex: 0xD9A24B))
                    .frame(width: 26, height: 16)
                    .overlay(
                        HStack(spacing: 16) {
                            Capsule().fill(Color.black.opacity(0.55)).frame(width: 4, height: 16)
                            Capsule().fill(Color.black.opacity(0.55)).frame(width: 4, height: 16)
                        }
                    )
            }
            .offset(x: -16, y: 16)
        }
        .frame(width: 96, height: 70)
    }
}

// MARK: - 下落打字插画

private struct TypingArt: View {
    private let demo: [(String, Color, CGFloat, CGFloat)] = [
        ("cat", Color(hex: 0xEDE6DA), -30, -16),
        ("word", Color.gold, 2, -2),
        ("sun", Color(hex: 0xEDE6DA), 34, 14)
    ]

    var body: some View {
        ZStack {
            ForEach(Array(demo.enumerated()), id: \.offset) { _, item in
                Text(item.0)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(item.1)
                    .padding(.horizontal, 5)
                    .frame(height: 15)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.white.opacity(item.0 == "word" ? 0.16 : 0.07))
                    )
                    .offset(x: item.2, y: item.3)
            }
            Rectangle()
                .fill(Color.mint)
                .frame(width: 2, height: 14)
                .offset(x: 40, y: 28)
        }
        .frame(width: 96, height: 70)
    }
}
