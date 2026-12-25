import SwiftUI
import Combine

// MARK: - 数字华容道

struct FifteenView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    private let side = 4
    private let cell: CGFloat = 78

    @State private var tiles: [Int] = []
    @State private var moves = 0
    @State private var solved = false
    @State private var message = "方向键推数字，排成 1 到 15"

    var body: some View {
        GameShell(game: .fifteen,
                  hint: "方向键 推数字 · R 重打乱 · Esc 返回",
                  onBack: onBack,
                  onRestart: { shuffle() }) {
            ZStack {
                VStack(spacing: 10) {
                    statusBar
                    Spacer(minLength: 0)
                    boardView
                    Spacer(minLength: 0)
                    Text(message)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.muted)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

                if solved { solvedOverlay }
            }
        }
        .onAppear {
            if tiles.isEmpty { shuffle() }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { shuffle(); return }
            guard !solved else {
                if event.isSpace || event.isReturn { shuffle() }
                return
            }
            if event.isUp { slide(1, 0) }
            else if event.isDown { slide(-1, 0) }
            else if event.isLeft { slide(0, 1) }
            else if event.isRight { slide(0, -1) }
        }
    }

    // MARK: 视图

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "hand.tap.fill", value: "\(moves) 步", tint: .gold)
            Spacer()
            Text("本机最少 \(bestText)")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.muted)
        }
    }

    private var bestText: String {
        store.best(.fifteen).map { "\($0) 步" } ?? "—"
    }

    private var boardView: some View {
        VStack(spacing: 6) {
            ForEach(0..<side, id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(0..<side, id: \.self) { c in
                        let value = tiles[safe: r * side + c] ?? 0
                        FifteenTile(value: value,
                                    cell: cell,
                                    correct: value != 0 && value == r * side + c + 1)
                    }
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: 0x15110D))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var solvedOverlay: some View {
        VStack(spacing: 8) {
            Text("排好了")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.gold)
            Text("一共 \(moves) 步")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
            SoftButton(title: "再打乱一次", icon: "shuffle", tint: .gold) { shuffle() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.ink.opacity(0.93))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.gold.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: 逻辑

    /// 把空格往某个方向挪：dr/dc 是空格移动的方向
    private func slide(_ dr: Int, _ dc: Int) {
        guard let empty = tiles.firstIndex(of: 0) else { return }
        let r = empty / side + dr
        let c = empty % side + dc
        guard r >= 0, r < side, c >= 0, c < side else { return }

        let target = r * side + c
        withAnimation(.easeOut(duration: 0.12)) {
            tiles.swapAt(empty, target)
            moves += 1
        }
        if tiles == solvedState {
            solved = true
            store.submit(.fifteen, value: moves)
            store.addCoins(max(15, 90 - moves / 2))
            message = "排好了，用了 \(moves) 步"
        }
    }

    private var solvedState: [Int] {
        Array(1..<(side * side)) + [0]
    }

    private func shuffle() {
        tiles = solvedState
        moves = 0
        solved = false
        message = "方向键推数字，排成 1 到 15"
        guard let empty = tiles.firstIndex(of: 0) else { return }
        var position = empty
        var last = -1
        for _ in 0..<260 {
            var options: [Int] = []
            let r = position / side
            let c = position % side
            if r > 0 { options.append(position - side) }
            if r < side - 1 { options.append(position + side) }
            if c > 0 { options.append(position - 1) }
            if c < side - 1 { options.append(position + 1) }
            options.removeAll { $0 == last }
            guard let pick = options.randomElement() else { continue }
            tiles.swapAt(position, pick)
            last = position
            position = pick
        }
        if tiles == solvedState { shuffle() }
    }
}

// MARK: - 单块数字

private struct FifteenTile: View {
    let value: Int
    let cell: CGFloat
    let correct: Bool

    var body: some View {
        ZStack {
            if value == 0 {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.02))
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: correct
                                         ? [Color.mint.opacity(0.85), Color.mint.opacity(0.55)]
                                         : [Color(hex: 0x2B2318), Color(hex: 0x1E1811)],
                                         startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(correct ? Color.mint.opacity(0.9) : Color.white.opacity(0.08),
                                  lineWidth: 1)
                Text("\(value)")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(correct ? Color(hex: 0x0E0B09) : Color.cream)
            }
        }
        .frame(width: cell, height: cell)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
