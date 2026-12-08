// [INPUT]: 依赖 TaskStore、PanelSession 与 NSScreen
// [OUTPUT]: 提供 DesktopWidgetController、WidgetPanel 与侧边标签
// [POS]: Sources 中的桌面面板布局、常驻和拖动边界
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine

// MARK: - 桌面常驻小组件

enum WidgetSide: String {
    case left
    case right
}

/// 无边框、不抢焦点的玻璃面板；App 未激活时也能成为 key，面板内可以直接输入文字
final class WidgetPanel: NSPanel {
    /// The display this panel belongs to. Keeping this on the window avoids
    /// guessing from its frame while it is being moved between displays.
    var displayID: UInt32?

    override var canBecomeKey: Bool { true }
}

@MainActor
final class DesktopWidgetController: NSObject, ObservableObject {
    static let expandedSize = PanelMetrics.size
    static let collapsedSize = NSSize(width: 30, height: 64)

    private static let enabledKey = "TodoBar.widget.enabled"
    private static let expandedKey = "TodoBar.widget.expanded"
    private static let expandedDisplayKey = "TodoBar.widget.expandedDisplay"
    private static let displayModeKey = "TodoBar.widget.display"
    private static let sideKey = "TodoBar.widget.side"
    private static let yFractionKey = "TodoBar.widget.yFraction"
    private static let yFractionsKey = "TodoBar.widget.yFractions"
    private static let legacyFrameKey = "TodoBar.widget.frame"

    enum DisplayMode: String {
        case mainDisplay = "main"
        case allDisplays = "all"
    }

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isExpanded: Bool
    @Published private(set) var displayMode: DisplayMode

    var currentSide: WidgetSide { side }

    /// 每块屏幕一个面板，key 为显示器 ID。
    private var panels: [UInt32: WidgetPanel] = [:]
    /// 逻辑位置：贴靠的侧边由设置决定，垂直方向的位置按屏幕独立保存。
    @Published private var side: WidgetSide
    private var yFractions: [UInt32: Double]
    private var expandedPanelIDs: Set<UInt32> = []
    private var preferredExpandedDisplayID: UInt32?
    private var draggingPanelID: UInt32?
    private var dragStartMouseY: CGFloat = 0
    private var dragStartOriginY: CGFloat = 0
    private var isDragging = false
    private var mirrorTimer: Timer?
    private let taskStore: TaskStore
    let session: PanelSession

    init(taskStore: TaskStore, session: PanelSession) {
        self.taskStore = taskStore
        self.session = session
        let defaults = UserDefaults.standard
        _isEnabled = Published(initialValue: defaults.bool(forKey: Self.enabledKey))
        _isExpanded = Published(initialValue: defaults.object(forKey: Self.expandedKey) as? Bool ?? true)
        _displayMode = Published(initialValue: DisplayMode(rawValue: defaults.string(forKey: Self.displayModeKey) ?? "") ?? .mainDisplay)
        preferredExpandedDisplayID = defaults.object(forKey: Self.expandedDisplayKey) as? UInt32

        // 迁移旧版单面板坐标；没有记录时默认右上角
        var parsedSide: WidgetSide?
        if let raw = defaults.string(forKey: Self.sideKey) {
            parsedSide = WidgetSide(rawValue: raw)
        }
        var parsedFraction: Double?
        if let value = defaults.object(forKey: Self.yFractionKey) as? Double {
            parsedFraction = value
        }
        if parsedSide == nil || parsedFraction == nil,
           let legacy = Self.legacySavedFrame(),
           let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(legacy) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            if parsedSide == nil {
                parsedSide = Self.nearestSide(of: legacy, in: visible)
            }
            if parsedFraction == nil {
                parsedFraction = Self.fraction(of: legacy.origin.y, height: legacy.height, in: visible)
            }
        }
        side = parsedSide ?? .right
        if let saved = defaults.dictionary(forKey: Self.yFractionsKey) {
            yFractions = saved.reduce(into: [:]) { result, entry in
                if let id = UInt32(entry.key), let fraction = entry.value as? Double {
                    result[id] = fraction
                }
            }
        } else {
            yFractions = [:]
        }
        // Keep the old single-screen setting as a fallback for existing installs.
        if let parsedFraction, yFractions[0] == nil {
            // A zero key is a legacy fallback; real display IDs replace it as
            // soon as a panel is laid out or dragged.
            yFractions[0] = parsedFraction
        }

        super.init()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func restoreIfNeeded() {
        guard isEnabled else { return }
        rebuildPanels()
        applyLayout(animated: false)
        panels.values.forEach {
            $0.orderFrontRegardless()
            $0.invalidateShadow()
        }
    }

    func toggleEnabled() {
        setEnabled(!isEnabled)
    }

    func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        finishDragging()
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if enabled {
            rebuildPanels()
            applyLayout(animated: false)
            panels.values.forEach {
                $0.orderFrontRegardless()
                $0.invalidateShadow()
            }
        } else {
            panels.values.forEach { $0.orderOut(nil) }
        }
    }

    /// 设置项：仅在主屏幕显示 / 每块屏幕都显示
    func setDisplayMode(_ mode: DisplayMode) {
        guard displayMode != mode else { return }
        finishDragging()
        displayMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.displayModeKey)
        guard isEnabled else { return }
        rebuildPanels()
        applyLayout(animated: false)
        panels.values.forEach { $0.orderFrontRegardless() }
    }

    func toggleExpanded() {
        let target = panelUnderMouse() ?? panels.values.first { $0.isVisible }
        if let target, let id = target.displayID {
            setExpanded(!isExpanded(for: id), for: id)
        } else {
            setExpanded(!isExpanded)
        }
    }

    func setExpanded(_ expanded: Bool) {
        let target = panelUnderMouse() ?? panels.values.first { $0.isVisible }
        if let target, let id = target.displayID {
            setExpanded(expanded, for: id)
            return
        }
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        UserDefaults.standard.set(expanded, forKey: Self.expandedKey)
        applyLayout(animated: true)
    }

    func isExpanded(for displayID: UInt32) -> Bool {
        expandedPanelIDs.contains(displayID)
    }

    func setExpanded(_ expanded: Bool, for displayID: UInt32) {
        if draggingPanelID == displayID { finishDragging() }
        if expanded {
            // Expand only the panel that was clicked. Other displays keep their
            // own state instead of being opened as a side effect.
            expandedPanelIDs.insert(displayID)
            preferredExpandedDisplayID = displayID
            UserDefaults.standard.set(displayID, forKey: Self.expandedDisplayKey)
        } else {
            expandedPanelIDs.remove(displayID)
        }
        isExpanded = !expandedPanelIDs.isEmpty
        UserDefaults.standard.set(isExpanded, forKey: Self.expandedKey)
        applyLayout(animated: true)
    }

    /// 让面板在 App 未激活时也能接收键盘输入（面板内新建/编辑待办）
    func focusPanel() {
        let target = panelUnderMouse() ?? panels.values.first { $0.isVisible }
        target?.makeKeyAndOrderFront(nil)
    }

    func focusPanel(on displayID: UInt32) {
        (panels[displayID] ?? panelUnderMouse())?.makeKeyAndOrderFront(nil)
    }

    /// 菜单栏「打开面板」：始终展开并显示
    func expandFromStatusBar() {
        guard isEnabled else { return }
        if panels.isEmpty {
            rebuildPanels()
        }
        let target = panelUnderMouse() ?? panels.values.first { $0.isVisible }
        if let target, let id = target.displayID {
            setExpanded(true, for: id)
            target.orderFrontRegardless()
        }
    }

    /// 菜单栏左键点按：展开 ⇄ 收纳成侧边标签
    func toggleFromStatusBar() {
        guard isEnabled else { return }
        let target = panelUnderMouse() ?? panels.values.first { $0.isVisible }
        guard let target, let id = target.displayID else { return }
        setExpanded(!isExpanded(for: id), for: id)
        target.orderFrontRegardless()
    }

    func snap(to side: WidgetSide) {
        finishDragging()
        self.side = side
        persistPosition()
        applyLayout(animated: true)
    }

    /// Use screen coordinates so moving the window cannot feed back into the gesture.
    func beginDragging(on displayID: UInt32, at mouse: NSPoint) {
        guard let target = panels[displayID], !isExpanded(for: displayID) else { return }
        mirrorTimer?.invalidate()
        draggingPanelID = displayID
        dragStartMouseY = mouse.y
        dragStartOriginY = target.frame.minY
        isDragging = true
    }

    func drag(to mouse: NSPoint) {
        guard isDragging,
              let target = draggingPanelID.flatMap({ panels[$0] }),
              let screen = screenForPanel(target) else { return }
        let y = dragStartOriginY + mouse.y - dragStartMouseY
        let frame = Self.collapsedFrame(side: side, y: y, screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
        target.setFrameOrigin(frame.origin)
    }

    func finishDragging() {
        guard isDragging else { return }
        mirrorTimer?.invalidate()
        if let target = draggingPanelID.flatMap({ panels[$0] }) {
            recordPosition(from: target.frame, screen: screenForPanel(target))
            target.invalidateShadow()
        }
        isDragging = false
        draggingPanelID = nil
        persistPosition()
    }

    // MARK: Private

    private func rebuildPanels() {
        let desired = desiredDisplayIDs()
        for (id, panel) in panels where !desired.contains(id) {
            panel.orderOut(nil)
            panels[id] = nil
        }
        for id in desired where panels[id] == nil {
            panels[id] = makePanel(displayID: id)
        }
        expandedPanelIDs.formIntersection(desired)
        if expandedPanelIDs.isEmpty, isExpanded, let preferredID = preferredDisplayID(in: desired) {
            expandedPanelIDs = [preferredID]
        }
        isExpanded = !expandedPanelIDs.isEmpty
    }

    private func desiredDisplayIDs() -> Set<UInt32> {
        let screens = displayMode == .allDisplays ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        return Set(screens.compactMap(Self.displayID(of:)))
    }

    private func applyLayout(animated: Bool) {
        guard !isDragging else { return }
        for (_, panel) in panels {
            guard let screen = screenForPanel(panel) else { continue }
            let expanded = panel.displayID.map { isExpanded(for: $0) } ?? isExpanded
            let size = expanded ? Self.expandedSize : Self.collapsedSize
            let visible = screen.visibleFrame
            let fraction = yFractions[panel.displayID ?? 0] ?? yFractions[0] ?? 1
            let y = visible.minY + CGFloat(fraction) * max(visible.height - size.height, 0)
            let target = expanded
                ? Self.frame(size: size, side: side, y: y, in: visible)
                : Self.collapsedFrame(side: side, y: y, screenFrame: screen.frame, visibleFrame: visible)
            panel.hasShadow = expanded
            if abs(panel.frame.origin.x - target.origin.x) > 0.5
                || abs(panel.frame.origin.y - target.origin.y) > 0.5
                || abs(panel.frame.width - target.width) > 0.5
                || abs(panel.frame.height - target.height) > 0.5 {
                panel.setFrame(target, display: true, animate: animated)
            }
        }
        panels.values.forEach { $0.invalidateShadow() }
    }

    private func makePanel(displayID: UInt32) -> WidgetPanel {
        let panel = WidgetPanel(
            contentRect: NSRect(origin: .zero, size: Self.expandedSize),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.displayID = displayID
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Keep the expanded panel anchored to the configured edge. The
        // collapsed edge tab provides the dedicated vertical drag gesture.
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let hosting = NSHostingView(rootView: WidgetHostRootView(store: taskStore, controller: self, panelID: displayID))
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        return panel
    }

    private func panelUnderMouse() -> WidgetPanel? {
        let mouse = NSEvent.mouseLocation
        if let panel = panels.values.first(where: { $0.isVisible && $0.frame.contains(mouse) }) {
            return panel
        }
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
           let id = Self.displayID(of: screen),
           let panel = panels[id], panel.isVisible {
            return panel
        }
        return panels.values.first { $0.isVisible }
    }

    private func recordPosition(from frame: NSRect, screen: NSScreen?) {
        guard let screen else { return }
        let visible = screen.visibleFrame
        let id = Self.displayID(of: screen) ?? draggingPanelID ?? 0
        yFractions[id] = Self.fraction(of: frame.origin.y, height: frame.height, in: visible)
    }

    private func persistPosition() {
        UserDefaults.standard.set(side.rawValue, forKey: Self.sideKey)
        let encoded = yFractions.reduce(into: [String: Double]()) { result, entry in
            result[String(entry.key)] = entry.value
        }
        UserDefaults.standard.set(encoded, forKey: Self.yFractionsKey)
        // Keep this for older builds that only know one vertical position.
        UserDefaults.standard.set(yFractions.values.first ?? 1, forKey: Self.yFractionKey)
    }

    private static func legacySavedFrame() -> NSRect? {
        let raw = UserDefaults.standard.string(forKey: legacyFrameKey) ?? ""
        let rect = NSRectFromString(raw)
        return rect.isEmpty ? nil : rect
    }

    private static func displayID(of screen: NSScreen) -> UInt32? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
    }

    private func screenHosting(_ rect: NSRect) -> NSScreen? {
        NSScreen.screens.first { $0.visibleFrame.intersects(rect) } ?? NSScreen.main
    }

    private func screenForPanel(_ panel: WidgetPanel) -> NSScreen? {
        if let id = panel.displayID,
           let screen = NSScreen.screens.first(where: { Self.displayID(of: $0) == id }) {
            return screen
        }
        return panel.screen ?? screenHosting(panel.frame)
    }

    private func preferredDisplayID(in ids: Set<UInt32>) -> UInt32? {
        if let preferredExpandedDisplayID, ids.contains(preferredExpandedDisplayID) {
            return preferredExpandedDisplayID
        }
        if let mainID = NSScreen.main.flatMap(Self.displayID(of:)), ids.contains(mainID) { return mainID }
        return ids.first
    }

    @objc private func screensChanged() {
        guard isEnabled else { return }
        finishDragging()
        rebuildPanels()
        applyLayout(animated: false)
        panels.values.forEach { $0.orderFrontRegardless() }
    }

    static func nearestSide(of frame: NSRect, in visible: NSRect) -> WidgetSide {
        frame.midX < visible.midX ? .left : .right
    }

    static func fraction(of y: CGFloat, height: CGFloat, in visible: NSRect) -> Double {
        let span = max(visible.height - height, 1)
        return Double(min(max((y - visible.minY) / span, 0), 1))
    }

    static func frame(size: NSSize, side: WidgetSide, y: CGFloat, in visible: NSRect, margin: CGFloat = 14) -> NSRect {
        let x = side == .left ? visible.minX + margin : visible.maxX - margin - size.width
        let clampedY = min(max(y, visible.minY + margin), visible.maxY - margin - size.height)
        return NSRect(origin: CGPoint(x: x, y: clampedY), size: size)
    }

    static func collapsedFrame(side: WidgetSide, y: CGFloat, screenFrame: NSRect, visibleFrame: NSRect) -> NSRect {
        var result = frame(size: collapsedSize, side: side, y: y, in: visibleFrame)
        // Dock placement must not leave a gap between the tab and the physical screen edge.
        result.origin.x = side == .left ? screenFrame.minX : screenFrame.maxX - collapsedSize.width
        return result
    }
}

extension DesktopWidgetController: NSWindowDelegate {
    func windowDidMove(_ notification: Notification) {
        guard !isDragging,
              let window = notification.object as? WidgetPanel,
              panels.contains(where: { $0.value === window }) else { return }
        recordPosition(from: window.frame, screen: screenForPanel(window))
        persistPosition()
        scheduleMirror()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        applyLayout(animated: false)
        persistPosition()
    }

    /// 拖动停止后把逻辑位置镜像到其余屏幕（用防抖避免拖动过程中反复同步）
    private func scheduleMirror() {
        mirrorTimer?.invalidate()
        mirrorTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyLayout(animated: false)
            }
        }
    }
}

/// 小组件的宿主视图，把 taskStore 注入 SwiftUI 环境
private struct WidgetHostRootView: View {
    let store: TaskStore
    let controller: DesktopWidgetController
    let panelID: UInt32

    var body: some View {
        DesktopWidgetRootView(controller: controller, panelID: panelID)
            .environmentObject(store)
    }
}

struct DesktopWidgetRootView: View {
    @ObservedObject var controller: DesktopWidgetController
    let panelID: UInt32
    @ObservedObject private var languageSettings = LanguageSettings.shared

    var body: some View {
        Group {
            if controller.isExpanded(for: panelID) {
                PanelContentView(session: controller.session, widget: controller, panelID: panelID, showsWidgetControls: true)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else {
                WidgetCollapsedBadge(controller: controller, panelID: panelID)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: controller.isExpanded(for: panelID))
        .contextMenu { widgetContextMenu }
    }

    @ViewBuilder
    private var widgetContextMenu: some View {
        Button(controller.isExpanded(for: panelID) ? t("收纳为侧边标签", "Collapse to edge tab") : t("展开面板", "Expand panel")) {
            controller.setExpanded(!controller.isExpanded(for: panelID), for: panelID)
        }

        Divider()

        Button(t("打开待办面板", "Open task panel")) { show(.tasks) }
        Button(t("打开番茄钟面板", "Open Pomodoro panel")) { show(.pomodoro) }

        Divider()

        Button(t("贴靠到屏幕左侧", "Snap to left edge")) { controller.snap(to: .left) }
        Button(t("贴靠到屏幕右侧", "Snap to right edge")) { controller.snap(to: .right) }

        Divider()

        Button(role: .destructive) {
            controller.setEnabled(false)
        } label: {
            Label(t("关闭桌面常驻", "Turn off desktop widget"), systemImage: "pin.slash")
        }
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }

    private func show(_ page: PanelPage) {
        controller.session.show(page)
        controller.setExpanded(true, for: panelID)
    }
}

/// 收纳后的贴边标签：点击展开，按住拖动换位置
struct WidgetCollapsedBadge: View {
    @ObservedObject var controller: DesktopWidgetController
    let panelID: UInt32
    @EnvironmentObject private var taskStore: TaskStore
    @ObservedObject private var languageSettings = LanguageSettings.shared
    @State private var isHovering = false
    @ObservedObject private var session: PanelSession
    @ObservedObject private var pomodoro: PomodoroSession

    init(controller: DesktopWidgetController, panelID: UInt32) {
        self.controller = controller
        self.panelID = panelID
        _session = ObservedObject(wrappedValue: controller.session)
        _pomodoro = ObservedObject(wrappedValue: controller.session.pomodoro)
    }

    var body: some View {
        let shape = WidgetEdgeTabShape(side: controller.currentSide)
        ZStack {
            GlassEffectView()
            Color.primary.opacity(isHovering ? 0.08 : 0.025)

            if session.page == .pomodoro {
                VStack(spacing: 5) {
                    Image(systemName: pomodoro.state == .running ? "timer" : "clock")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(pomodoro.state == .running ? Color.blue : Color.secondary)
                    Text(pomodoro.remainingSeconds >= 60 ? "\(Int(ceil(Double(pomodoro.remainingSeconds) / 60)))m" : "\(pomodoro.remainingSeconds)s")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.75))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            } else if taskStore.remainingCount == 0 {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(taskStore.remainingCount > 99 ? "99+" : "\(taskStore.remainingCount)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.75))
                        .monospacedDigit()
                }
            }
        }
        .frame(width: DesktopWidgetController.collapsedSize.width, height: DesktopWidgetController.collapsedSize.height)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        }
        .overlay {
            WidgetEdgeTabInteraction(controller: controller, panelID: panelID)
                .clipShape(shape)
        }
        .animation(.easeInOut(duration: 0.15), value: isHovering)
        .onHover { isHovering = $0 }
        .help(t("点击展开 TodoBar，上下拖动调整位置", "Click to expand TodoBar; drag vertically to reposition"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(session.page == .pomodoro
            ? t("番茄钟侧边标签，剩余 \(pomodoro.remainingSeconds) 秒", "Pomodoro edge tab, \(pomodoro.remainingSeconds) seconds remaining")
            : t("TodoBar 侧边标签，\(taskStore.remainingCount) 项待办", "TodoBar edge tab, \(taskStore.remainingCount) tasks remaining"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { controller.setExpanded(true, for: panelID) }
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}

struct WidgetEdgeTabShape: InsettableShape {
    let side: WidgetSide
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let radius = max(0, min(12 - insetAmount, rect.width / 2, rect.height / 2))
        let leftRadius: CGFloat = side == .right ? radius : 0
        let rightRadius: CGFloat = side == .left ? radius : 0
        return Path { path in
            path.move(to: CGPoint(x: rect.minX + leftRadius, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - rightRadius, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + rightRadius), control: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - rightRadius))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - rightRadius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + leftRadius, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - leftRadius), control: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + leftRadius))
            path.addQuadCurve(to: CGPoint(x: rect.minX + leftRadius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            path.closeSubpath()
        }
    }

    func inset(by amount: CGFloat) -> WidgetEdgeTabShape {
        var shape = self
        shape.insetAmount += amount
        return shape
    }
}

private struct WidgetEdgeTabInteraction: NSViewRepresentable {
    let controller: DesktopWidgetController
    let panelID: UInt32

    func makeNSView(context: Context) -> WidgetEdgeTabMouseView {
        let view = WidgetEdgeTabMouseView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: WidgetEdgeTabMouseView, context: Context) {
        view.onDragBegan = { [weak controller] mouse in controller?.beginDragging(on: panelID, at: mouse) }
        view.onDragChanged = { [weak controller] mouse in controller?.drag(to: mouse) }
        view.onDragEnded = { [weak controller] in controller?.finishDragging() }
        view.onClick = { [weak controller] in controller?.setExpanded(true, for: panelID) }
    }
}

private final class WidgetEdgeTabMouseView: NSView {
    var onDragBegan: (NSPoint) -> Void = { _ in }
    var onDragChanged: (NSPoint) -> Void = { _ in }
    var onDragEnded: () -> Void = {}
    var onClick: () -> Void = {}
    private var mouseDownPoint: NSPoint?
    private var isDragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = screenLocation(for: event)
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let mouse = screenLocation(for: event)
        if !isDragging {
            guard hypot(mouse.x - start.x, mouse.y - start.y) >= 3 else { return }
            isDragging = true
            onDragBegan(start)
        }
        onDragChanged(mouse)
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseDownPoint != nil else { return }
        let wasDragging = isDragging
        mouseDownPoint = nil
        isDragging = false
        if wasDragging {
            onDragChanged(screenLocation(for: event))
            onDragEnded()
        } else {
            onClick()
        }
    }

    private func screenLocation(for event: NSEvent) -> NSPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }
}
