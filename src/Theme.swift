import SwiftUI

// MARK: - 配色

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: alpha)
    }

    static let ink = Color(hex: 0x0E0B09)
    static let panel = Color(hex: 0x1A1613)
    static let panelHi = Color(hex: 0x241D17)
    static let hairline = Color.white.opacity(0.075)
    static let gold = Color(hex: 0xF2B451)
    static let goldDeep = Color(hex: 0xC97E2A)
    static let rose = Color(hex: 0xFF6478)
    static let mint = Color(hex: 0x45D6A5)
    static let violet = Color(hex: 0x9C8CFF)
    static let cream = Color(hex: 0xF6EFE3)
    static let muted = Color(hex: 0xA99B8A)
    static let felt = Color(hex: 0x15322A)
}

// MARK: - 背景

/// 整块面板不再画任何底色：桌面本来是透明的，视觉全靠下面一张张玻璃卡片
struct AppBackground: View {
    var body: some View { Color.clear }
}

/// 卡片级"液态玻璃"：每个卡片自己采样桌面（behind-window 混合），
/// 所以面板没有外框、没有整体圆角，只有一片片浮在壁纸上的玻璃
struct GlassBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark)
        v.isEmphasized = false
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        if v.material != material { v.material = material }
    }
}


enum DragLog {
    static func add(_ what: String) {
        guard ProcessInfo.processInfo.environment["DBAR_DEBUG"] != nil else { return }
        let line = "\(what) \(Date().timeIntervalSince1970) \(NSEvent.mouseLocation)\n"
        let url = URL(fileURLWithPath: "/tmp/dbar_drag.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

// MARK: - 原生拖动把手

/// 面板拖动的公用逻辑：只改窗口原点，不触发 SwiftUI 重新布局，所以跟手
enum PanelDrag {
    static func clamp(_ point: CGPoint, for window: NSWindow) -> CGPoint {
        guard let screen = window.screen ?? NSScreen.main else { return point }
        let vis = screen.visibleFrame
        let size = window.frame.size
        return CGPoint(x: min(max(point.x, vis.minX), max(vis.minX, vis.maxX - size.width)),
                       y: min(max(point.y, vis.minY), max(vis.minY, vis.maxY - size.height)))
    }
}

/// 自己跟踪 mouseDown/Dragged/Up 搬窗口。
/// 位移用事件坐标换算到屏幕再累加（不依赖 NSEvent.mouseLocation：它有时不刷新，
/// 表现为"按下不动、拖不走"）；也不用 performDrag —— 无边框非激活面板上它常常没反应。
final class DragHandleNSView: NSView {
    private var lastScreen = CGPoint.zero
    private var tracking = false

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window, window.isVisible else { return }
        tracking = true
        lastScreen = window.convertPoint(toScreen: event.locationInWindow)
        DragLog.add("down")
    }

    override func mouseDragged(with event: NSEvent) {
        guard tracking, let window else { return }
        let now = window.convertPoint(toScreen: event.locationInWindow)
        let dx = now.x - lastScreen.x
        let dy = now.y - lastScreen.y
        lastScreen = now
        guard abs(dx) + abs(dy) > 0.01 else { return }
        let origin = window.frame.origin
        window.setFrameOrigin(PanelDrag.clamp(CGPoint(x: origin.x + dx, y: origin.y + dy), for: window))
        DragLog.add("move")
    }

    override func mouseUp(with event: NSEvent) {
        tracking = false
        DragLog.add("up")
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}

struct DragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DragHandleNSView {
        let v = DragHandleNSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.clear.cgColor
        return v
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {}
}

// MARK: - 通用容器

/// 玻璃卡片：采样桌面 + 一层极淡的暖色 + 高光边 + 投影，看起来像一片液体玻璃
struct GlassCard: ViewModifier {
    var radius: CGFloat = 16
    var tint: Color = .gold
    var strength: Double = 0.30
    var showShadow: Bool = true

    func body(content: Content) -> some View {
        content.background(
            ZStack {
                GlassBackdrop()
                Color.black.opacity(strength)
                LinearGradient(colors: [Color(hex: 0x1A120C).opacity(0.16), .clear],
                               startPoint: .topLeading, endPoint: .center)
                RadialGradient(colors: [tint.opacity(0.10), .clear],
                               center: .top, startRadius: 2, endRadius: 240)
                // 液面高光：左上斜着的一道白光
                LinearGradient(colors: [.white.opacity(0.10), .clear, .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.06),
                                                .white.opacity(0.02), .white.opacity(0.14)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
            )
            .shadow(color: .black.opacity(showShadow ? 0.30 : 0), radius: showShadow ? 14 : 0, y: 6)
        )
    }
}

extension View {
    func glassCard(radius: CGFloat = 16,
                   tint: Color = .gold,
                   strength: Double = 0.30,
                   shadow: Bool = true) -> some View {
        modifier(GlassCard(radius: radius, tint: tint, strength: strength, showShadow: shadow))
    }
}

// MARK: - 通用容器

struct Panel: ViewModifier {
    var radius: CGFloat = 16
    var fill: Color = Color.panel.opacity(0.62)
    var stroke: Color = Color.white.opacity(0.10)

    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(stroke, lineWidth: 1)
                )
        )
    }
}

extension View {
    func panel(radius: CGFloat = 16,
               fill: Color = Color.panel.opacity(0.62),
               stroke: Color = .hairline) -> some View {
        modifier(Panel(radius: radius, fill: fill, stroke: stroke))
    }
}

// MARK: - 按钮

struct SoftButton: View {
    let title: String
    var icon: String? = nil
    var tint: Color = .gold
    var filled: Bool = true
    var enabled: Bool = true
    var action: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .bold))
                }
                Text(title).font(.system(size: 13, weight: .bold, design: .rounded))
            }
            .foregroundStyle(filled ? Color(hex: 0x1A1206) : tint)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(
                Capsule().fill(filled ? tint : tint.opacity(hover ? 0.2 : 0.1))
            )
            .overlay(Capsule().strokeBorder(tint.opacity(filled ? 0 : 0.45), lineWidth: 1))
            .scaleEffect(hover ? 1.03 : 1)
            .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hover = $0 }
    }
}

struct IconButton: View {
    let systemName: String
    var tint: Color = .muted
    var size: CGFloat = 30
    var action: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(hover ? Color.cream : tint)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(Color.white.opacity(hover ? 0.11 : 0.055))
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - 小部件

struct CountBadge: View {
    let icon: String
    let value: String
    var tint: Color = .gold

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold))
            Text(value).font(.system(size: 11.5, weight: .bold, design: .rounded))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(Capsule().fill(tint.opacity(0.11)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 1))
    }
}

struct TagChip: View {
    let text: String
    var tint: Color = .gold

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .black, design: .rounded))
            .tracking(0.6)
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(tint.opacity(0.13)))
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .black, design: .rounded))
            .tracking(1.6)
            .foregroundStyle(Color.muted.opacity(0.85))
    }
}

// MARK: - 木纹吧台

struct BarCounter: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x2A1C11), Color(hex: 0x150F0A)],
                           startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                for i in stride(from: 0, to: Int(size.width), by: 7) {
                    let offset = CGFloat(i % 21)
                    var path = Path()
                    path.move(to: CGPoint(x: CGFloat(i), y: 0))
                    path.addQuadCurve(to: CGPoint(x: CGFloat(i) + 6, y: size.height),
                                      control: CGPoint(x: CGFloat(i) + offset - 8, y: size.height * 0.55))
                    ctx.stroke(path, with: .color(.black.opacity(0.18)), lineWidth: 0.8)
                }
            }
            Rectangle()
                .fill(LinearGradient(colors: [.gold.opacity(0.55), .gold.opacity(0.05)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(height: 1)
        }
    }
}
