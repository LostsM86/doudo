import Cocoa
import WebKit
import QuartzCore

// MARK: - 常量

let EXPANDED_SIZE = NSSize(width: 396, height: 600)
let PET_BASE_SIZE = NSSize(width: 192, height: 126)
let MIN_WINDOW = NSSize(width: 340, height: 300)
let MAX_WINDOW = NSSize(width: 900, height: 1200)
let CORNER_MARGIN: CGFloat = 24

func dataFileURL() -> URL {
    let fm = FileManager.default
    let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    let dir = base.appendingPathComponent("PetTodo", isDirectory: true)
    if !fm.fileExists(atPath: dir.path) {
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    return dir.appendingPathComponent("data.json")
}

// MARK: - 无边框窗口（需要能成为 key window，否则输入框无法打字）

final class WidgetWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // 从别的应用切回来时，第一次点击既激活应用也把事件交给网页，
    // 否则第一次拖拽/点击会被"仅激活"吞掉
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        super.sendEvent(event)
    }
}

// 悬停检测：即使应用不在前台也把进入/离开事件转给页面，保证小猫能立刻互动
final class WidgetWebView: WKWebView {
    private var hoverTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = hoverTracking { removeTrackingArea(old) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTracking = area
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        evaluateJavaScript("window.__miniHover && window.__miniHover(true);", completionHandler: nil)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        evaluateJavaScript("window.__miniHover && window.__miniHover(false);", completionHandler: nil)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler {
    var window: WidgetWindow!
    var webView: WidgetWebView!
    var statusItem: NSStatusItem?
    var reminderTimer: Timer?
    var reminderMinutes: Int = 30
    var storeURL: URL = dataFileURL()
    private var petTravelTimer: Timer?
    private var isPetCollapsed = false

    // MARK: 启动

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupWindow()
        setupStatusItem()
    }

    func setupWindow() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(
            x: screen.maxX - EXPANDED_SIZE.width - CORNER_MARGIN,
            y: screen.maxY - EXPANDED_SIZE.height - CORNER_MARGIN
        )
        if let saved = UserDefaults.standard.array(forKey: "windowOrigin") as? [Double], saved.count == 2 {
            let p = NSPoint(x: saved[0], y: saved[1])
            let hit = NSScreen.screens.contains { $0.visibleFrame.insetBy(dx: -40, dy: -40).contains(p) }
            if hit { origin = p }
        }

        window = WidgetWindow(
            contentRect: NSRect(origin: origin, size: EXPANDED_SIZE),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.acceptsMouseMovedEvents = true
        window.isMovable = true
        window.isMovableByWindowBackground = false

        let config = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.add(self, name: "bridge")

        // 把已保存的数据注入页面，避免依赖 WebKit 的 localStorage
        let raw = (try? String(contentsOf: storeURL, encoding: .utf8)) ?? "null"
        var inject = "window.__STORE__ = null;"
        if let payload = try? JSONSerialization.data(withJSONObject: [raw], options: []),
           let arr = String(data: payload, encoding: .utf8) {
            let inner = String(arr.dropFirst().dropLast())
            inject = "window.__STORE__ = (function(){ try { return JSON.parse(\(inner)); } catch (e) { return null; } })();"
        }
        controller.addUserScript(WKUserScript(source: inject, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = controller

        webView = WidgetWebView(frame: NSRect(origin: .zero, size: EXPANDED_SIZE), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        window.contentView = webView

        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            // 兜底：可执行文件旁的 web/index.html
            let exeDir = Bundle.main.bundleURL.deletingLastPathComponent()
            let fallback = exeDir.appendingPathComponent("web/index.html")
            webView.loadFileURL(fallback, allowingReadAccessTo: fallback.deletingLastPathComponent())
        }

        window.orderFrontRegardless()
    }

    func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let paw = Bundle.main.url(forResource: "tray-paw", withExtension: "png", subdirectory: "web/assets")
            .flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "任务喵")
        paw?.size = NSSize(width: 18, height: 18)
        paw?.isTemplate = true
        item.button?.image = paw
        item.button?.setAccessibilityLabel("任务喵")
        item.button?.toolTip = "任务喵"

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "显示 / 隐藏面板", action: #selector(toggleWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "展开面板", action: #selector(expandPanel), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "立即提醒一次", action: #selector(remindNow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "回到屏幕右上角", action: #selector(resetPosition), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "退出 任务喵", action: #selector(quitApp), keyEquivalent: "q"))
        for it in menu.items where it.action != nil { it.target = self }

        item.menu = menu
        statusItem = item
    }

    // MARK: 状态栏动作

    @objc func toggleWindow() {
        if window.isVisible {
            stopPetTravel()
            window.orderOut(nil)
        } else {
            window.orderFrontRegardless()
        }
    }

    @objc func expandPanel() {
        window.orderFrontRegardless()
        webView.evaluateJavaScript("window.expandApp && window.expandApp();", completionHandler: nil)
    }

    @objc func remindNow() {
        window.orderFrontRegardless()
        fireReminder()
    }

    @objc func resetPosition() {
        stopPetTravel()
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let size = window.frame.size
        let p = NSPoint(
            x: screen.maxX - size.width - CORNER_MARGIN,
            y: screen.maxY - size.height - CORNER_MARGIN
        )
        window.setFrameOrigin(p)
        persistOrigin()
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let quitItem = NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: 窗口尺寸 / 位置

    func setWindowSize(_ size: NSSize, animate: Bool) {
        var frame = window.frame
        let topRight = NSPoint(x: frame.maxX, y: frame.maxY)
        var target = size
        if let screen = window.screen ?? NSScreen.main {
            target.width = min(target.width, screen.visibleFrame.width)
            target.height = min(target.height, screen.visibleFrame.height)
        }
        frame.size = target
        frame.origin = NSPoint(x: topRight.x - target.width, y: topRight.y - target.height)

        if let screen = window.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            if frame.maxX > vf.maxX { frame.origin.x = vf.maxX - frame.width }
            if frame.minX < vf.minX { frame.origin.x = vf.minX }
            if frame.maxY > vf.maxY { frame.origin.y = vf.maxY - frame.height }
            if frame.minY < vf.minY { frame.origin.y = vf.minY }
        }

        if animate {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(frame, display: true)
            }
        } else {
            window.setFrame(frame, display: true)
        }
    }

    func resizeKeepingTopLeft(_ size: NSSize) {
        var frame = window.frame
        var target = NSSize(
            width: min(max(size.width, MIN_WINDOW.width), MAX_WINDOW.width),
            height: min(max(size.height, MIN_WINDOW.height), MAX_WINDOW.height)
        )
        if let screen = window.screen ?? NSScreen.main {
            target.width = min(target.width, screen.visibleFrame.width)
            target.height = min(target.height, screen.visibleFrame.height)
        }
        frame.origin = NSPoint(x: frame.origin.x, y: frame.maxY - target.height)
        frame.size = target

        if let screen = window.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            if frame.maxX > vf.maxX { frame.origin.x = vf.maxX - frame.width }
            if frame.minX < vf.minX { frame.origin.x = vf.minX }
            if frame.maxY > vf.maxY { frame.origin.y = vf.maxY - frame.height }
            if frame.minY < vf.minY { frame.origin.y = vf.minY }
        }
        window.setFrame(frame, display: true)
    }

    func persistOrigin() {
        let o = window.frame.origin
        UserDefaults.standard.set([Double(o.x), Double(o.y)], forKey: "windowOrigin")
    }

    // 自动走动使用当前显示器的可用区域，不写入用户拖动保存的位置。
    private func stopPetTravel() {
        petTravelTimer?.invalidate()
        petTravelTimer = nil
    }

    private func startPetTravel(id: Int, kind: String) {
        stopPetTravel()
        let notify: (String) -> Void = { [weak self] direction in
            self?.webView.evaluateJavaScript("window.__petTravel?.(\(id), '\(direction)')", completionHandler: nil)
        }
        guard isPetCollapsed, window.isVisible, let screen = window.screen ?? NSScreen.main else {
            notify("done")
            return
        }
        let area = screen.visibleFrame
        let frame = window.frame
        let left = area.minX + CORNER_MARGIN
        let right = area.maxX - frame.width - CORNER_MARGIN
        let y = max(area.minY, min(frame.minY, area.maxY - frame.height))
        guard right > left else { notify("done"); return }
        let start = frame.minX
        let anchor = max(left, min(start, right))
        let towardRight = anchor - left < right - anchor
        let destination: CGFloat
        switch kind {
        case "bed": destination = towardRight ? left : right
        case "patrol":
            let distance = area.width / 3
            destination = towardRight ? min(right, anchor + distance) : max(left, anchor - distance)
        default: return
        }
        let distance = abs(destination - start)
        guard distance > 2 else { notify("done"); return }
        let duration = min(6, max(0.35, distance / 115))
        let roundTrip = kind == "patrol"
        let began = ProcessInfo.processInfo.systemUptime
        var returning = false
        notify(destination > start ? "right" : "left")
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self, self.isPetCollapsed, self.window.isVisible else {
                timer.invalidate()
                return
            }
            let progress = (ProcessInfo.processInfo.systemUptime - began) / duration
            let finished = progress >= (roundTrip ? 2 : 1)
            if roundTrip && progress >= 1 && !returning {
                returning = true
                notify(destination > start ? "left" : "right")
            }
            let position = returning ? min(1, progress - 1) : min(1, progress)
            let from = returning ? destination : start
            let to = returning ? anchor : destination
            let x = max(area.minX, min(from + (to - from) * position, area.maxX - frame.width))
            self.window.setFrameOrigin(NSPoint(x: x, y: y))
            if finished {
                self.stopPetTravel()
                notify("done")
            }
        }
        petTravelTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    // MARK: 提醒

    func scheduleReminder(minutes: Int) {
        reminderTimer?.invalidate()
        reminderTimer = nil
        reminderMinutes = minutes
        guard minutes > 0 else { return }
        let timer = Timer(timeInterval: Double(minutes * 60), repeats: true) { [weak self] _ in
            self?.fireReminder()
        }
        RunLoop.main.add(timer, forMode: .common)
        reminderTimer = timer
    }

    func snooze(minutes: Int) {
        reminderTimer?.invalidate()
        reminderTimer = nil
        let timer = Timer(timeInterval: Double(max(1, minutes) * 60), repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.fireReminder()
            self.scheduleReminder(minutes: self.reminderMinutes)
        }
        RunLoop.main.add(timer, forMode: .common)
        reminderTimer = timer
    }

    func fireReminder() {
        window.orderFrontRegardless()
        webView.evaluateJavaScript("window.__reminder && window.__reminder();", completionHandler: nil)
        if let sound = NSSound(contentsOfFile: "/System/Library/Sounds/Glass.aiff", byReference: true) {
            sound.play()
        }
    }

    // MARK: 导出

    func exportFile(text: String, filename: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.allowedFileTypes = ["md"]
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    // MARK: JS 消息

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "bridge",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        switch action {
        case "save":
            if let data = body["data"] as? String {
                try? data.write(to: storeURL, atomically: true, encoding: .utf8)
            }

        case "drag":
            stopPetTravel()
            let dx = (body["dx"] as? Double) ?? 0
            let dy = (body["dy"] as? Double) ?? 0
            var origin = window.frame.origin
            origin.x += dx
            origin.y -= dy
            window.setFrameOrigin(origin)

        case "dragEnd":
            persistOrigin()

        case "petTravel":
            guard let id = body["id"] as? Int, let kind = body["kind"] as? String else { return }
            startPetTravel(id: id, kind: kind)

        case "petStop":
            stopPetTravel()

        case "resizePet":
            guard let scale = body["scale"] as? Int, [75, 100, 150].contains(scale) else { return }
            stopPetTravel()
            isPetCollapsed = true
            let multiplier = CGFloat(scale) / 100
            let size = NSSize(width: (PET_BASE_SIZE.width * multiplier).rounded(),
                              height: (PET_BASE_SIZE.height * multiplier).rounded())
            let animate = (body["animate"] as? Bool) ?? true
            setWindowSize(size, animate: animate)

        case "resize":
            stopPetTravel()
            isPetCollapsed = false
            let w = (body["w"] as? Double) ?? Double(EXPANDED_SIZE.width)
            let h = (body["h"] as? Double) ?? Double(EXPANDED_SIZE.height)
            let animate = (body["animate"] as? Bool) ?? true
            setWindowSize(NSSize(width: w, height: h), animate: animate)

        case "size":
            stopPetTravel()
            isPetCollapsed = false
            let w = (body["w"] as? Double) ?? Double(EXPANDED_SIZE.width)
            let h = (body["h"] as? Double) ?? Double(EXPANDED_SIZE.height)
            resizeKeepingTopLeft(NSSize(width: w, height: h))

        case "copy":
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(body["text"] as? String ?? "", forType: .string)

        case "export":
            exportFile(text: body["text"] as? String ?? "",
                       filename: body["filename"] as? String ?? "周报.md")

        case "reminder":
            let minutes = (body["minutes"] as? Int) ?? 30
            scheduleReminder(minutes: minutes)

        case "snooze":
            let minutes = (body["minutes"] as? Int) ?? 10
            snooze(minutes: minutes)

        case "contextMenu":
            showContextMenu()

        case "quit":
            NSApp.terminate(nil)

        default:
            break
        }
    }
}

// MARK: - main

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
