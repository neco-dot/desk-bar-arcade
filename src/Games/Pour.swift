import SwiftUI
import Combine

// MARK: - 调酒接单（打字）

struct PourOrder: Identifiable {
    let id = UUID()
    let en: String
    let cn: String
    let tint: Color
}

enum PourMenu {
    static let all: [PourOrder] = [
        PourOrder(en: "MOJITO", cn: "莫吉托", tint: .mint),
        PourOrder(en: "NEGRONI", cn: "内格罗尼", tint: .rose),
        PourOrder(en: "MARTINI", cn: "马天尼", tint: .gold),
        PourOrder(en: "SOUR", cn: "酸酒", tint: .violet),
        PourOrder(en: "HIGHBALL", cn: "嗨棒", tint: .mint),
        PourOrder(en: "SPRITZ", cn: "气泡酒", tint: .gold),
        PourOrder(en: "DAIQUIRI", cn: "得其利", tint: .violet),
        PourOrder(en: "PALOMA", cn: "帕洛玛", tint: .rose),
        PourOrder(en: "MIMOSA", cn: "含羞草", tint: .gold),
        PourOrder(en: "GIMLET", cn: "吉姆雷特", tint: .mint),
        PourOrder(en: "SIDECAR", cn: "边车", tint: .rose),
        PourOrder(en: "SANGRIA", cn: "桑格利亚", tint: .violet),
        PourOrder(en: "BELLINI", cn: "贝里尼", tint: .gold),
        PourOrder(en: "WHISKY", cn: "威士忌", tint: .mint),
        PourOrder(en: "CAIPIRINHA", cn: "卡琵莉亚", tint: .rose),
        PourOrder(en: "COSMOPOLITAN", cn: "大都会", tint: .violet)
    ]
}

final class PourEngine: ObservableObject {
    static let duration: Double = 60

    @Published var queue: [PourOrder] = []
    @Published var typed: String = ""
    @Published var score = 0
    @Published var combo = 0
    @Published var bestCombo = 0
    @Published var served = 0
    @Published var timeLeft = PourEngine.duration
    @Published var over = false
    @Published var lastError = false
    @Published var flash = 0

    private var bag: [PourOrder] = []
    private var timer: Timer?

    init() { start() }

    deinit { timer?.invalidate() }

    func start() {
        bag = PourMenu.all.shuffled()
        queue = []
        for _ in 0..<3 { pull() }
        typed = ""
        score = 0
        combo = 0
        bestCombo = 0
        served = 0
        timeLeft = Self.duration
        over = false
        lastError = false
        flash = 0

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, !self.over else { return }
            self.timeLeft = max(0, self.timeLeft - 0.1)
            if self.timeLeft <= 0 { self.over = true; self.timer?.invalidate() }
        }
    }

    private func pull() {
        if bag.isEmpty { bag = PourMenu.all.shuffled() }
        queue.append(bag.removeLast())
    }

    var current: PourOrder? { queue.first }

    /// 敲一个字母：对就前进，错就扣连击
    func type(_ character: Character) {
        guard !over, let order = current else { return }
        let upper = Character(String(character).uppercased())
        guard upper.isLetter else { return }

        let expected = Array(order.en)
        if typed.count < expected.count, upper == expected[typed.count] {
            typed.append(upper)
            if typed.count == expected.count { complete(order) }
        } else {
            combo = 0
            lastError = true
            flash += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.lastError = false
            }
        }
    }

    func backspace() {
        guard !typed.isEmpty else { return }
        typed.removeLast()
    }

    private func complete(_ order: PourOrder) {
        served += 1
        combo += 1
        bestCombo = max(bestCombo, combo)
        score += order.en.count * 10 + combo * 5
        typed = ""
        queue.removeFirst()
        pull()
        flash += 1
    }
}

// MARK: - 界面

struct PourView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore
    @StateObject private var engine = PourEngine()

    var body: some View {
        GameShell(game: .pour,
                  hint: "照着配方敲字母 · ⌫ 删一个 · R 重新开张",
                  onBack: onBack,
                  onRestart: { engine.start() }) {
            ZStack {
                VStack(spacing: 12) {
                    topBar
                        .padding(.horizontal, 14)

                    if let order = engine.current {
                        currentOrder(order)
                            .padding(.horizontal, 16)
                    }

                    upcoming
                        .padding(.horizontal, 16)

                    Spacer(minLength: 0)

                    Text("连击 \(engine.combo)　最多 \(engine.bestCombo)　已出 \(engine.served) 杯")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.muted)
                        .padding(.bottom, 10)
                }
                .padding(.top, 10)

                if engine.over { overCard }
            }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if event.isR { engine.start(); return }
            if event.isDelete { engine.backspace(); return }
            guard !event.chars.isEmpty else { return }
            for ch in event.chars { engine.type(ch) }
        }
        .onDisappear { store.submit(.pour, value: engine.score) }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            CountBadge(icon: "star.fill", value: "\(engine.score)", tint: .gold)
            CountBadge(icon: "wineglass.fill", value: "\(engine.served)", tint: .mint)
            Spacer()
            CountBadge(icon: "timer", value: String(format: "%.0fs", engine.timeLeft),
                       tint: engine.timeLeft < 10 ? .rose : .violet)
        }
    }

    private func currentOrder(_ order: PourOrder) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text(order.cn)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(order.tint)
                Text("·")
                    .foregroundStyle(Color.muted)
                Text("第 \(engine.served + 1) 杯")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.muted)
                Spacer()
            }

            // 逐字母高亮：敲过的变成金色并下沉一点
            HStack(spacing: 3) {
                let letters = Array(order.en)
                ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                    let typed = index < engine.typed.count
                    let isNext = index == engine.typed.count
                    Text(String(letter))
                        .font(.system(size: 26, weight: .black, design: .rounded))
                        .foregroundStyle(typed ? Color.gold
                                         : (isNext ? Color.cream : Color.cream.opacity(0.42)))
                        .frame(minWidth: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isNext ? Color.gold.opacity(0.20) : .clear)
                                .padding(.vertical, -2)
                        )
                        .offset(y: typed ? 2 : 0)
                }
                Spacer(minLength: 0)
            }

            ProgressView(value: Double(engine.typed.count), total: Double(max(1, order.en.count)))
                .progressViewStyle(.linear)
                .tint(order.tint)
        }
        .padding(14)
        .glassCard(radius: 16, tint: order.tint, strength: 0.5)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(engine.lastError ? Color.rose.opacity(0.9) : .clear, lineWidth: 2)
        )
        .scaleEffect(x: 1, y: 1)
        .animation(.easeOut(duration: 0.12), value: engine.typed)
        .animation(.easeOut(duration: 0.12), value: engine.lastError)
    }

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "排 队 中")
            ForEach(engine.queue.dropFirst().prefix(2)) { order in
                HStack(spacing: 8) {
                    Circle().fill(order.tint).frame(width: 6, height: 6)
                    Text(order.en)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.cream.opacity(0.85))
                    Text(order.cn)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.muted)
                    Spacer()
                    Text("\(order.en.count) 键")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.muted.opacity(0.7))
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .glassCard(radius: 10, tint: order.tint, strength: 0.42, shadow: false)
            }
        }
    }

    private var overCard: some View {
        VStack(spacing: 8) {
            Text("打烊了")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("出了一共 \(engine.served) 杯 · 得分 \(engine.score)")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.gold)
            SoftButton(title: "再开一轮", icon: "arrow.clockwise", tint: .gold) { engine.start() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .glassCard(radius: 16, tint: .gold, strength: 0.55)
    }
}
