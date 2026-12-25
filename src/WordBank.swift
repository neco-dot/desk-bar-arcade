import Foundation
import SwiftUI
import AppKit

// MARK: - 词条

struct WordEntry: Identifiable, Equatable {
    let text: String        // 小写英文单词
    let meaning: String     // 中文释义，可为空
    var id: String { text }

    var hasMeaning: Bool { !meaning.isEmpty }
}

// MARK: - 词库

/// 全局词库：内置一份小学高频词，导入过的词表存在
/// ~/Library/Application Support/DeskBarArcade/words.txt（每行「词 \t 释义」），下次启动自动读回
final class WordBank: ObservableObject {
    static let shared = WordBank()

    @Published private(set) var words: [WordEntry] = []
    @Published private(set) var source: String = "内置词库"
    @Published private(set) var lastImportCount = 0

    static var folderURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/DeskBarArcade", isDirectory: true)
    }

    static var fileURL: URL { folderURL.appendingPathComponent("words.txt") }

    init() { reload() }

    // MARK: 读

    func reload() {
        let fm = FileManager.default
        if fm.fileExists(atPath: Self.fileURL.path),
           let text = try? String(contentsOf: Self.fileURL, encoding: .utf8) {
            let parsed = Self.parse(text)
            if parsed.count >= 6 {
                words = parsed
                let meanings = parsed.filter { $0.hasMeaning }.count
                source = "自定义 · \(parsed.count) 词" + (meanings > 0 ? " · \(meanings) 释义" : "")
                return
            }
        }
        words = Self.builtin()
        source = "内置词库 · \(words.count) 词"
    }

    // MARK: 写

    /// 导入一个 .txt / .md / .csv 词表，成功后落盘并记忆
    @discardableResult
    func importFile(at url: URL) -> Result<Int, ImportError> {
        guard let raw = try? String(contentsOf: url, encoding: .utf8)
                ?? String(contentsOf: url, encoding: .isoLatin1) else {
            return .failure(.unreadable)
        }
        let parsed = Self.parse(raw)
        guard parsed.count >= 6 else { return .failure(.tooFew(parsed.count)) }

        try? FileManager.default.createDirectory(at: Self.folderURL,
                                                 withIntermediateDirectories: true)
        let body = parsed.map { "\($0.text)\t\($0.meaning)" }.joined(separator: "\n")
        guard (try? body.write(to: Self.fileURL, atomically: true, encoding: .utf8)) != nil else {
            return .failure(.writeFailed)
        }

        words = parsed
        lastImportCount = parsed.count
        let meanings = parsed.filter { $0.hasMeaning }.count
        source = "\(url.lastPathComponent) · \(parsed.count) 词" + (meanings > 0 ? " · \(meanings) 释义" : "")
        return .success(parsed.count)
    }

    func reset() {
        try? FileManager.default.removeItem(at: Self.fileURL)
        reload()
    }

    func randomWords(_ n: Int) -> [WordEntry] {
        guard !words.isEmpty else { return [WordEntry(text: "apple", meaning: "苹果")] }
        return words.shuffled().prefix(n).map { $0 }
    }

    // MARK: 解析

    /// 兼容「apple 苹果 / banana, 香蕉 / orange：橙子 / - grape 葡萄 / | lemon | 柠檬 | / 1. peach 桃子」等写法
    static func parse(_ raw: String) -> [WordEntry] {
        var order: [String] = []
        var map: [String: String] = [:]

        for rawLine in raw.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") || line.hasPrefix(">") || line.hasPrefix("```") { continue }
            if line.allSatisfy({ $0 == "-" || $0 == "=" || $0 == "*" || $0 == "_" || $0 == " " }) { continue }
            if line.contains("://") { continue }

            // markdown / 表格装饰：| * _ ` > 换成空格
            for ch in ["|", "*", "_", "`", ">", "+", "~"] {
                line = line.replacingOccurrences(of: ch, with: " ")
            }
            // 列表符号、序号：开头的「- 1. 2、」之类去掉
            line = line.trimmingCharacters(in: .whitespaces)
            while let first = line.first, "-–—•·:：,，.、\t".contains(first) {
                line.removeFirst()
                line = line.trimmingCharacters(in: .whitespaces)
            }
            if line.isEmpty { continue }
            // 去掉「1.」这种行首序号
            if let dot = line.firstIndex(where: { $0 == "." || $0 == "、" || $0 == ")" || $0 == "）" }),
               dot > line.startIndex {
                let head = line[line.startIndex..<dot]
                if head.allSatisfy({ $0.isNumber }) {
                    line = String(line[line.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
                }
            }
            if line.isEmpty { continue }

            // 第一个英文串当单词，其余当释义
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," || $0 == "，" || $0 == ":" || $0 == "：" || $0 == "—" || $0 == "-" })
            guard let firstToken = tokens.first else { continue }
            let word = String(firstToken).lowercased()
            guard word.count >= 2, word.count <= 16,
                  word.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "'" || $0 == "-") }) else { continue }

            var meaning = tokens.dropFirst().joined(separator: " ")
            meaning = meaning.trimmingCharacters(in: CharacterSet(charactersIn: " \t,，.。;；:：、-/"))
            if meaning.count > 28 { meaning = String(meaning.prefix(28)) }

            if map[word] == nil {
                order.append(word)
                map[word] = meaning
            } else if (map[word] ?? "").isEmpty && !meaning.isEmpty {
                map[word] = meaning
            }
        }

        return order.map { WordEntry(text: $0, meaning: map[$0] ?? "") }
    }

    // MARK: 内置词库

    static func builtin() -> [WordEntry] {
        let table = """
        apple 苹果
        banana 香蕉
        orange 橙子
        grape 葡萄
        peach 桃子
        lemon 柠檬
        pear 梨
        cherry 樱桃
        strawberry 草莓
        watermelon 西瓜
        tiger 老虎
        panda 熊猫
        monkey 猴子
        rabbit 兔子
        elephant 大象
        giraffe 长颈鹿
        dolphin 海豚
        butterfly 蝴蝶
        panda 熊猫
        horse 马
        summer 夏天
        winter 冬天
        spring 春天
        autumn 秋天
        morning 早上
        evening 傍晚
        weekend 周末
        holiday 假日
        birthday 生日
        today 今天
        tonight 今晚
        tomorrow 明天
        yesterday 昨天
        always 总是
        never 从不
        often 经常
        sometimes 有时
        together 一起
        because 因为
        before 之前
        after 之后
        again 再一次
        answer 回答
        question 问题
        lesson 课
        teacher 老师
        student 学生
        classroom 教室
        library 图书馆
        playground 操场
        homework 作业
        notebook 笔记本
        pencil 铅笔
        eraser 橡皮
        ruler 尺子
        schoolbag 书包
        window 窗户
        door 门
        table 桌子
        chair 椅子
        kitchen 厨房
        bedroom 卧室
        garden 花园
        hospital 医院
        restaurant 餐馆
        station 车站
        airport 机场
        supermarket 超市
        morning 早上
        night 夜晚
        music 音乐
        picture 图画
        story 故事
        game 游戏
        dance 跳舞
        draw 画画
        read 阅读
        write 书写
        listen 听
        speak 说
        jump 跳
        run 跑
        swim 游泳
        climb 爬
        cook 做饭
        clean 打扫
        help 帮助
        carry 搬运
        choose 选择
        finish 完成
        forget 忘记
        remember 记得
        borrow 借入
        return 归还
        arrive 到达
        travel 旅行
        visit 拜访
        enjoy 享受
        practise 练习
        """
        return parse(table)
    }
}

// MARK: - 错误

enum ImportError: Error {
    case unreadable
    case tooFew(Int)
    case writeFailed

    var message: String {
        switch self {
        case .unreadable: return "这个文件读不出来，换 UTF-8 的 txt 试试"
        case .tooFew(let n): return "只认出 \(n) 个单词，至少要有 6 个"
        case .writeFailed: return "词表保存失败，检查一下磁盘权限"
        }
    }
}

// MARK: - 选文件 / 提示

enum WordImportUI {
    /// 打开文件面板挑词表；返回给调用方做提示
    static func pick(completion: @escaping (Result<Int, ImportError>) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "选一份单词表"
        panel.message = "支持 .txt / .md / .csv，一行一个词，英文后面可以跟中文释义"
        panel.prompt = "导入"
        panel.allowedFileTypes = ["txt", "md", "markdown", "csv", "text"]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        completion(WordBank.shared.importFile(at: url))
    }

    /// 菜单栏用的入口：导完弹一条通知条
    static func pickFromMenuBar() {
        pick { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let n):
                    Toast.show("词表已更新 · \(n) 个单词")
                case .failure(let err):
                    Toast.show(err.message, tint: .rose)
                }
            }
        }
    }
}

// MARK: - 轻提示

/// 面板没有标题栏，用一个浮在屏幕上的小气泡告诉用户导入结果
final class Toast {
    private static var window: NSWindow?

    static func show(_ text: String, tint: Color = .gold) {
        window?.orderOut(nil)
        window = nil

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        label.textColor = NSColor(tint)
        label.alignment = .center
        label.sizeToFit()

        let pad: CGFloat = 16
        let size = NSSize(width: label.frame.width + pad * 2, height: 40)

        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless],
                         backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.level = .floating
        w.hasShadow = true
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let box = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        box.material = .hudWindow
        box.blendingMode = .behindWindow
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 12
        box.layer?.masksToBounds = true
        label.frame.origin = CGPoint(x: pad, y: (size.height - label.frame.height) / 2)
        box.addSubview(label)
        w.contentView = box

        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            w.setFrameOrigin(CGPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 60))
        }
        w.orderFrontRegardless()
        window = w

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
            w.orderOut(nil)
        }
    }
}
