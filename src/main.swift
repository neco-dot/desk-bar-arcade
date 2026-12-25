import AppKit
import SwiftUI
import Carbon.HIToolbox

// MARK: - 键盘事件

struct KeyEvent: Equatable {
    let code: UInt16
    let chars: String
    let stamp: TimeInterval

    private var lower: String { chars.lowercased() }
    var isUp: Bool { code == 126 || lower == "w" }
    var isDown: Bool { code == 125 || lower == "s" }
    var isLeft: Bool { code == 123 || lower == "a" }
    var isRight: Bool { code == 124 || lower == "d" }
    var isSpace: Bool { code == 49 }
    var isReturn: Bool { code == 36 }
    var isEscape: Bool { code == 53 }
    var isDelete: Bool { code == 51 }
    var isR: Bool { lower == "r" }
}

final class KeyRouter: ObservableObject {
    static let shared = KeyRouter()
    @Published private(set) var event: KeyEvent?
    private var downMonitor: Any?
    private var upMonitor: Any?
    private var held: Set<UInt16> = []

    func start() {
        guard downMonitor == nil else { return }

        downMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let mods = e.modifierFlags.intersection([.command, .control, .option])
            if !mods.isEmpty { return e }
            guard NSApp.keyWindow?.isVisible == true else { return e }
            guard let self else { return e }
            self.held.insert(e.keyCode)
            self.event = KeyEvent(code: e.keyCode,
                                  chars: e.charactersIgnoringModifiers ?? "",
                                  stamp: e.timestamp)
            return nil
        }

        upMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] e in
            self?.held.remove(e.keyCode)
            return e
        }
    }

    /// 判断某个键是否正被按住（用于挡板等需要连续移动的操作）
    func isHeld(_ codes: UInt16...) -> Bool {
        codes.contains { held.contains($0) }
    }

    func clearHeld() {
        held.removeAll()
    }
}

// MARK: - 窗口控制

final class WindowControls: ObservableObject {
    @Published var floating = false
    @Published var fullscreen = false
    var hide: () -> Void = {}
    var quit: () -> Void = {}
    var toggleFloat: () -> Void = {}
    var toggleFull: () -> Void = {}
    var dragBy: (CGFloat, CGFloat) -> Void = { _, _ in }
    var endDrag: () -> Void = {}
}

// MARK: - 面板窗口

/// 无边框浮层面板：点一下就能用键盘，但不会把整个 App 激活、抢走别的窗口焦点
final class PanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// 程序不在前台时，第一下点击也要直接作用到控件上（否则只用来"点焦点"，按钮像失灵）
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow {
            makeKey()
        }
        super.sendEvent(event)
    }
}

/// 承载 SwiftUI 内容：让非激活状态下的第一下点击穿透到按钮；
/// 点在空白处（没有控件接住）时直接开始搬窗口，走系统原生拖动，不经过 SwiftUI 逐帧重排
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = AppStore()
    let controls = WindowControls()

    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var dragBase: CGPoint?
    private var optDragging = false
    private var optLast: CGPoint?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyFullRef: EventHotKeyRef?
    private var savedFrame: NSRect?

    func applicationDidFinishLaunching(_ notification: Notification) {
        KeyRouter.shared.start()
        setupStatusItem()
        setupHotKey()
        setupMoveKeys()
        setupMouseDrag()

        controls.hide = { [weak self] in
            self?.window?.orderOut(nil)
            KeyRouter.shared.clearHeld()
        }
        controls.quit = { NSApp.terminate(nil) }
        controls.toggleFloat = { [weak self] in self?.toggleFloat() }
        controls.dragBy = { [weak self] dx, dy in self?.dragPanel(dx, dy) }
        controls.endDrag = { [weak self] in self?.dragBase = nil }
        controls.toggleFull = { [weak self] in self?.toggleFullScreen() }
        controls.floating = true   // 吧台面板默认置顶，键盘操作时不会被别的窗口盖住

        // 调试：--snap <png> 把面板内容存成图片后退出（不依赖录屏权限）
        setupSnapshot()

        // 再次双击 App（已有实例）：直接把面板叫出来
        DistributedNotificationCenter.default().addObserver(
            forName: showNote, object: nil, queue: .main
        ) { [weak self] _ in
            self?.showWindow()
        }

        // 菜单栏启动：不弹窗，点菜单栏图标或按 ⌥⌘G 才出现
        // 调试用：带 --game 或 --show 参数时直接亮面板
        if CommandLine.arguments.contains("--game") || CommandLine.arguments.contains("--show") {
            showWindow()
            if CommandLine.arguments.contains("--full") { toggleFullScreen() }
        } else if !UserDefaults.standard.bool(forKey: "onboarded") {
            // 第一次打开：亮一下面板，之后只在菜单栏/热键里叫它
            UserDefaults.standard.set(true, forKey: "onboarded")
            showWindow()
        }

        // 让 ⌥⌘G 重启后也能用：装一个登录自启项（菜单里可关）
        if !launchAtLoginEnabled, UserDefaults.standard.object(forKey: "launchAtLoginWanted") == nil {
            setLaunchAtLogin(true)
        } else {
            refreshLaunchAgentIfNeeded()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    // MARK: 截图自检

    private func setupSnapshot() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snap"), i + 1 < args.count else { return }
        let path = args[i + 1]
        var delay: Double = 1.5
        if let j = args.firstIndex(of: "--snap-delay"), j + 1 < args.count,
           let d = Double(args[j + 1]) { delay = d / 1000.0 }

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            if let w = self?.window, let v = w.contentView,
               let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    try? data.write(to: URL(fileURLWithPath: path))
                }
            }
            NSApp.terminate(nil)
        }
    }

    // MARK: 菜单栏

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: "桌面吧台")
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "桌面吧台 · 点击唤出"
            button.title = "吧台"
        }
        statusItem = item
    }

    @objc private func statusClicked() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            popMenu()
        } else {
            toggleWindow()
        }
    }

    private func popMenu() {
        let menu = NSMenu()
        let pin = NSMenuItem(title: "窗口置顶", action: #selector(toggleFloat), keyEquivalent: "")
        pin.target = self
        pin.state = controls.floating ? .on : .off
        menu.addItem(pin)

        let full = NSMenuItem(title: "全屏 / 还原　⌥⌘F", action: #selector(toggleFullScreen), keyEquivalent: "")
        full.target = self
        menu.addItem(full)

        let open = NSMenuItem(title: "打开吧台　⌥⌘G", action: #selector(toggleWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)

        let words = NSMenuItem(title: "导入单词表…", action: #selector(importWords), keyEquivalent: "")
        words.target = self
        menu.addItem(words)

        let dock = NSMenuItem(title: "在 Dock 显示图标", action: #selector(toggleDockIcon), keyEquivalent: "")
        dock.target = self
        dock.state = NSApp.activationPolicy() == .regular ? .on : .off
        menu.addItem(dock)

        let login = NSMenuItem(title: "开机自动启动（⌥⌘G 常驻可用）", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = launchAtLoginEnabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出桌面吧台", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func toggleWindow() { toggleWindowAction() }

    private func toggleWindowAction() {
        guard let window else { showWindow(); return }
        if window.isVisible {
            window.orderOut(nil)
        } else {
            showWindow()
        }
    }

    @objc private func toggleFloat() {
        controls.floating.toggle()
        window?.level = controls.floating ? .floating : .normal
    }

    // MARK: Dock 图标

    @objc private func importWords() {
        if window == nil { buildWindow() }
        WordImportUI.pickFromMenuBar()
    }

    @objc private func toggleDockIcon() {
        if NSApp.activationPolicy() == .regular {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }

    // MARK: 开机自启（LaunchAgent）

    private var agentPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.deskbar.arcade.agent.plist")
    }

    private var launchAtLoginEnabled: Bool {
        FileManager.default.fileExists(atPath: agentPlistURL.path)
    }

    private var currentExecutablePath: String {
        Bundle.main.executablePath ?? CommandLine.arguments[0]
    }

    /// 只写文件，不惊动 launchd（用于 app 被搬动后修正路径）
    @discardableResult
    private func writeAgentFile() -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: agentPlistURL.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": "com.deskbar.arcade.agent",
            "ProgramArguments": [currentExecutablePath, "--login"],
            "AssociatedBundleIdentifiers": ["com.deskbar.arcade"],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist,
                                                             format: .xml,
                                                             options: 0) else { return false }
        return (try? data.write(to: agentPlistURL)) != nil
    }

    /// app 换了位置就让自启项跟着改
    private func refreshLaunchAgentIfNeeded() {
        guard launchAtLoginEnabled else { return }
        guard let data = try? Data(contentsOf: agentPlistURL),
              let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String],
              args.first == currentExecutablePath, args.count == 2 else {
            writeAgentFile()
            return
        }
    }

    @discardableResult
    private func setLaunchAtLogin(_ on: Bool) -> Bool {
        let fm = FileManager.default
        if on {
            guard writeAgentFile() else { return false }
            _ = runLaunchctl(["bootout", "gui/\(getuid())", agentPlistURL.path])
            _ = runLaunchctl(["bootstrap", "gui/\(getuid())", agentPlistURL.path])
        } else {
            _ = runLaunchctl(["bootout", "gui/\(getuid())", agentPlistURL.path])
            try? fm.removeItem(at: agentPlistURL)
        }
        UserDefaults.standard.set(on, forKey: "launchAtLoginWanted")
        return true
    }

    private func runLaunchctl(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    @objc private func toggleLaunchAtLogin() {
        setLaunchAtLogin(!launchAtLoginEnabled)
    }

    @objc private func quitApp() { NSApp.terminate(nil) }

    // MARK: 窗口

    private func showWindow() {
        if window == nil { buildWindow() }
        window?.level = controls.floating ? .floating : .normal
        // 只把它摆到最前，不激活 App：桌面/别的软件保持原样，继续能操作
        window?.orderFrontRegardless()
        // 面板成为 key window（App 仍不激活），这样叫出来就能直接用键盘玩
        window?.makeKey()
    }

    // MARK: 键盘移动面板

    /// ⌥ + 方向键：挪动面板；再加 ⇧ 是 1 点微调
    private func setupMoveKeys() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let window = self.window,
                  window.isVisible else { return e }
            let mods = e.modifierFlags
            guard mods.contains(.option),
                  !mods.contains(.command),
                  !mods.contains(.control) else { return e }

            let step: CGFloat = mods.contains(.shift) ? 1 : 14
            var origin = window.frame.origin
            switch e.keyCode {
            case 123: origin.x -= step
            case 124: origin.x += step
            case 126: origin.y += step
            case 125: origin.y -= step
            default: return e
            }

            if let screen = window.screen ?? NSScreen.main {
                let visible = screen.visibleFrame.insetBy(dx: 0, dy: 0)
                let size = window.frame.size
                origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
                origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
            }
            window.setFrameOrigin(origin)
            return nil
        }
    }

    // MARK: 鼠标拖动

    /// 拖动中：以按下时的位置为基准整体位移，别叠加误差
    private func dragPanel(_ dx: CGFloat, _ dy: CGFloat) {
        guard let window else { return }
        if dragBase == nil { dragBase = window.frame.origin }
        guard let base = dragBase else { return }
        var origin = CGPoint(x: base.x + dx, y: base.y - dy)
        if let screen = window.screen ?? NSScreen.main {
            let vis = screen.visibleFrame
            let size = window.frame.size
            origin.x = min(max(origin.x, vis.minX), max(vis.minX, vis.maxX - size.width))
            origin.y = min(max(origin.y, vis.minY), max(vis.minY, vis.maxY - size.height))
        }
        window.setFrameOrigin(origin)
    }

    /// ⌥ + 鼠标拖：面板任何一处都能拖走（不用找抓手）
    /// 自己算位移，不走 performDrag —— 无边框非激活面板上 performDrag 会"拖不动"
    private func setupMouseDrag() {
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }

            switch event.type {
            case .leftMouseDown:
                guard event.modifierFlags.contains(.option) else { return event }
                self.optDragging = true
                self.optLast = window.convertPoint(toScreen: event.locationInWindow)
                return nil

            case .leftMouseDragged:
                guard self.optDragging, let last = self.optLast else { return event }
                let now = window.convertPoint(toScreen: event.locationInWindow)
                let dx = now.x - last.x
                let dy = now.y - last.y
                self.optLast = now
                guard abs(dx) + abs(dy) > 0.01 else { return nil }
                let origin = window.frame.origin
                window.setFrameOrigin(PanelDrag.clamp(CGPoint(x: origin.x + dx, y: origin.y + dy), for: window))
                return nil

            default:
                if self.optDragging {
                    self.optDragging = false
                    self.optLast = nil
                    return nil
                }
                return event
            }
        }
    }

    // MARK: 全局快捷键 ⌥⌘G

    func showOrHide() {
        toggleWindowAction()
    }

    private func setupHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotID)
            DispatchQueue.main.async {
                guard let delegate = NSApp.delegate as? AppDelegate else { return }
                if hotID.id == 2 { delegate.toggleFullScreen() } else { delegate.showOrHide() }
            }
            return noErr
        }, 1, &spec, nil, nil)

        let id = EventHotKeyID(signature: OSType(0x44424152), id: 1) // 'DBAR'
        RegisterEventHotKey(UInt32(kVK_ANSI_G),
                            UInt32(optionKey | cmdKey),
                            id,
                            GetApplicationEventTarget(),
                            0,
                            &hotKeyRef)

        // ⌥⌘F：面板全屏 / 还原
        let fullID = EventHotKeyID(signature: OSType(0x44424152), id: 2)
        RegisterEventHotKey(UInt32(kVK_ANSI_F),
                            UInt32(optionKey | cmdKey),
                            fullID,
                            GetApplicationEventTarget(),
                            0,
                            &hotKeyFullRef)
    }

    // MARK: 全屏 / 还原

    @objc func toggleFullScreen() {
        guard let w = window else { showWindow(); return }
        if !w.isVisible { showWindow() }

        if controls.fullscreen {
            if let f = savedFrame { w.setFrame(f, display: true, animate: true) }
            controls.fullscreen = false
            w.isMovableByWindowBackground = true
            w.level = controls.floating ? .floating : .normal
        } else {
            savedFrame = w.frame
            let screen = w.screen ?? NSScreen.main
            if let s = screen {
                let target = s.visibleFrame.insetBy(dx: 0, dy: 6)
                w.setFrame(target, display: true, animate: true)
            }
            controls.fullscreen = true
            w.isMovableByWindowBackground = false
            w.level = .floating
        }
        w.orderFrontRegardless()
        w.makeKey()
    }

    private func buildWindow() {
        let size = NSSize(width: 460, height: 700)
        let w = PanelWindow(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        w.title = "桌面吧台"
        w.isFloatingPanel = true
        w.becomesKeyOnlyIfNeeded = false
        w.hidesOnDeactivate = false
        w.level = .floating
        w.isMovableByWindowBackground = true
        w.backgroundColor = .clear
        w.isOpaque = false
        w.hasShadow = false
        w.isReleasedWhenClosed = false
        // 关掉窗口状态恢复：否则重开时会回到上次那个游戏，而不是大厅
        w.isRestorable = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.minSize = NSSize(width: 460, height: 660)
        w.maxSize = NSSize(width: 2600, height: 1800)
        // 记住上次的位置，下次唤出还在原地
        w.setFrameAutosaveName("DeskBarPanelFrame")
        if !w.setFrameUsingName("DeskBarPanelFrame") { w.center() }

        let root = RootView()
            .environmentObject(store)
            .environmentObject(controls)
        let host = FirstMouseHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        host.layer?.backgroundColor = NSColor.clear.cgColor

        // 不再给整窗垫毛玻璃：面板之间/四周要完全透明，
        // 只有卡片自己是 behind-window 玻璃（少一层全屏模糊，拖动也更跟手）
        w.contentView = host

        window = w
    }
}

// MARK: - 生成器自检

if CommandLine.arguments.contains("--sokogen") {
    for lv in 0..<10 {
        let t0 = Date()
        let map = SokobanGen.make(level: lv)
        let dt = String(format: "%.0fms", Date().timeIntervalSince(t0) * 1000)
        print("第\(lv + 1)关  \(map.rows)x\(map.cols)  箱\(map.boxes.count)  最短\(map.par)步  用时\(dt)")
    }
    exit(0)
}

// MARK: - 单实例

let showNote = Notification.Name("com.deskbar.arcade.show")

/// 已有实例在跑：把面板叫出来，然后自己退出
func ensureSingleInstance() {
    let me = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: "com.deskbar.arcade")
        .filter { $0.processIdentifier != me }
    guard !others.isEmpty else { return }
    if !CommandLine.arguments.contains("--login") {
        DistributedNotificationCenter.default().postNotificationName(showNote, object: nil)
    }
    exit(0)
}

ensureSingleInstance()

// MARK: - 入口

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
