// [INPUT]: 依赖 PomodoroSession、UserDefaults 与 Combine
// [OUTPUT]: 提供 PanelPage、PanelSession 与 PanelMetrics
// [POS]: 菜单栏与桌面面板共用的页面和计时所有者
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import AppKit
import Combine
import Foundation

enum PanelPage: String, CaseIterable {
    case tasks
    case pomodoro
}

enum PanelMetrics {
    static let size = NSSize(width: 360, height: 460)
    static let cornerRadius: CGFloat = 22
}

@MainActor
final class PanelSession: ObservableObject {
    private static let pageKey = "TodoBar.panel.page"
    private let defaults: UserDefaults
    let pomodoro: PomodoroSession

    @Published private(set) var page: PanelPage

    init(defaults: UserDefaults = .standard, pomodoro: PomodoroSession? = nil) {
        self.defaults = defaults
        self.pomodoro = pomodoro ?? PomodoroSession(defaults: defaults)
        page = PanelPage(rawValue: defaults.string(forKey: Self.pageKey) ?? "") ?? .tasks
    }

    func show(_ page: PanelPage) {
        guard self.page != page else { return }
        self.page = page
        defaults.set(page.rawValue, forKey: Self.pageKey)
    }
}
