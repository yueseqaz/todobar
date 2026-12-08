// [INPUT]: 依赖 PanelSession、桌面控制器与两个页面视图
// [OUTPUT]: 提供 PanelContentView 与 PanelControls
// [POS]: 所有面板共用的玻璃宿主与标题栏操作
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI

struct PanelContentView: View {
    @ObservedObject var session: PanelSession
    @ObservedObject var widget: DesktopWidgetController
    var panelID: UInt32? = nil
    var showsWidgetControls = false
    @ObservedObject private var language = LanguageSettings.shared

    var body: some View {
        Group {
            switch session.page {
            case .tasks:
                TodoPanelView(widget: widget, session: session, panelID: panelID, showsWidgetControls: showsWidgetControls)
            case .pomodoro:
                PomodoroPanelView(session: session, widget: widget, panelID: panelID, showsWidgetControls: showsWidgetControls)
            }
        }
        .frame(width: PanelMetrics.size.width, height: PanelMetrics.size.height)
        .glassSurface(cornerRadius: PanelMetrics.cornerRadius)
        .environment(\.locale, language.language.locale)
        .preferredColorScheme(nil)
    }
}

struct PanelControls: View {
    @ObservedObject var widget: DesktopWidgetController
    @ObservedObject var session: PanelSession
    var panelID: UInt32? = nil
    var showsWidgetControls = false
    let destination: PanelPage
    @ObservedObject private var language = LanguageSettings.shared

    private var switchTitle: String {
        destination == .pomodoro
            ? t("打开番茄钟", "Open Pomodoro")
            : t("打开待办", "Open tasks")
    }

    var body: some View {
        HStack(spacing: 8) {
            iconButton(destination == .pomodoro ? "clock" : "checklist", title: switchTitle) {
                session.show(destination)
            }

            if showsWidgetControls {
                iconButton("chevron.down.circle", title: t("收纳为侧边标签", "Collapse to edge tab")) {
                    if let panelID {
                        widget.setExpanded(false, for: panelID)
                    } else {
                        widget.setExpanded(false)
                    }
                }
            }

            iconButton(
                widget.isEnabled ? "pin.fill" : "pin",
                title: widget.isEnabled ? t("关闭桌面常驻", "Unpin from desktop") : t("常驻桌面", "Pin to desktop"),
                isHighlighted: widget.isEnabled
            ) {
                widget.toggleEnabled()
            }
        }
    }

    private func iconButton(_ symbol: String, title: String, isHighlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isHighlighted ? Color.blue : Color.secondary)
                .frame(width: 24, height: 24)
                .background(isHighlighted ? Color.blue.opacity(0.14) : Color.primary.opacity(0.05), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    private func t(_ chinese: String, _ english: String) -> String {
        language.text(chinese, english)
    }
}
