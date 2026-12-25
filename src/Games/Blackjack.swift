import SwiftUI

// MARK: - 牌

struct BJCard: Identifiable, Equatable {
    let id = UUID()
    let rank: Int      // 1 = A, 11...13 = J Q K
    let suit: Int      // 0 ♠ 1 ♥ 2 ♣ 3 ♦

    var rankLabel: String {
        switch rank {
        case 1: return "A"
        case 11: return "J"
        case 12: return "Q"
        case 13: return "K"
        default: return "\(rank)"
        }
    }

    var suitSymbol: String { ["♠", "♥", "♣", "♦"][suit] }
    var isRed: Bool { suit == 1 || suit == 3 }
    var point: Int { rank == 1 ? 11 : min(rank, 10) }
}

private func handValue(_ hand: [BJCard]) -> Int {
    var total = hand.reduce(0) { $0 + $1.point }
    var aces = hand.filter { $0.rank == 1 }.count
    while total > 21 && aces > 0 {
        total -= 10
        aces -= 1
    }
    return total
}

private enum BJPhase { case player, dealer, done }
private enum BJOutcome { case win, lose, push, blackjack, bust }

// MARK: - 21 点

struct BlackjackView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore

    @State private var deck: [BJCard] = []
    @State private var player: [BJCard] = []
    @State private var dealer: [BJCard] = []
    @State private var phase: BJPhase = .player
    @State private var outcome: BJOutcome? = nil
    @State private var dealerHidden = true
    @State private var message = "下注 10 筹码，开一局"
    @State private var roundID = UUID()

    private let bet = 10

    var body: some View {
        GameShell(game: .blackjack,
                  hint: "H 要牌 · S 停牌 · 空格 再来 · C 补筹码 · Esc 返回",
                  onBack: onBack,
                  onRestart: { newRound() }) {
            VStack(spacing: 0) {
                ZStack {
                    felt
                    VStack(spacing: 0) {
                        dealerArea
                        Spacer(minLength: 4)
                        centerBanner
                        Spacer(minLength: 4)
                        playerArea
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 6)

                controls
                    .padding(.horizontal, 16)
            }
        }
        .onAppear {
            if player.isEmpty { newRound() }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            switch event {
            case let e where e.isSpace || e.isReturn:
                if phase == .done { newRound() }
            case let e where e.chars.lowercased() == "h":
                hit()
            case let e where e.chars.lowercased() == "s":
                stand()
            case let e where e.isR:
                newRound()
            case let e where e.chars.lowercased() == "c":
                if phase == .done && store.chips < bet {
                    store.chips += 200
                    newRound()
                }
            default:
                break
            }
        }
    }

    private var felt: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x1C4034), Color(hex: 0x0E211C)],
                                     startPoint: .top, endPoint: .bottom))
            RadialGradient(colors: [Color.white.opacity(0.07), .clear],
                           center: .center, startRadius: 4, endRadius: 230)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.gold.opacity(0.18), lineWidth: 1)
        }
    }

    // MARK: 视图

    private var dealerArea: some View {
        VStack(spacing: 6) {
            handHeader(title: "庄家", en: "DEALER",
                       value: dealerHidden ? nil : handValue(dealer),
                       count: dealer.count)

            HStack(spacing: dealer.count > 3 ? -22 : 8) {
                ForEach(Array(dealer.enumerated()), id: \.element.id) { index, card in
                    if index == 1 && dealerHidden {
                        CardBack()
                            .transition(.asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity))
                    } else {
                        BJFaceCard(card: card)
                            .transition(.asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity))
                    }
                }
            }
            .frame(height: 104)
            .frame(maxWidth: .infinity)
        }
    }

    private var centerBanner: some View {
        ZStack {
            if let outcome {
                resultView(outcome)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else {
                VStack(spacing: 8) {
                    Text(message)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.cream.opacity(0.9))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 8) {
                        CountBadge(icon: "circle.hexagongrid.fill", value: "\(store.chips)", tint: .gold)
                        CountBadge(icon: "arrow.up.right", value: "底注 \(bet)", tint: .mint)
                    }
                }
            }
        }
        .frame(height: 104)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.18))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
        )
    }

    private var playerArea: some View {
        VStack(spacing: 6) {
            handHeader(title: "闲家", en: "PLAYER",
                       value: player.isEmpty ? nil : handValue(player),
                       count: player.count)
            HStack(spacing: player.count > 3 ? -22 : 8) {
                ForEach(player) { card in
                    BJFaceCard(card: card)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(height: 104)
            .frame(maxWidth: .infinity)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if phase == .player {
                SoftButton(title: "要牌", icon: "plus", tint: .mint, action: hit)
                SoftButton(title: "停牌", icon: "hand.raised.fill", tint: .gold, action: stand)
            } else if phase == .done {
                SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold, action: newRound)
            } else {
                Text("庄家行动中 …")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.muted)
                    .frame(height: 36)
            }

            Spacer()

            if store.chips < bet && phase == .done {
                SoftButton(title: "补 200 筹码", icon: "gift", tint: .rose, filled: false) {
                    store.chips += 200
                    newRound()
                }
            }
        }
        .frame(height: 44)
    }

    private func handHeader(title: String, en: String, value: Int?, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.cream.opacity(0.9))
            Text(en)
                .font(.system(size: 7.5, weight: .black, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(Color.cream.opacity(0.35))
            Spacer()
            if let value {
                Text("\(value)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(value > 21 ? Color.rose : Color.gold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.35)))
            }
        }
    }

    private func resultView(_ result: BJOutcome) -> some View {
        let data: (String, String, Color) = {
            switch result {
            case .win: return ("你赢了", "+20 筹码", .mint)
            case .blackjack: return ("BLACKJACK!", "+25 筹码", .gold)
            case .push: return ("平手", "退回 10 筹码", .cream)
            case .bust: return ("爆牌了", "−10 筹码", .rose)
            case .lose: return ("庄家赢", "−10 筹码", .rose)
            }
        }()

        return VStack(spacing: 3) {
            Text(data.0)
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundStyle(data.2)
            Text(data.1)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.cream.opacity(0.8))
            Text("按空格再来一局")
                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.cream.opacity(0.4))
                .padding(.top, 2)
        }
    }

    // MARK: 逻辑

    private func makeDeck() -> [BJCard] {
        var cards: [BJCard] = []
        for suit in 0..<4 {
            for rank in 1...13 {
                cards.append(BJCard(rank: rank, suit: suit))
            }
        }
        return cards.shuffled()
    }

    private func draw() -> BJCard {
        if deck.isEmpty { deck = makeDeck() }
        return deck.removeLast()
    }

    private func newRound() {
        roundID = UUID()
        guard store.chips >= bet else {
            phase = .done
            outcome = nil
            message = "筹码不够啦，补一点再来"
            return
        }
        store.chips -= bet
        deck = makeDeck()
        player = []
        dealer = []
        dealerHidden = true
        outcome = nil
        phase = .player
        message = "你的回合：要牌还是停牌？"

        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            player = [draw(), draw()]
            dealer = [draw(), draw()]
        }

        if handValue(player) == 21 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                dealerHidden = false
                settle(forceBlackjack: true)
            }
        }
    }

    private func hit() {
        guard phase == .player else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            player.append(draw())
        }
        let value = handValue(player)
        if value > 21 {
            message = "爆牌！"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                settle()
            }
        } else if value == 21 {
            stand()
        }
    }

    private func stand() {
        guard phase == .player else { return }
        phase = .dealer
        dealerHidden = false
        message = "庄家补牌 …"
        let token = roundID
        dealerStep(token: token)
    }

    private func dealerStep(token: UUID) {
        guard token == roundID else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard token == roundID, phase == .dealer else { return }
            if handValue(dealer) < 17 {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    dealer.append(draw())
                }
                dealerStep(token: token)
            } else {
                settle()
            }
        }
    }

    private func settle(forceBlackjack: Bool = false) {
        guard phase != .done else { return }
        phase = .done
        let p = handValue(player)
        let d = handValue(dealer)
        let natural = player.count == 2 && p == 21

        var result: BJOutcome
        if p > 21 {
            result = .bust
        } else if natural {
            result = .blackjack
        } else if d > 21 || p > d {
            result = .win
        } else if p == d {
            result = .push
        } else {
            result = .lose
        }

        switch result {
        case .blackjack:
            store.chips += 25
            store.addCoins(30)
        case .win:
            store.chips += 20
            store.addCoins(20)
        case .push:
            store.chips += 10
            store.addCoins(5)
        case .bust, .lose:
            store.addCoins(2)
        }

        store.submit(.blackjack, value: store.chips)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            outcome = result
        }
    }
}

// MARK: - 扑克牌绘制

struct BJFaceCard: View {
    let card: BJCard

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xFDF8ED), Color(hex: 0xEDE3D1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))

            VStack(alignment: .leading, spacing: -2) {
                HStack(spacing: 1) {
                    Text(card.rankLabel)
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                    Text(card.suitSymbol)
                        .font(.system(size: 10))
                }
                .foregroundStyle(card.isRed ? Color(hex: 0xC22E45) : Color(hex: 0x1C1A18))
                Text(card.suitSymbol)
                    .font(.system(size: 9))
                    .foregroundStyle(card.isRed ? Color(hex: 0xC22E45) : Color(hex: 0x1C1A18))
                Spacer(minLength: 0)
            }
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Text(card.suitSymbol)
                .font(.system(size: 26))
                .foregroundStyle((card.isRed ? Color(hex: 0xC22E45) : Color(hex: 0x1C1A18)).opacity(0.9))
                .offset(y: 8)
        }
        .frame(width: 68, height: 100)
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.black.opacity(0.15), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
    }
}

struct CardBack: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x6B1F2C), Color(hex: 0x3E0F18)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Canvas { ctx, size in
                var x: CGFloat = -size.height
                while x < size.width {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x + size.height, y: size.height))
                    ctx.stroke(p, with: .color(.gold.opacity(0.18)), lineWidth: 0.8)
                    x += 7
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color.gold.opacity(0.45), lineWidth: 1)
                .padding(4)

            Image(systemName: "suit.spade.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.gold.opacity(0.75))
        }
        .frame(width: 68, height: 100)
        .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
    }
}
