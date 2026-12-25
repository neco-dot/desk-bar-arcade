import SwiftUI

enum Screen: Equatable {
    case lobby
    case game(GameID)
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var controls: WindowControls

    @State private var screen: Screen = RootView.launchScreen()
    @State private var lastGame: GameID?

    /// 支持 `--game snake` 直接进入某个游戏（便于调试与演示）
    static func launchScreen() -> Screen {
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--game"), index + 1 < args.count,
           let game = GameID(rawValue: args[index + 1]) {
            return .game(game)
        }
        return .lobby
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 背景完全是透明的：桌面上只有一片片玻璃卡片，没有"面板"这个框
                // 空白处按下拖动由 FirstMouseHostingView 交给系统原生拖动，这里不再挂手势（避免逐帧抖）
                AppBackground()

                switch screen {
                case .lobby:
                    LobbyView(focus: lastGame) { game in
                        lastGame = game
                        withAnimation(.easeInOut(duration: 0.22)) {
                            screen = .game(game)
                        }
                    }
                    .transition(.opacity)
                case .game(let game):
                    GameHost(game: game) {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            screen = .lobby
                        }
                    }
                    // 小面板里就是 460×700；全屏时整体放大一点，别缩成一小块
                    .frame(width: 460, height: 700)
                    .scaleEffect(gameScale(geo.size))
                    .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .preferredColorScheme(.dark)
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            // Esc 退出当前游戏；⌫ 在游戏里留给游戏自己(打字打错要清空)，只在大厅当"收起面板"
            if event.isEscape {
                if case .game = screen {
                    withAnimation(.easeInOut(duration: 0.2)) { screen = .lobby }
                } else if controls.fullscreen {
                    controls.toggleFull()
                } else {
                    controls.hide()
                }
            } else if event.isDelete, case .lobby = screen {
                if controls.fullscreen { controls.toggleFull() } else { controls.hide() }
            }
        }
    }

    /// 全屏时把游戏区放大到 1～1.55 倍，边距不会太空
    private func gameScale(_ size: CGSize) -> CGFloat {
        let fit = min(size.width / 460, size.height / 700)
        return min(max(fit, 1), 1.55)
    }
}

// MARK: - 游戏容器

struct GameHost: View {
    let game: GameID
    var onBack: () -> Void

    var body: some View {
        switch game {
        case .blackjack:
            BlackjackView(onBack: onBack)
        case .memory:
            MemoryView(onBack: onBack)
        case .tile2048:
            Tile2048View(onBack: onBack)
        case .minesweeper:
            MinesweeperView(onBack: onBack)
        case .snake:
            SnakeView(onBack: onBack)
        case .breakout:
            BreakoutView(onBack: onBack)
        case .tetris:
            TetrisView(onBack: onBack)
        case .gomoku:
            GomokuView(onBack: onBack)
        case .sokoban:
            SokobanView(onBack: onBack)
        case .fifteen:
            FifteenView(onBack: onBack)
        case .shooter:
            ShooterView(onBack: onBack)
        case .rogue:
            RogueView(onBack: onBack)
        case .pong:
            PongView(onBack: onBack)
        case .pour:
            PourView(onBack: onBack)
        case .typing:
            TypingView(onBack: onBack)
        case .tank:
            TankView(onBack: onBack)
        }
    }
}

// MARK: - 通用游戏外框

struct GameShell<Content: View>: View {
    let game: GameID
    var hint: String
    var onBack: () -> Void
    var onRestart: (() -> Void)?

    @EnvironmentObject private var store: AppStore
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.hairline)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .glassCard(radius: 22, tint: game.tint, strength: 0.56)
    }

    private var header: some View {
        HStack(spacing: 10) {
            IconButton(systemName: "chevron.left", tint: .cream, size: 32, action: onBack)

            VStack(alignment: .leading, spacing: 1) {
                Text(game.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.cream)
                Text(game.enTitle)
                    .font(.system(size: 8, weight: .black, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(game.tint.opacity(0.75))
            }

            Spacer(minLength: 4)

            CountBadge(icon: "crown.fill", value: bestText, tint: game.tint)

            if let onRestart {
                IconButton(systemName: "arrow.counterclockwise", tint: .muted, size: 28, action: onRestart)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
    }

    private var bestText: String {
        guard let value = store.best(game) else { return "—" }
        return game.lowerIsBetter ? "\(value)s" : "\(value)"
    }

    private var footer: some View {
        Text(hint)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(Color.muted.opacity(0.8))
            .frame(maxWidth: .infinity)
            .frame(height: 26)
    }
}
