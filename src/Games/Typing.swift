import SwiftUI
import Combine

// MARK: - 下落打字

struct FallingWord: Identifiable {
    let id = UUID()
    let entry: WordEntry
    let lane: Int
    var y: CGFloat
    var vy: CGFloat
    var tint: Color
}

struct WordSpark: Identifiable {
    let id = UUID()
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var life: CGFloat
    var tint: Color
}

final class TypingEngine: ObservableObject {
    static let W: CGFloat = 424
    static let H: CGFloat = 516
    static let hud: CGFloat = 64
    static let bar: CGFloat = 46
    static let playTop = hud + 10
    static let playBottom: CGFloat = H - 12 - bar - 10
    static let lanes = 4
    static let wordBox: CGFloat = 24     // 一个词连字带框的大致高度

    @Published var words: [FallingWord] = []
    @Published var sparks: [WordSpark] = []
    @Published var buffer: String = ""
    @Published var lockedID: UUID?
    @Published var score = 0
    @Published var combo = 0
    @Published var bestCombo = 0
    @Published var lives = 5
    @Published var wave = 1
    @Published var kills = 0
    @Published var over = false
    @Published var errorFlash = 0          // 每打错一次 +1，驱动红闪
    @Published var errorTimer: Double = 0  // 红闪还剩多久
    @Published var shake: CGFloat = 0
    @Published var correctKeys = 0
    @Published var totalKeys = 0
    @Published var elapsed: Double = 0
    @Published var source: String = WordBank.shared.source

    /// 单词从哪条泳道来：4 条道中心
    static func laneX(_ lane: Int) -> CGFloat {
        let pad: CGFloat = 18
        let laneW = (W - pad * 2) / CGFloat(lanes)
        return pad + laneW * (CGFloat(lane) + 0.5)
    }

    static let tints: [Color] = [.gold, .mint, .violet, .rose]

    private var spawnTimer: Double = 0.6
    private var shakeTimer: Double = 0

    init() { reset() }

    // MARK: 开局

    func reset() {
        words = []
        sparks = []
        buffer = ""
        lockedID = nil
        score = 0
        combo = 0
        bestCombo = 0
        lives = 5
        wave = 1
        kills = 0
        over = false
        errorFlash = 0
        shake = 0
        correctKeys = 0
        totalKeys = 0
        elapsed = 0
        shakeTimer = 0
        errorTimer = 0
        spawnTimer = 0.6
        source = WordBank.shared.source

        // 开场先铺 4 个词，沿场地均匀错开，别一上来就贴底
        let picks = WordBank.shared.randomWords(Self.lanes)
        for (i, entry) in picks.enumerated() {
            words.append(FallingWord(entry: entry,
                                     lane: i,
                                     y: Self.playTop + 8 + CGFloat(i) * ((Self.playBottom - Self.playTop) * 0.15),
                                     vy: speed(),
                                     tint: Self.tints[i % Self.tints.count]))
        }
    }

    private var gap: Double { max(0.55, 1.3 - Double(wave) * 0.06) }
    private func speed() -> CGFloat {
        CGFloat(30 + Double(wave) * 6) + CGFloat.random(in: -4...8)
    }

    private var hitY: CGFloat { Self.playBottom }

    // MARK: 每帧

    func tick(_ dt: Double) {
        guard !over else { return }
        elapsed += dt
        if errorTimer > 0 { errorTimer -= dt }
        if shakeTimer > 0 {
            shakeTimer -= dt
            shake = shakeTimer > 0 ? sin(CGFloat(elapsed) * 90) * 5 * CGFloat(min(1, shakeTimer / 0.16)) : 0
        }

        for i in words.indices {
            words[i].y += words[i].vy * CGFloat(dt)
        }

        // 越线扣命
        var lost: [UUID] = []
        for w in words where w.y + Self.wordBox > hitY {
            lost.append(w.id)
        }
        if !lost.isEmpty {
            words.removeAll { lost.contains($0.id) }
            lives -= lost.count
            combo = 0
            if let l = lockedID, lost.contains(l) { lockedID = nil; buffer = "" }
            errorFlash += 1
            errorTimer = 0.3
            shakeTimer = 0.18
            if lives <= 0 { lives = 0; over = true }
        }

        // 生成
        spawnTimer -= dt
        if spawnTimer <= 0, words.count < 6 {
            spawnTimer = gap
            let freeLane = (0..<Self.lanes).filter { lane in
                !words.contains { $0.lane == lane && $0.y < Self.playTop + 46 }
            }
            if let lane = freeLane.randomElement(),
               let entry = WordBank.shared.words.randomElement() {
                words.append(FallingWord(entry: entry,
                                         lane: lane,
                                         y: Self.playTop - 18,
                                         vy: speed(),
                                         tint: Self.tints[Int.random(in: 0..<Self.tints.count)]))
            }
        }

        // 粒子
        for i in sparks.indices {
            sparks[i].x += sparks[i].vx * CGFloat(dt)
            sparks[i].y += sparks[i].vy * CGFloat(dt)
            sparks[i].vy += 260 * CGFloat(dt)
            sparks[i].life -= CGFloat(dt) * 1.8
        }
        sparks.removeAll { $0.life <= 0 }
    }

    // MARK: 敲键

    func type(_ characters: String) {
        guard !over else { return }
        for ch in characters.lowercased() where ch.isLetter {
            totalKeys += 1
            buffer.append(ch)

            let candidates = words.filter { $0.entry.text.hasPrefix(buffer) }
            if candidates.isEmpty {
                // 打错：只断连击，不掉命
                combo = 0
                errorFlash += 1
                errorTimer = 0.22
                shakeTimer = 0.16
                buffer = ""
                lockedID = nil
                continue
            }

            correctKeys += 1

            // 保持已锁定的那只（只要还匹配），否则选最靠下的
            if let id = lockedID, let cur = candidates.first(where: { $0.id == id }) {
                lockedID = id
                if buffer == cur.entry.text { kill(cur) }
            } else if let next = candidates.max(by: { $0.y < $1.y }) {
                lockedID = next.id
                if buffer == next.entry.text { kill(next) }
            }
        }
    }

    func backspace() {
        guard !over, !buffer.isEmpty else { return }
        buffer.removeLast()
        if buffer.isEmpty {
            lockedID = nil
        } else if let id = lockedID,
                  let w = words.first(where: { $0.id == id }),
                  w.entry.text.hasPrefix(buffer) {
            // 还在这只词上，保持锁定
        } else {
            lockedID = words.filter { $0.entry.text.hasPrefix(buffer) }
                .max(by: { $0.y < $1.y })?.id
        }
    }

    private func kill(_ word: FallingWord) {
        let bonus = 1 + min(2.4, Double(combo) * 0.12)
        score += Int(Double(word.entry.text.count * 16 + 20) * bonus)
        combo += 1
        bestCombo = max(bestCombo, combo)
        kills += 1
        wave = 1 + kills / 8

        let cx = Self.laneX(word.lane)
        let cy = word.y + 10
        for _ in 0..<12 {
            sparks.append(WordSpark(x: cx + CGFloat.random(in: -14...14),
                                    y: cy + CGFloat.random(in: -8...8),
                                    vx: CGFloat.random(in: -110...110),
                                    vy: CGFloat.random(in: -160...(-30)),
                                    life: 1,
                                    tint: word.tint))
        }

        words.removeAll { $0.id == word.id }
        buffer = ""
        lockedID = nil
    }

    // MARK: 读数

    var wpm: Int {
        guard elapsed > 1 else { return 0 }
        return Int(Double(correctKeys) / 5.0 / (elapsed / 60.0))
    }

    var accuracy: Int {
        guard totalKeys > 0 else { return 100 }
        return Int(Double(correctKeys) / Double(totalKeys) * 100)
    }

    var lockedWord: FallingWord? {
        guard let id = lockedID else { return nil }
        return words.first { $0.id == id }
    }

    /// 底部输入条：已敲前缀（金）+ 剩余（暗）
    var typedPrefix: String { buffer }
    var restLetters: String {
        guard let w = lockedWord else { return "" }
        return String(w.entry.text.dropFirst(buffer.count)).uppercased()
    }
}

// MARK: - 界面

struct TypingView: View {
    var onBack: () -> Void

    @EnvironmentObject private var store: AppStore
    @StateObject private var engine = TypingEngine()
    @ObservedObject private var bank = WordBank.shared

    @State private var demoAcc: Double = 0
    private let demo = CommandLine.arguments.contains("--demo")
    private let ticker = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GameShell(game: .typing,
                  hint: "敲字母自动锁定击落 · ⌫ 清空 · 拖入 txt/md 换词表 · Esc 返回",
                  onBack: onBack,
                  onRestart: { engine.reset(); engine.source = bank.source }) {
            ZStack(alignment: .bottomTrailing) {
                TypingStage(engine: engine)
                    .frame(width: TypingEngine.W, height: TypingEngine.H)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        handleDrop(providers)
                    }

                // 换词表：贴着输入条右上角，鼠标点得到，键盘也不冲突
                Button(action: openPanel) {
                    HStack(spacing: 3) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 8, weight: .bold))
                        Text("换词表")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(Color.muted.opacity(0.85))
                    .padding(.horizontal, 7)
                    .frame(height: 19)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 20)
                .padding(.bottom, 21)

                if engine.over { overCard }
            }
        }
        .onReceive(ticker) { _ in
            engine.tick(1.0 / 60.0)
            if demo { demoTick(1.0 / 60.0) }
        }
        .onReceive(KeyRouter.shared.$event.compactMap { $0 }) { event in
            if engine.over {
                if event.isReturn { engine.reset() }
                return
            }
            if event.isDelete { engine.backspace(); return }
            guard !event.chars.isEmpty else { return }
            engine.type(event.chars)
        }
        .onDisappear { store.submit(.typing, value: engine.score) }
    }

    /// 只在 --demo 下用：自动把最靠下的词敲掉，方便截图验收
    private func demoTick(_ dt: Double) {
        demoAcc += dt
        guard demoAcc > 0.09 else { return }
        demoAcc = 0
        guard let word = engine.lockedWord ?? engine.words.max(by: { $0.y < $1.y }) else { return }
        let chars = Array(word.entry.text)
        let index = engine.buffer.count
        guard index < chars.count else { return }
        engine.type(String(chars[index]))
    }

    // MARK: 换词表

    private func openPanel() {
        WordImportUI.pick { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let n):
                    engine.reset()
                    engine.source = "自定义 · \(n) 词"
                    Toast.show("词表已更新 · \(n) 个单词")
                case .failure(let err):
                    Toast.show(err.message, tint: .rose)
                }
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async {
                let result = bank.importFile(at: url)
                switch result {
                case .success(let n):
                    engine.reset()
                    engine.source = "\(url.lastPathComponent) · \(n) 词"
                    Toast.show("词表已更新 · \(n) 个单词")
                case .failure(let err):
                    Toast.show(err.message, tint: .rose)
                }
            }
        }
        return true
    }

    private var overCard: some View {
        VStack(spacing: 8) {
            Text("打完了")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.cream)
            Text("得分 \(engine.score) · 第 \(engine.wave) 波 · 击落 \(engine.kills) 个")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.gold)
            SoftButton(title: "再来一局", icon: "arrow.clockwise", tint: .gold) { engine.reset() }
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .glassCard(radius: 16, tint: .gold, strength: 0.55)
    }
}

// MARK: - 画布

struct TypingStage: View {
    @ObservedObject var engine: TypingEngine

    var body: some View {
        Canvas { ctx, size in
            drawBackground(&ctx, size)
            drawWords(&ctx)
            drawSparks(&ctx)
            drawHUD(&ctx, size)
            drawBar(&ctx, size)
        }
        .background(Color(hex: 0x0B0908))
    }

    // MARK: 工具

    private func draw(_ ctx: inout GraphicsContext, _ text: String,
                      size: CGFloat, color: Color, at point: CGPoint) {
        let t = Text(text)
            .font(.system(size: size,
                          weight: size >= 17 ? .heavy : (size >= 12 ? .semibold : .medium),
                          design: .rounded))
            .foregroundColor(color)
        ctx.draw(t, at: point, anchor: .topLeading)
    }

    private func measure(_ text: String, size: CGFloat) -> CGSize {
        let font = NSFont.systemFont(ofSize: size, weight: size >= 17 ? .heavy : .semibold)
        return (text as NSString).size(withAttributes: [.font: font])
    }

    // MARK: 背景

    private func drawBackground(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(Path(rect), with: .linearGradient(
            Gradient(colors: [Color(hex: 0x151211), Color(hex: 0x0A100E), Color(hex: 0x080A09)]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: size.width, y: size.height)))

        var grid = Path()
        var y = TypingEngine.playTop
        while y < TypingEngine.playBottom {
            grid.move(to: CGPoint(x: 14, y: y))
            grid.addLine(to: CGPoint(x: size.width - 14, y: y))
            y += 34
        }
        ctx.stroke(grid, with: .color(.white.opacity(0.035)), lineWidth: 1)

        var lanes = Path()
        let pad: CGFloat = 18
        let laneW = (TypingEngine.W - pad * 2) / CGFloat(TypingEngine.lanes)
        for i in 1..<TypingEngine.lanes {
            let x = pad + laneW * CGFloat(i)
            lanes.move(to: CGPoint(x: x, y: TypingEngine.playTop))
            lanes.addLine(to: CGPoint(x: x, y: TypingEngine.playBottom))
        }
        ctx.stroke(lanes, with: .color(.white.opacity(0.05)), lineWidth: 1)

        var danger = Path()
        danger.move(to: CGPoint(x: 12, y: TypingEngine.playBottom))
        danger.addLine(to: CGPoint(x: size.width - 12, y: TypingEngine.playBottom))
        ctx.stroke(danger,
                   with: .color(Color.rose.opacity(engine.lives <= 2 ? 0.8 : 0.38)),
                   style: StrokeStyle(lineWidth: 1.2, dash: [5, 5]))

        let glow = CGRect(x: 0, y: TypingEngine.playBottom - 46, width: size.width, height: 46)
        ctx.fill(Path(glow), with: .linearGradient(
            Gradient(colors: [.clear, Color.rose.opacity(0.13)]),
            startPoint: CGPoint(x: 0, y: glow.minY),
            endPoint: CGPoint(x: 0, y: glow.maxY)))
    }

    // MARK: 单词

    private func drawWords(_ ctx: inout GraphicsContext) {
        ctx.drawLayer { layer in
            let top = TypingEngine.playTop - 6
            let clipRect = CGRect(x: 0, y: top,
                                  width: TypingEngine.W,
                                  height: TypingEngine.playBottom - top + 14)
            layer.clip(to: Path(clipRect))

            for word in engine.words {
                let x = TypingEngine.laneX(word.lane) + engine.shake
                let isLocked = word.id == engine.lockedID
                let text = word.entry.text
                let laneW = (TypingEngine.W - 36) / CGFloat(TypingEngine.lanes)
                let base: CGFloat = isLocked ? 17 : 15.5
                let natural = measure(text, size: base).width
                let size = natural > laneW - 8 ? max(11, base * (laneW - 8) / natural) : base

                if isLocked {
                    let bg = CGRect(x: x - laneW / 2 + 3, y: word.y - 8,
                                    width: laneW - 6, height: 40)
                    layer.fill(Path(roundedRect: bg, cornerRadius: 10),
                               with: .color(word.tint.opacity(0.16)))
                }

                let typedCount = isLocked ? min(engine.buffer.count, text.count) : 0
                let head = String(text.prefix(typedCount))
                let tail = String(text.dropFirst(typedCount))
                let full = measure(text, size: size)
                let headW = typedCount > 0 ? measure(head, size: size).width : 0
                let startX = x - full.width / 2

                if typedCount > 0 {
                    draw(&layer, head, size: size, color: .gold,
                         at: CGPoint(x: startX, y: word.y))
                }
                draw(&layer, tail, size: size,
                     color: isLocked ? .cream : Color(hex: 0xEDE6DA),
                     at: CGPoint(x: startX + headW, y: word.y))

                if word.entry.hasMeaning {
                    let mSize: CGFloat = 9
                    let m = measure(word.entry.meaning, size: mSize)
                    draw(&layer, word.entry.meaning, size: mSize,
                         color: isLocked ? word.tint.opacity(0.95) : Color(hex: 0x8C8175),
                         at: CGPoint(x: x - m.width / 2, y: word.y + size + 2))
                }
            }
        }
    }

    private func drawSparks(_ ctx: inout GraphicsContext) {
        for s in engine.sparks {
            let r = 2.6 * max(0, s.life)
            let rect = CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: rect),
                     with: .color(s.tint.opacity(Double(max(0, s.life)))))
        }
    }

    // MARK: HUD

    private func drawHUD(_ ctx: inout GraphicsContext, _ size: CGSize) {
        ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: TypingEngine.hud)),
                 with: .color(.black.opacity(0.34)))
        var line = Path()
        line.move(to: CGPoint(x: 0, y: TypingEngine.hud))
        line.addLine(to: CGPoint(x: size.width, y: TypingEngine.hud))
        ctx.stroke(line, with: .color(.white.opacity(0.07)), lineWidth: 1)

        // 第一行：红心 / 波次
        for i in 0..<5 {
            let alive = i < engine.lives
            draw(&ctx, alive ? "♥" : "♡", size: 13,
                 color: alive ? .rose : Color.white.opacity(0.20),
                 at: CGPoint(x: 16 + CGFloat(i) * 14, y: 8))
        }
        let waveText = "第 \(engine.wave) 波"
        let wSize = measure(waveText, size: 10)
        let pill = CGRect(x: size.width - 18 - wSize.width - 20, y: 6,
                          width: wSize.width + 20, height: 21)
        ctx.fill(Path(roundedRect: pill, cornerRadius: 10.5),
                 with: .color(Color.mint.opacity(0.14)))
        ctx.stroke(Path(roundedRect: pill, cornerRadius: 10.5),
                   with: .color(Color.mint.opacity(0.36)), lineWidth: 1)
        draw(&ctx, waveText, size: 10, color: .mint,
             at: CGPoint(x: pill.minX + 10, y: pill.minY + 4))

        // 第二行：分数 + 连击
        let scoreText = "\(engine.score)"
        draw(&ctx, scoreText, size: 20, color: .cream, at: CGPoint(x: 16, y: 24))
        let scoreW = measure(scoreText, size: 20).width
        draw(&ctx, "分", size: 9, color: .muted,
             at: CGPoint(x: 17 + scoreW, y: 34))

        if engine.combo > 1 {
            let comboText = "连击 ×\(engine.combo)"
            let cRect = CGRect(x: 20 + scoreW + 16, y: 26, width: measure(comboText, size: 9.5).width + 16, height: 18)
            ctx.fill(Path(roundedRect: cRect, cornerRadius: 9),
                     with: .color(Color.gold.opacity(0.16)))
            draw(&ctx, comboText, size: 9.5, color: .gold,
                 at: CGPoint(x: cRect.minX + 8, y: cRect.minY + 4))
        }

        // 第三行：词表来源 / 速度与准确率
        let src = engine.source
        let sW = measure(src, size: 8.5)
        if sW.width < size.width - 190 {
            draw(&ctx, src, size: 8.5, color: Color.muted.opacity(0.72),
                 at: CGPoint(x: 16, y: 48))
        }
        let stat = "\(engine.wpm) WPM   \(engine.accuracy)%"
        let stW = measure(stat, size: 9)
        draw(&ctx, stat, size: 9, color: Color.muted.opacity(0.9),
             at: CGPoint(x: size.width - 18 - stW.width, y: 48))
    }

    // MARK: 输入条

    private func drawBar(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let barH = TypingEngine.bar
        let rect = CGRect(x: 10, y: size.height - barH - 10,
                          width: size.width - 20, height: barH)
        ctx.fill(Path(roundedRect: rect, cornerRadius: 12),
                 with: .color(.white.opacity(0.055)))
        let edge: Color = engine.errorTimer > 0
            ? Color.rose.opacity(0.85)
            : Color.white.opacity(0.10)
        ctx.stroke(Path(roundedRect: rect, cornerRadius: 12),
                   with: .color(edge), lineWidth: 1.2)

        if engine.buffer.isEmpty {
            draw(&ctx, "敲字母击落单词…", size: 12, color: Color.muted.opacity(0.72),
                 at: CGPoint(x: rect.minX + 14, y: rect.minY + 15))
        } else {
            let pre = engine.buffer.uppercased()
            let rest = engine.restLetters
            let preW = measure(pre, size: 13)
            draw(&ctx, pre, size: 13, color: .gold,
                 at: CGPoint(x: rect.minX + 14, y: rect.minY + 14))
            draw(&ctx, rest, size: 13, color: Color.cream.opacity(0.42),
                 at: CGPoint(x: rect.minX + 14 + preW.width + 1, y: rect.minY + 14))
        }

        let tail = engine.lockedWord?.entry.meaning ?? ""
        if !tail.isEmpty {
            let tW = measure(tail, size: 10)
            draw(&ctx, tail, size: 10, color: Color.mint.opacity(0.9),
                 at: CGPoint(x: rect.maxX - 96 - tW.width, y: rect.minY + 17))
        }
    }
}
