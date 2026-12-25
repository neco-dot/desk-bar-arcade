import SwiftUI

struct MemoryCardItem: Identifiable, Equatable {
    let id: Int
    let symbol: String
    var faceUp: Bool = false
    var matched: Bool = false
}

struct MemoryView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    @State private var cards: [MemoryCardItem] = []
    @State private var firstPick: Int?
    @State private var moves = 0
    @State private var locked = false
    @State private var won = false
    @State private var appeared = false
    @State private var cursor = 0

    private let symbols = ["🍸", "🎲", "🎰", "🍒", "🍋", "🪙", "👑", "♠️"]
    private let columns = Array(repeating: GridItem(.fixed(99), spacing: 9), count: 4)

    private var matchedCount: Int {
        cards.filter { $0.matched }.count / 2
    }

    var body: some View {
        GameShell(game: .memory,
                  hint: "方向键移动 · 空格 / ↵ 翻牌 · R 重开",
                  onBack: onBack,
                  onRestart: { newGame() }) {
            ZStack {
                VStack(spacing: 14) {
                    statusBar
                    Spacer(minLength: 0)
                    grid
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                if won { winOverlay }
            }
        }
        .onAppear {
            if cards.isEmpty { newGame() }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            guard !won, !cards.isEmpty else { return }
            if event.isLeft {
                cursor = cursor % 4 == 0 ? cursor + 3 : cursor - 1
            } else if event.isRight {
                cursor = cursor % 4 == 3 ? cursor - 3 : cursor + 1
            } else if event.isUp {
                cursor = (cursor - 4 + 16) % 16
            } else if event.isDown {
                cursor = (cursor + 4) % 16
            } else if event.isReturn || event.isSpace {
                flip(cursor)
            } else if event.isR {
                newGame()
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "hand.tap.fill", value: "\(moves) 步", tint: .gold)
            CountBadge(icon: "square.grid.2x2.fill", value: "\(matchedCount)/8", tint: .mint)
            Spacer()
            Text(won ? "全部配对完成" : "翻开两张相同的牌")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.muted)
        }
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 9) {
            ForEach(cards.indices, id: \.self) { index in
                MemoryCardFace(card: cards[index], focused: cursor == index)
                    .onTapGesture { flip(index) }
                    .rotation3DEffect(.degrees(cards[index].faceUp ? 0 : 180),
                                      axis: (x: 0, y: 1, z: 0))
                    .animation(.spring(response: 0.36, dampingFraction: 0.78), value: cards[index].faceUp)
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(appeared ? 1 : 0.9)
                    .animation(.easeOut(duration: 0.25).delay(Double(index) * 0.012), value: appeared)
            }
        }
    }

    private var winOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 10) {
                Text("清 台")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(Color.gold)
                Text("\(moves) 步完成 · 8 对全部配对")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.cream.opacity(0.85))
                SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) {
                    newGame()
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(hex: 0x1C1712).opacity(0.98))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.gold.opacity(0.35), lineWidth: 1)
                    )
            )
            .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
        }
        .transition(.opacity)
    }

    // MARK: 逻辑

    private func newGame() {
        var pool: [String] = []
        for symbol in symbols { pool.append(symbol); pool.append(symbol) }
        pool.shuffle()
        firstPick = nil
        moves = 0
        locked = false
        appeared = false
        cursor = 0
        withAnimation(.easeOut(duration: 0.2)) { won = false }
        cards = pool.enumerated().map { MemoryCardItem(id: $0.offset, symbol: $0.element) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            appeared = true
        }
    }

    private func flip(_ index: Int) {
        guard !locked, !won, !cards[index].faceUp, !cards[index].matched, index < cards.count else { return }

        withAnimation { cards[index].faceUp = true }

        guard let first = firstPick else {
            firstPick = index
            return
        }

        moves += 1
        if cards[first].symbol == cards[index].symbol {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                withAnimation(.easeOut(duration: 0.2)) {
                    cards[first].matched = true
                    cards[index].matched = true
                }
                firstPick = nil
                if cards.allSatisfy({ $0.matched }) {
                    finish()
                }
            }
        } else {
            locked = true
            let f = first
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                withAnimation(.easeOut(duration: 0.2)) {
                    cards[f].faceUp = false
                    cards[index].faceUp = false
                }
                firstPick = nil
                locked = false
            }
        }
    }

    private func finish() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { won = true }
        store.submit(.memory, value: moves)
        store.addCoins(max(5, 60 - moves * 3))
    }
}

// MARK: - 牌面

struct MemoryCardFace: View {
    let card: MemoryCardItem
    var focused: Bool = false

    var body: some View {
        ZStack {
            if card.faceUp {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xFCF6E8), Color(hex: 0xEDE1CB)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(card.symbol)
                    .font(.system(size: 36))
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x421F29), Color(hex: 0x241016)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Canvas { ctx, size in
                    let step: CGFloat = 11
                    var start: CGFloat = -size.height
                    while start < size.width {
                        var a = Path()
                        a.move(to: CGPoint(x: start, y: 0))
                        a.addLine(to: CGPoint(x: start + size.height, y: size.height))
                        ctx.stroke(a, with: .color(.gold.opacity(0.10)), lineWidth: 0.7)
                        var b = Path()
                        b.move(to: CGPoint(x: start + size.height, y: 0))
                        b.addLine(to: CGPoint(x: start, y: size.height))
                        ctx.stroke(b, with: .color(.gold.opacity(0.10)), lineWidth: 0.7)
                        start += step
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.gold.opacity(0.3), lineWidth: 1)
                    .padding(5)
                Circle()
                    .strokeBorder(Color.gold.opacity(0.35), lineWidth: 1)
                    .frame(width: 34, height: 34)
                Image(systemName: "suit.spade.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.gold.opacity(0.8))
            }
        }
        .frame(width: 99, height: 99)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(card.matched ? Color.mint.opacity(0.75)
                              : (focused ? Color.gold.opacity(0.9) : Color.white.opacity(0.06)),
                              lineWidth: card.matched ? 1.6 : (focused ? 2 : 1))
        )
        .opacity(card.matched ? 0.62 : 1)
        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }
}
