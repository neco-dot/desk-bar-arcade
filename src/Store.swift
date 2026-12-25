import SwiftUI

// MARK: - 游戏分类

enum GameCategory: String, CaseIterable, Identifiable {
    case all, cards, board, puzzle, arcade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .cards: return "卡牌"
        case .board: return "棋类"
        case .puzzle: return "益智"
        case .arcade: return "街机"
        }
    }

    var tint: Color {
        switch self {
        case .all: return .gold
        case .cards: return .rose
        case .board: return .cream
        case .puzzle: return .mint
        case .arcade: return .violet
        }
    }
}

// MARK: - 游戏清单

enum GameID: String, CaseIterable, Identifiable {
    case blackjack, memory, tetris, tile2048, minesweeper, gomoku,
         snake, sokoban, breakout, fifteen,
         shooter, rogue, pong, typing, tank, pour

    /// 大厅里出现的顺序（pour 是上一版调酒接单，已由下落打字取代，不再展示）
    static var allCases: [GameID] {
        [.blackjack, .typing, .tetris, .tile2048, .memory, .minesweeper,
         .gomoku, .snake, .sokoban, .breakout, .fifteen,
         .shooter, .rogue, .pong, .tank]
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blackjack: return "21 点"
        case .memory: return "记忆翻牌"
        case .tetris: return "俄罗斯方块"
        case .tile2048: return "2048"
        case .minesweeper: return "扫雷"
        case .gomoku: return "五子棋"
        case .snake: return "贪吃蛇"
        case .sokoban: return "推箱子"
        case .breakout: return "打砖块"
        case .fifteen: return "数字华容道"
        case .shooter: return "吧台防线"
        case .rogue: return "酒窖地牢"
        case .pong: return "吧台乒乓"
        case .typing: return "下落打字"
        case .pour: return "调酒接单"
        case .tank: return "弹弹坦克"
        }
    }

    var enTitle: String {
        switch self {
        case .blackjack: return "BLACKJACK"
        case .memory: return "MEMORY"
        case .tetris: return "TETRIS"
        case .tile2048: return "2048"
        case .minesweeper: return "MINES"
        case .gomoku: return "GOMOKU"
        case .snake: return "SNAKE"
        case .sokoban: return "SOKOBAN"
        case .breakout: return "BREAKOUT"
        case .fifteen: return "15 PUZZLE"
        case .shooter: return "BAR DEFENSE"
        case .rogue: return "CELLAR"
        case .pong: return "PONG"
        case .typing: return "FALLING WORDS"
        case .pour: return "POUR"
        case .tank: return "TANK TROUBLE"
        }
    }

    var subtitle: String {
        switch self {
        case .blackjack: return "跟庄家赌到 21 点，别爆牌"
        case .memory: return "翻牌配对，用最少的步数清台"
        case .tetris: return "堆叠落块，一行消一行"
        case .tile2048: return "合并数字，拼出 2048"
        case .minesweeper: return "排雷九宫格，一步都不能错"
        case .gomoku: return "连成五子，先手必胜"
        case .snake: return "吃樱桃变长，别咬到自己"
        case .sokoban: return "把木箱推到酒桶位上"
        case .breakout: return "接球打砖，清空整面墙"
        case .fifteen: return "滑动数字，从 1 排到 15"
        case .shooter: return "守住吧台，打掉下压的酒虫"
        case .rogue: return "自动锁敌开火，站到最后一刻"
        case .pong: return "左右对拉，先到 7 分赢"
        case .typing: return "单词往下掉，敲字母打下来"
        case .pour: return "照着配方敲字母，限时出酒"
        case .tank: return "子弹会弹墙，小心打到自己"
        }
    }

    var category: GameCategory {
        switch self {
        case .blackjack, .memory: return .cards
        case .gomoku: return .board
        case .tile2048, .minesweeper, .sokoban, .fifteen: return .puzzle
        case .snake, .breakout, .tetris, .shooter, .pong: return .arcade
        case .rogue: return .arcade
        case .typing: return .puzzle
        case .pour: return .puzzle
        case .tank: return .arcade
        }
    }

    var tint: Color {
        switch self {
        case .blackjack: return .rose
        case .memory: return .gold
        case .tetris: return .violet
        case .tile2048: return .mint
        case .minesweeper: return .violet
        case .gomoku: return .cream
        case .snake: return .mint
        case .sokoban: return .gold
        case .breakout: return .rose
        case .fifteen: return .mint
        case .shooter: return .rose
        case .rogue: return .violet
        case .pong: return .mint
        case .typing: return .gold
        case .pour: return .gold
        case .tank: return .mint
        }
    }

    var bestLabel: String {
        switch self {
        case .blackjack: return "最高筹码"
        case .memory: return "最少步数"
        case .tetris: return "最高分"
        case .tile2048: return "最高分"
        case .minesweeper: return "最快秒数"
        case .gomoku: return "最长连胜"
        case .snake: return "最高分"
        case .sokoban: return "通过关数"
        case .breakout: return "最高分"
        case .fifteen: return "最少步数"
        case .shooter: return "最高分"
        case .rogue: return "最多击杀"
        case .pong: return "最多胜场"
        case .typing: return "最高分"
        case .pour: return "最高分"
        case .tank: return "通过关数"
        }
    }

    var lowerIsBetter: Bool {
        switch self {
        case .memory, .minesweeper, .fifteen: return true
        default: return false
        }
    }
}

// MARK: - 数据存储

final class AppStore: ObservableObject {
    @Published var coins: Int { didSet { defaults.set(coins, forKey: "coins") } }
    @Published var bests: [String: Int] { didSet { defaults.set(bests, forKey: "bests") } }
    @Published var chips: Int { didSet { defaults.set(chips, forKey: "chips") } }

    private let defaults = UserDefaults.standard

    init() {
        coins = defaults.object(forKey: "coins") as? Int ?? 0
        bests = defaults.object(forKey: "bests") as? [String: Int] ?? [:]
        let storedChips = defaults.object(forKey: "chips") as? Int ?? 200
        chips = storedChips
    }

    func addCoins(_ n: Int) {
        guard n > 0 else { return }
        coins += n
    }

    func best(_ game: GameID) -> Int? {
        bests[game.rawValue]
    }

    func submit(_ game: GameID, value: Int) {
        let current = bests[game.rawValue]
        if let current {
            if game.lowerIsBetter {
                if value > 0 && value < current { bests[game.rawValue] = value }
            } else if value > current {
                bests[game.rawValue] = value
            }
        } else if value > 0 {
            bests[game.rawValue] = value
        }
    }
}
