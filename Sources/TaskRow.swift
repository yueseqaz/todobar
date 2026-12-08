// [INPUT]: 依赖 TodoItem、TaskStore 与语言设置提供任务状态
// [OUTPUT]: 提供 TaskRow、TodayProgressBadge
// [POS]: Sources 中的任务行操作与当天完成进度
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

struct TaskRow: View {
    @EnvironmentObject private var taskStore: TaskStore
    @ObservedObject private var languageSettings = LanguageSettings.shared
    let item: TodoItem
    let onEdit: () -> Void
    var compactCompletedStyle = false
    @State private var isHovering = false
    @FocusState private var statusActionFocused: Bool

    private var statusActionVisible: Bool { isHovering || statusActionFocused }

    private var statusActionLabel: String {
        item.isCompleted ? t("恢复", "Restore") : t("完成", "Complete")
    }

    private var dueDescription: (text: String, color: Color)? {
        guard let dueDate = item.dueDate else { return nil }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dueDay = calendar.startOfDay(for: dueDate)
        let days = calendar.dateComponents([.day], from: today, to: dueDay).day ?? 0

        if days < 0 { return (t("已推迟 \(-days) 天", "Overdue \(-days) days"), .red) }

        if days == 0 {
            let endOfToday = calendar.date(byAdding: .day, value: 1, to: today) ?? Date()
            let remainingSeconds = max(0, endOfToday.timeIntervalSinceNow)
            let remainingHours = max(1, Int(ceil(remainingSeconds / 3_600)))
            return (t("还剩 \(remainingHours) 小时", "\(remainingHours) hours left"), .blue)
        }

        return (t("还有 \(days) 天", "\(days) days left"), .blue)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(item.isCompleted ? .secondary : .primary)
                        .strikethrough(item.isCompleted, color: .secondary.opacity(0.7))
                        .lineLimit(2)

                    if !item.isCompleted {
                        HStack(spacing: 7) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(item.priority.color)
                                    .frame(width: 6, height: 6)
                                Text(item.priority.priorityLabel(in: languageSettings.language))
                            }
                            .foregroundStyle(.secondary)

                            if let dueDescription {
                                Label(dueDescription.text, systemImage: "calendar")
                                    .foregroundStyle(dueDescription.color)
                            }
                        }
                        .font(.system(size: 10.5, weight: .medium))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t("点击编辑待办", "Click to edit task"))
            .accessibilityLabel(t("编辑：\(item.title)", "Edit: \(item.title)"))
            .accessibilityAction(named: Text(statusActionLabel)) { taskStore.toggle(item) }

            Button {
                taskStore.toggle(item)
            } label: {
                Text(statusActionLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .focused($statusActionFocused)
            // Reserve the action's width so revealing it never shifts the title.
            .opacity(statusActionVisible ? 1 : 0)
            .allowsHitTesting(statusActionVisible)
            .help(item.isCompleted ? t("恢复未完成", "Mark as incomplete") : t("标记为完成", "Mark as complete"))
            .accessibilityLabel(item.isCompleted ? t("恢复：\(item.title)", "Restore: \(item.title)") : t("完成：\(item.title)", "Complete: \(item.title)"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, compactCompletedStyle ? 7 : 8)
        .background(
            item.isCompleted
                ? Color.primary.opacity(0.02)
                : (isHovering ? Color.primary.opacity(0.09) : Color.primary.opacity(0.04)),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .animation(.easeInOut(duration: 0.15), value: isHovering)
        .animation(.easeInOut(duration: 0.15), value: statusActionFocused)
        .onHover { isHovering = $0 }
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.03), lineWidth: 1)
        }
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}

struct TodayProgressBadge: View {
    let done: Int
    let total: Int
    @ObservedObject private var languageSettings = LanguageSettings.shared

    private var progress: Double {
        total == 0 ? 0 : Double(done) / Double(total)
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(LinearGradient(colors: [.blue, .cyan], startPoint: .leading, endPoint: .trailing))
                    .frame(width: total == 0 ? 0 : max(5, 56 * progress))
            }
            .frame(width: 56, height: 5)

            Text("\(done)/\(total)")
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .animation(.snappy(duration: 0.3), value: progress)
        .accessibilityLabel(t("今天完成 \(done) / \(total) 项", "Completed \(done) of \(total) today"))
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}
