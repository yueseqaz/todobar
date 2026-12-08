// [INPUT]: 依赖 提醒设置、任务存储与 AppKit 提供定时浮层
// [OUTPUT]: 提供 ReminderDeliveryHistory、EveningReminderController、EveningReminderView
// [POS]: Sources 中的提醒投递去重、唤醒补发与延后
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

enum LegacyNotificationCleaner {
    private static let identifierPrefix = "local.todobar.reminder."

    static func clearTodoBarNotifications() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let identifiers = requests
                .map(\.identifier)
                .filter { $0.hasPrefix(identifierPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            center.removeDeliveredNotifications(withIdentifiers: identifiers)
        }
    }
}

/// Persist delivery per local day and time, not just once per day.
final class ReminderDeliveryHistory {
    private let defaults: UserDefaults
    private let key = "TodoBar.reminders.handledSlots"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    @discardableResult
    func consumeLatest(_ times: [ReminderTime], at now: Date, calendar: Calendar = .current) -> Bool {
        let due = ReminderSchedule.dueTimes(times, at: now, calendar: calendar)
        guard let latest = due.last else { return false }
        let prefix = ReminderSchedule.dayKey(at: now, calendar: calendar) + ":"
        var handled = Set((defaults.stringArray(forKey: key) ?? []).filter { $0.hasPrefix(prefix) })
        let shouldDeliver = !handled.contains(prefix + String(latest.minuteOfDay))
        // After sleep or launch, deliver only the latest missed slot, never a burst.
        due.forEach { handled.insert(prefix + String($0.minuteOfDay)) }
        defaults.set(handled.sorted(), forKey: key)
        return shouldDeliver
    }
}

@MainActor
final class EveningReminderController {
    private weak var taskStore: TaskStore?
    private let settings: ReminderSettings
    private let history: ReminderDeliveryHistory
    private var subscriptions = Set<AnyCancellable>()
    private var scheduleTimer: Timer?
    private var snoozeTimer: Timer?
    private var panel: NSPanel?

    var nextScheduledReminder: Date? {
        scheduleTimer?.isValid == true ? scheduleTimer?.fireDate : nil
    }

    deinit {
        scheduleTimer?.invalidate()
        snoozeTimer?.invalidate()
    }

    init(settings: ReminderSettings, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.history = ReminderDeliveryHistory(defaults: defaults)
    }

    func configure(with taskStore: TaskStore) {
        guard self.taskStore == nil else { return }
        self.taskStore = taskStore
        Publishers.CombineLatest(settings.$times, settings.$isEnabled)
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.snoozeTimer?.invalidate()
                self.dismiss()
                // Editing a past time does not immediately interrupt the user.
                if self.settings.isEnabled {
                    self.history.consumeLatest(self.settings.times, at: Date())
                }
                self.scheduleNextCheck()
            }
            .store(in: &subscriptions)

        let clockEvents = [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged]
        for name in clockEvents {
            NotificationCenter.default.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refreshSchedule() }
                .store(in: &subscriptions)
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSchedule() }
            .store(in: &subscriptions)
        refreshSchedule()
    }

    func handleTaskChange(_ tasks: [TodoItem]) {
        guard panel?.isVisible == true else { return }
        let remainingTasks = dueTodayTasks(from: tasks)
        if remainingTasks.isEmpty {
            dismiss()
        } else {
            updatePanel(tasks: remainingTasks)
        }
    }

    private func refreshSchedule() {
        if let taskStore { handleTaskChange(taskStore.tasks) }
        presentReminderIfNeeded()
        scheduleNextCheck()
    }

    private func scheduleNextCheck(from now: Date = Date()) {
        scheduleTimer?.invalidate()
        guard settings.isEnabled,
              let target = ReminderSchedule.nextDate(settings.times, after: now) else { return }
        scheduleTimer = Timer(fire: target, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshSchedule() }
        }
        if let scheduleTimer { RunLoop.main.add(scheduleTimer, forMode: .common) }
    }

    private func presentReminderIfNeeded() {
        guard settings.isEnabled, let taskStore,
              history.consumeLatest(settings.times, at: Date()) else { return }
        let tasks = dueTodayTasks(from: taskStore.tasks)
        guard !tasks.isEmpty else { return }
        snoozeTimer?.invalidate()
        show(tasks: tasks)
    }

    private func dueTodayTasks(from tasks: [TodoItem]) -> [TodoItem] {
        let calendar = Calendar.current
        return tasks.filter { item in
            guard !item.isCompleted, let dueDate = item.dueDate else { return false }
            return calendar.isDate(dueDate, inSameDayAs: Date())
        }
    }

    private func show(tasks: [TodoItem]) {
        if panel == nil {
            panel = makePanel()
        }

        updatePanel(tasks: tasks)
        guard let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.center()
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 410, height: 300),
            styleMask: [.titled, .fullSizeContentView, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        return panel
    }

    private func updatePanel(tasks: [TodoItem]) {
        panel?.contentView = NSHostingView(rootView: EveningReminderView(
            tasks: tasks,
            onLater: { [weak self] in self?.snooze() },
            onDismiss: { [weak self] in self?.dismiss() }
        ))
    }

    private func snooze() {
        dismiss()
        snoozeTimer?.invalidate()
        snoozeTimer = Timer.scheduledTimer(withTimeInterval: 1_800, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.settings.isEnabled, let taskStore = self.taskStore else { return }
                let tasks = self.dueTodayTasks(from: taskStore.tasks)
                guard !tasks.isEmpty else { return }
                self.show(tasks: tasks)
            }
        }
    }

    private func dismiss() {
        panel?.orderOut(nil)
    }
}

struct EveningReminderView: View {
    let tasks: [TodoItem]
    let onLater: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var languageSettings = LanguageSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("今日待办清单", "Today’s to-do list"))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text(t("今天还有 \(tasks.count) 件待办没有完成", "You still have \(tasks.count) tasks due today"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(tasks.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }

            ScrollView(showsIndicators: tasks.count > 4) {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(tasks) { task in
                        HStack(spacing: 9) {
                            Circle()
                                .fill(task.priority.color)
                                .frame(width: 6, height: 6)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(task.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(2)
                                Text(t("今天到期 · 尚未完成", "Due today · Not completed"))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.03), lineWidth: 1)
                        }
                    }
                }
            }
            .frame(maxHeight: 214)

            HStack {
                Button(t("30 分钟后再提醒", "Remind me in 30 min")) { onLater() }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .buttonStyle(.plain)
                Spacer()
                Button(t("知道了", "Got it")) { onDismiss() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 410)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.25), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        }
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}
