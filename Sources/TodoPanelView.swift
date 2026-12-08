// [INPUT]: 依赖 TaskStore、桌面控制器与原地输入组件提供清单
// [OUTPUT]: 提供 TodoPanelView
// [POS]: Sources 中的待办面板的分组清单与标题栏
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

struct TodoPanelView: View {
    @EnvironmentObject private var taskStore: TaskStore
    @ObservedObject private var languageSettings = LanguageSettings.shared
    @ObservedObject var widget: DesktopWidgetController
    var panelID: UInt32? = nil
    var showsWidgetControls = false
    @State private var editingItemID: UUID?
    @State private var completedExpanded = false

    private var today: Date { Calendar.current.startOfDay(for: Date()) }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return t("早上好", "Good morning")
        case 12..<18: return t("下午好", "Good afternoon")
        default: return t("晚上好", "Good evening")
        }
    }

    private var headerDate: String {
        Date.now.formatted(.dateTime.locale(languageSettings.language.locale).month(.wide).day().weekday(.wide))
    }

    private var overdueTasks: [TodoItem] {
        taskStore.openTasks.filter { item in
            guard let dueDate = item.dueDate else { return false }
            return Calendar.current.startOfDay(for: dueDate) < today
        }
    }

    private var todayTasks: [TodoItem] {
        taskStore.openTasks.filter { item in
            guard let dueDate = item.dueDate else { return true }
            return Calendar.current.startOfDay(for: dueDate) == today
        }
    }

    private var upcomingTasks: [TodoItem] {
        taskStore.openTasks.filter { item in
            guard let dueDate = item.dueDate else { return false }
            return Calendar.current.startOfDay(for: dueDate) > today
        }
    }

    var body: some View {
        taskListPanel
            .frame(width: 360, height: 460)
            .glassSurface(cornerRadius: 22)
            .environment(\.locale, languageSettings.language.locale)
            .preferredColorScheme(nil)
    }

    private var taskListPanel: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 11)

            Divider().opacity(0.35)

            InlineTaskComposer(onActivate: focusInlineComposer)
                .padding(.horizontal, 13)
                .padding(.top, 13)
                .padding(.bottom, 10)

            Divider().opacity(0.2)

            // Keep the header and the new-task action fixed. Only this list
            // consumes mouse-wheel events, so the panel itself never drifts.
            ScrollView(showsIndicators: true) {
                VStack(alignment: .leading, spacing: 18) {
                    if taskStore.openTasks.isEmpty {
                        emptyState
                    } else {
                        if !overdueTasks.isEmpty {
                            taskSection(title: t("已推迟", "Overdue"), subtitle: t("优先处理", "Needs attention"), tasks: overdueTasks)
                        }

                        if !todayTasks.isEmpty {
                            taskSection(title: t("当天待完成", "Due today"), subtitle: t("今天内完成", "Finish today"), tasks: todayTasks)
                        }

                        if !upcomingTasks.isEmpty {
                            taskSection(title: t("未来待完成", "Upcoming"), subtitle: t("后续安排", "Planned ahead"), tasks: upcomingTasks)
                        }
                    }

                    if !taskStore.completedTasks.isEmpty {
                        completedSection
                    }
                }
                .padding(.horizontal, 13)
                .padding(.bottom, 2)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(greeting)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Text(headerDate)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            if showsWidgetControls {
                Button {
                    if let panelID {
                        widget.setExpanded(false, for: panelID)
                    } else {
                        widget.setExpanded(false)
                    }
                } label: {
                    Image(systemName: "chevron.down.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.05), in: Circle())
                }
                .buttonStyle(.plain)
                .help(t("收纳为侧边标签", "Collapse to edge tab"))
                .accessibilityLabel(t("收纳为侧边标签", "Collapse to edge tab"))
            }

            Button {
                widget.toggleEnabled()
            } label: {
                Image(systemName: widget.isEnabled ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(widget.isEnabled ? Color.blue : Color.secondary)
                    .frame(width: 22, height: 22)
                    .background(widget.isEnabled ? Color.blue.opacity(0.14) : Color.primary.opacity(0.05), in: Circle())
            }
            .buttonStyle(.plain)
            .help(t("桌面常驻小组件", "Pin to desktop"))
            .accessibilityLabel(t("桌面常驻小组件", "Pin to desktop"))

            TodayProgressBadge(done: taskStore.completedTodayCount, total: taskStore.todayScopeTotal)
                .help(t("今天的完成进度", "Today's completion progress"))
        }
    }

    private func focusInlineComposer() {
        guard showsWidgetControls else { return }
        if let panelID {
            widget.focusPanel(on: panelID)
        } else {
            widget.focusPanel()
        }
    }

    private func taskSection(title: String, subtitle: String, tasks: [TodoItem]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Text("\(tasks.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                Spacer()
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            VStack(spacing: 7) {
                ForEach(tasks) { item in
                    editableTaskRow(item)
                }
            }
        }
    }

    @ViewBuilder
    private func editableTaskRow(_ item: TodoItem, compactCompletedStyle: Bool = false) -> some View {
        if editingItemID == item.id {
            InlineTaskEditor(item: item, onActivate: focusInlineComposer, onFinish: {
                if editingItemID == item.id { editingItemID = nil }
            })
        } else {
            TaskRow(item: item, onEdit: { editingItemID = item.id }, compactCompletedStyle: compactCompletedStyle)
        }
    }

    private var completedSection: some View {
        DisclosureGroup(isExpanded: $completedExpanded) {
            VStack(spacing: 7) {
                ForEach(taskStore.completedTasks) { item in
                    editableTaskRow(item, compactCompletedStyle: true)
                }

                Button {
                    taskStore.clearCompleted()
                } label: {
                    Label(t("清除 \(taskStore.completedTasks.count) 项", "Clear \(taskStore.completedTasks.count) tasks"), systemImage: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Color.red.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 5)
                .accessibilityLabel(t("清除全部已完成任务", "Clear all completed tasks"))
            }
            .padding(.top, 9)
        } label: {
            HStack {
                Text(t("已完成", "Completed"))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Text("\(taskStore.completedTasks.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }
        }
        .tint(.secondary)
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(
                    LinearGradient(colors: [.indigo, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            Text(t("今天的清单很清爽", "Your list is clear today"))
                .font(.system(size: 15, weight: .bold, design: .rounded))
            Text(t("从上方快速记下一件想完成的事。", "Capture one thing you want to do above."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }

}
