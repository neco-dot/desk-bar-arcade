import SwiftUI
import Combine

private struct MineCell: Equatable {
    var isMine = false
    var revealed = false
    var flagged = false
    var near = 0
}

struct MinesweeperView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    private let side = 9
    private let mineCount = 10
    private let cellSize: CGFloat = 42

    @State private var cells: [MineCell] = []
    @State private var started = false
    @State private var finished = false
    @State private var lost = false
    @State private var seconds = 0
    @State private var flagMode = false
    @State private var timerOn = false
    @State private var bestTime: Int? = nil
    @State private var cursor = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var flagCount: Int { cells.filter { $0.flagged }.count }
    private var minesLeft: Int { mineCount - flagCount }

    var body: some View {
        GameShell(game: .minesweeper,
                  hint: "方向键移动 · 空格 挖开 · F 插旗 · R 重开",
                  onBack: onBack,
                  onRestart: { reset() }) {
            ZStack {
                VStack(spacing: 12) {
                    statusBar
                    Spacer(minLength: 0)
                    board
                    Spacer(minLength: 0)
                    legend
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if finished { resultOverlay }
            }
        }
        .onAppear {
            if cells.isEmpty { reset() }
            bestTime = store.best(.minesweeper)
        }
        .onReceive(ticker) { _ in
            if timerOn && !finished && started { seconds += 1 }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            guard !finished else { return }
            if event.isLeft {
                cursor = cursor % side == 0 ? cursor + side - 1 : cursor - 1
            } else if event.isRight {
                cursor = cursor % side == side - 1 ? cursor - side + 1 : cursor + 1
            } else if event.isUp {
                cursor = (cursor - side + side * side) % (side * side)
            } else if event.isDown {
                cursor = (cursor + side) % (side * side)
            } else if event.isSpace || event.isReturn {
                tap(cursor, forceReveal: true)
            } else if event.chars.lowercased() == "f" {
                toggleFlag(cursor)
            } else if event.isR {
                reset()
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "flag.fill", value: "\(minesLeft)", tint: .rose)
            CountBadge(icon: "timer", value: timeText, tint: .gold)
            Spacer()
            Button {
                flagMode.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: flagMode ? "flag.fill" : "hand.tap.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(flagMode ? "插旗模式" : "挖开模式")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(flagMode ? Color(hex: 0x1A1206) : Color.muted)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(flagMode ? Color.violet : Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
        }
    }

    private var timeText: String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var board: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(hex: 0x191411))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                )

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellSize), spacing: 3), count: side),
                      spacing: 3) {
                ForEach(cells.indices, id: \.self) { index in
                    cellView(index)
                }
            }
            .padding(8)
        }
        .frame(width: cellSize * CGFloat(side) + 3 * CGFloat(side - 1) + 16,
               height: cellSize * CGFloat(side) + 3 * CGFloat(side - 1) + 16)
    }

    private func cellView(_ index: Int) -> some View {
        let cell = cells[index]
        return ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(fill(for: cell))
                if cell.revealed {
                    if cell.isMine {
                        Image(systemName: "burst.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.rose)
                    } else if cell.near > 0 {
                        Text("\(cell.near)")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(numberColor(cell.near))
                    }
                } else if cell.flagged {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.rose)
                } else {
                    Circle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 3.5, height: 3.5)
                }
                if !cell.revealed && !cell.flagged {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.07), .clear],
                                             startPoint: .top, endPoint: .bottom))
                }
            }
            .frame(width: cellSize, height: cellSize)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(cell.revealed ? Color.white.opacity(0.04) : Color.white.opacity(0.09),
                                  lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.gold.opacity(cursor == index ? 0.95 : 0), lineWidth: 2)
            )
            .contentShape(Rectangle())
            .gesture(
            LongPressGesture(minimumDuration: 0.35)
                .onEnded { _ in
                    guard !finished, !cells[index].revealed else { return }
                    toggleFlag(index)
                }
                .exclusively(before: TapGesture().onEnded { tap(index) })
        )
    }

    private func fill(for cell: MineCell) -> Color {
        if cell.revealed {
            return cell.isMine ? Color(hex: 0x4A1B24) : Color(hex: 0x14100D)
        }
        return Color(hex: 0x34291D)
    }

    private func numberColor(_ n: Int) -> Color {
        switch n {
        case 1: return .mint
        case 2: return .gold
        case 3: return .rose
        case 4: return .violet
        default: return .cream.opacity(0.85)
        }
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 9))
                .foregroundStyle(Color.muted)
            Text("第一次点击一定安全 · 数字表示周围的雷数")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .panel(radius: 9, fill: Color.white.opacity(0.03))
        .padding(.bottom, 6)
    }

    private var resultOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 9) {
                Text(lost ? "踩到雷了" : "排雷完成")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(lost ? Color.rose : Color.gold)
                Text(lost ? "再试一次，这次记住了" : "用时 \(seconds) 秒\(bestTime == seconds ? " · 新纪录" : "")")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.cream.opacity(0.85))
                SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) {
                    reset()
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

    // MARK: 逻辑

    private func reset() {
        cells = Array(repeating: MineCell(), count: side * side)
        started = false
        finished = false
        lost = false
        seconds = 0
        flagMode = false
        timerOn = false
    }

    private func index(_ r: Int, _ c: Int) -> Int { r * side + c }

    private func neighbors(_ i: Int) -> [Int] {
        let r = i / side
        let c = i % side
        var result: [Int] = []
        for dr in -1...1 {
            for dc in -1...1 {
                if dr == 0 && dc == 0 { continue }
                let nr = r + dr
                let nc = c + dc
                if nr >= 0 && nr < side && nc >= 0 && nc < side {
                    result.append(index(nr, nc))
                }
            }
        }
        return result
    }

    private func tap(_ i: Int, forceReveal: Bool = false) {
        guard !finished else { return }
        if flagMode && !forceReveal {
            toggleFlag(i)
            return
        }
        guard !cells[i].flagged else { return }
        if !started { placeMines(avoiding: i) }
        guard !cells[i].revealed else { return }

        if cells[i].isMine {
            revealAll()
            lost = true
            timerOn = false
            withAnimation { finished = true }
            return
        }

        floodReveal(from: i)
        if checkWin() {
            timerOn = false
            store.submit(.minesweeper, value: seconds)
            bestTime = store.best(.minesweeper)
            store.addCoins(max(10, 80 - seconds))
            withAnimation { finished = true }
        }
    }

    private func toggleFlag(_ i: Int) {
        guard !cells[i].revealed else { return }
        cells[i].flagged.toggle()
    }

    private func placeMines(avoiding start: Int) {
        started = true
        timerOn = true
        let safe = Set([start] + neighbors(start))
        var candidates = Array(0..<(side * side)).filter { !safe.contains($0) }
        candidates.shuffle()
        for i in candidates.prefix(mineCount) {
            cells[i].isMine = true
        }
        for i in 0..<(side * side) where !cells[i].isMine {
            cells[i].near = neighbors(i).filter { cells[$0].isMine }.count
        }
    }

    private func floodReveal(from start: Int) {
        var stack = [start]
        while let i = stack.popLast() {
            guard !cells[i].revealed, !cells[i].flagged else { continue }
            cells[i].revealed = true
            if cells[i].near == 0 && !cells[i].isMine {
                stack.append(contentsOf: neighbors(i))
            }
        }
    }

    private func revealAll() {
        for i in cells.indices {
            if cells[i].isMine { cells[i].revealed = true }
        }
    }

    private func checkWin() -> Bool {
        cells.allSatisfy { $0.isMine || $0.revealed }
    }
}
