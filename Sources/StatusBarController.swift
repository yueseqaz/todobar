// [INPUT]: 依赖 TaskStore、共享面板会话与 AppKit
// [OUTPUT]: 提供 StatusBarController
// [POS]: Sources 中的菜单栏交互与临时面板窗口
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine

// MARK: - 菜单栏状态图标（左键弹出面板，右键设置与退出）

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let taskStore: TaskStore
    private let widgetController: DesktopWidgetController
    private let settingsController: SettingsWindowController

    private var statusItem: NSStatusItem?
    private var panel: WidgetPanel?
    private var aboutPanel: WidgetPanel?
    private var eventMonitors: [Any] = []
    private var widgetSubscription: AnyCancellable?
    private let contextMenu = NSMenu()
    private var isShowingContextMenu = false

    init(taskStore: TaskStore, widgetController: DesktopWidgetController, reminders: ReminderSettings) {
        self.taskStore = taskStore
        self.widgetController = widgetController
        self.settingsController = SettingsWindowController(widget: widgetController, reminders: reminders)
        super.init()
    }

    func start() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        if let button = item.button {
            button.action = #selector(handleStatusItemClick)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        contextMenu.delegate = self
        configureIcon()

        // 小组件开启时收起菜单面板，避免出现两个待办面板
        widgetSubscription = widgetController.$isEnabled.receive(on: DispatchQueue.main).sink { [weak self] enabled in
            if enabled {
                self?.hidePanel()
            }
        }
    }

    private func configureIcon() {
        guard let button = statusItem?.button else { return }
        let image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "TodoBar")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        image?.isTemplate = true
        button.image = image
        button.title = ""
        button.imagePosition = .imageOnly
        button.toolTip = "TodoBar"
    }

    @objc private func handleStatusItemClick() {
        guard !isShowingContextMenu else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            openPanelAction()
        }
    }

    /// 左键：小组件开启时 展开⇄收纳，否则开合菜单面板
    private func openPanelAction() {
        if widgetController.isEnabled {
            widgetController.toggleFromStatusBar()
        } else {
            togglePanel()
        }
    }

    /// 右键「打开待办面板」：始终展开显示，避免出现两个待办面板
    private func revealPanelAction(page: PanelPage) {
        widgetController.session.show(page)
        if widgetController.isEnabled {
            widgetController.expandFromStatusBar()
        } else {
            showPanel()
        }
    }

    private func togglePanel() {
        if panel?.isVisible == true {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        positionPanel(panel)
        panel.makeKeyAndOrderFront(nil)
        installMonitorsIfNeeded()
    }

    private func showContextMenu() {
        hidePanel()
        guard let statusItem else { return }
        isShowingContextMenu = true
        defer { isShowingContextMenu = false }

        rebuildMenu()
        statusItem.menu = contextMenu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makePanel() -> WidgetPanel {
        let panel = WidgetPanel(
            contentRect: NSRect(origin: .zero, size: PanelMetrics.size),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false

        let hosting = NSHostingView(rootView: MenuPanelHostView(store: taskStore, widgetController: widgetController))
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        return panel
    }

    private func makeAboutPanel() -> WidgetPanel {
        let panel = WidgetPanel(
            contentRect: NSRect(origin: .zero, size: NSSize(width: 280, height: 244)),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false

        let hosting = NSHostingView(rootView: AboutView(onClose: { [weak panel] in
            panel?.orderOut(nil)
        }))
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        return panel
    }

    /// 把面板放到状态图标正下方，越界时往屏幕内收
    private func positionPanel(_ panel: NSPanel) {
        guard let button = statusItem?.button, let itemWindow = button.window else {
            panel.center()
            return
        }
        let itemFrame = itemWindow.convertToScreen(button.bounds)
        let size = panel.frame.size
        var origin = CGPoint(x: itemFrame.midX - size.width / 2, y: itemFrame.minY - 6 - size.height)
        if let screen = itemWindow.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        panel.setFrameOrigin(origin)
    }

    private func hidePanel() {
        panel?.orderOut(nil)
        removeMonitorsIfIdle()
    }

    private func removeMonitorsIfIdle() {
        if panel?.isVisible != true && aboutPanel?.isVisible != true {
            removeMonitors()
        }
    }

    private func installMonitorsIfNeeded() {
        guard eventMonitors.isEmpty else { return }
        let globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.hidePanelIfClickedOutside()
            }
        }
        let localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] event in
            self?.hidePanelIfClickedOutside()
            return event
        }
        eventMonitors = [globalMonitor, localMonitor].compactMap { $0 }
    }

    private func removeMonitors() {
        eventMonitors.forEach { NSEvent.removeMonitor($0) }
        eventMonitors = []
    }

    private func hidePanelIfClickedOutside() {
        guard panel?.isVisible == true || aboutPanel?.isVisible == true else { return }
        let mouse = NSEvent.mouseLocation
        var itemFrame: NSRect?
        if let button = statusItem?.button, let window = button.window {
            itemFrame = window.convertToScreen(button.bounds)
        }

        for visiblePanel in [panel, aboutPanel].compactMap({ $0 }) where visiblePanel.isVisible {
            if visiblePanel.frame.contains(mouse) { continue }
            if InlineInteractionSession.containsPopupClick(for: visiblePanel, at: mouse) { continue }
            if let itemFrame, itemFrame.contains(mouse) { continue }
            visiblePanel.orderOut(nil)
        }
        removeMonitorsIfIdle()
    }

    // MARK: 右键菜单

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        contextMenu.removeAllItems()

        let openItem = NSMenuItem(
            title: t("打开待办面板", "Open task panel"),
            action: #selector(openPanelFromMenu),
            keyEquivalent: ""
        )
        openItem.target = self
        contextMenu.addItem(openItem)

        let pomodoroItem = NSMenuItem(
            title: t("打开番茄钟面板", "Open Pomodoro panel"),
            action: #selector(openPomodoroFromMenu),
            keyEquivalent: ""
        )
        pomodoroItem.target = self
        contextMenu.addItem(pomodoroItem)

        contextMenu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: t("设置…", "Settings…"),
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        contextMenu.addItem(settingsItem)

        contextMenu.addItem(.separator())

        let aboutItem = NSMenuItem(
            title: t("关于 TodoBar", "About TodoBar"),
            action: #selector(showAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        contextMenu.addItem(aboutItem)

        contextMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: t("退出 TodoBar", "Quit TodoBar"),
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        contextMenu.addItem(quitItem)
    }

    @objc private func openPanelFromMenu() {
        revealPanelAction(page: .tasks)
    }

    @objc private func openPomodoroFromMenu() {
        revealPanelAction(page: .pomodoro)
    }

    @objc private func showAbout() {
        let panel = self.aboutPanel ?? makeAboutPanel()
        self.aboutPanel = panel
        if panel.isVisible {
            panel.orderOut(nil)
            removeMonitorsIfIdle()
            return
        }
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        installMonitorsIfNeeded()
    }

    @objc private func showSettings() {
        hidePanel()
        settingsController.show()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func t(_ chinese: String, _ english: String) -> String {
        LanguageSettings.shared.text(chinese, english)
    }
}

/// 菜单栏面板的宿主视图
private struct MenuPanelHostView: View {
    let store: TaskStore
    let widgetController: DesktopWidgetController

    var body: some View {
        PanelContentView(session: widgetController.session, widget: widgetController)
            .environmentObject(store)
    }
}

/// 关于窗口：应用信息 + 可点击跳转的仓库链接
