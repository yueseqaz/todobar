// [INPUT]: 依赖 Foundation、Combine 与 SwiftUI 提供存储和优先级颜色
// [OUTPUT]: 提供 TodoItem、TaskPriority、InlineTaskDraft 与 TaskStore
// [POS]: Sources 中的待办模型、日期分组与本地 JSON 存储
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

struct TodoItem: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var priority: TaskPriority
    var dueDate: Date?
    var isCompleted: Bool
    let createdAt: Date
    var completedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        priority: TaskPriority = .medium,
        dueDate: Date? = nil,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.priority = priority
        self.dueDate = dueDate
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
    }
}

enum InlineTaskSchedule: Equatable {
    case today
    case tomorrow
    case custom(Date)
    case unscheduled

    func dueDate(relativeTo now: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch self {
        case .today:
            return calendar.startOfDay(for: now)
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        case .custom(let date):
            return calendar.startOfDay(for: date)
        case .unscheduled:
            return nil
        }
    }
}

struct InlineTaskDraft: Equatable {
    var title = ""
    var priority: TaskPriority = .medium
    var schedule: InlineTaskSchedule = .today

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSubmit: Bool { !trimmedTitle.isEmpty }

    init(title: String = "", priority: TaskPriority = .medium, schedule: InlineTaskSchedule = .today) {
        self.title = title
        self.priority = priority
        self.schedule = schedule
    }

    init(item: TodoItem) {
        title = item.title
        priority = item.priority
        schedule = item.dueDate.map { .custom($0) } ?? .unscheduled
    }
}

enum TaskPriority: String, CaseIterable, Codable, Identifiable {
    case high
    case medium
    case low

    var id: String { rawValue }

    var title: String {
        switch self {
        case .high: return "高"
        case .medium: return "中"
        case .low: return "低"
        }
    }

    func title(in language: AppLanguage) -> String {
        guard language == .english else { return title }
        switch self {
        case .high: return "High"
        case .medium: return "Medium"
        case .low: return "Low"
        }
    }

    func priorityLabel(in language: AppLanguage) -> String {
        language == .english ? "\(title(in: language)) priority" : "\(title)优先级"
    }

    func subtitle(in language: AppLanguage) -> String {
        guard language == .english else {
            switch self {
            case .high: return "尽快处理"
            case .medium: return "正常安排"
            case .low: return "有空再做"
            }
        }
        switch self {
        case .high: return "Handle soon"
        case .medium: return "Normal pace"
        case .low: return "When you're free"
        }
    }

    var color: Color {
        switch self {
        case .high: return .red
        case .medium: return .orange
        case .low: return .blue
        }
    }

    var symbol: String {
        switch self {
        case .high: return "exclamationmark.2"
        case .medium: return "minus"
        case .low: return "arrow.down"
        }
    }
}

@MainActor
final class TaskStore: ObservableObject {
    @Published private(set) var tasks: [TodoItem] = []
    // Share the unsent draft across panel rebuilds, collapse/expand, and editing.
    @Published var inlineDraft = InlineTaskDraft()
    var onTasksChanged: (([TodoItem]) -> Void)?

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileManager: FileManager = .default) {
        let supportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let appDirectory = supportDirectory.appendingPathComponent("TodoBar", isDirectory: true)
        self.fileURL = appDirectory.appendingPathComponent("tasks.json")

        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601

        do {
            try fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: true)
        } catch {
            NSLog("TodoBar: unable to prepare application support directory: \(error.localizedDescription)")
        }

        load()
    }

    var remainingCount: Int {
        tasks.lazy.filter { !$0.isCompleted }.count
    }

    var completedTasks: [TodoItem] {
        tasks
            .filter(\.isCompleted)
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }

    var openTasks: [TodoItem] {
        tasks
            .filter { !$0.isCompleted }
            .sorted(by: TaskStore.openTaskOrder)
    }

    var progress: Double {
        guard !tasks.isEmpty else { return 0 }
        return Double(tasks.filter(\.isCompleted).count) / Double(tasks.count)
    }

    /// 今天已完成：completedAt 在今天的任务
    var completedTodayCount: Int {
        let calendar = Calendar.current
        return tasks.filter { item in
            guard item.isCompleted, let completedAt = item.completedAt else { return false }
            return calendar.isDateInToday(completedAt)
        }.count
    }

    /// 今天待完成：到期日是今天或未安排日期的未完成任务（与面板“当天待完成”分组一致）
    var todayOpenCount: Int {
        let calendar = Calendar.current
        return tasks.filter { item in
            guard !item.isCompleted else { return false }
            guard let dueDate = item.dueDate else { return true }
            return calendar.isDateInToday(dueDate)
        }.count
    }

    /// 今日进度基数 = 今天已完成 + 今天待完成
    var todayScopeTotal: Int {
        completedTodayCount + todayOpenCount
    }

    func add(title: String, priority: TaskPriority, dueDate: Date?) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        tasks.append(TodoItem(title: trimmedTitle, priority: priority, dueDate: dueDate))
        save()
    }

    @discardableResult
    func submitInlineDraft() -> Bool {
        guard inlineDraft.canSubmit else { return false }
        add(title: inlineDraft.trimmedTitle, priority: inlineDraft.priority, dueDate: inlineDraft.schedule.dueDate())
        inlineDraft = InlineTaskDraft()
        return true
    }

    @discardableResult
    func saveInlineEdit(id: UUID, draft: InlineTaskDraft) -> Bool {
        guard draft.canSubmit, let item = tasks.first(where: { $0.id == id }) else { return false }
        let dueDate = draft.schedule.dueDate()
        guard item.title != draft.trimmedTitle || item.priority != draft.priority || item.dueDate != dueDate else { return true }
        update(item, title: draft.trimmedTitle, priority: draft.priority, dueDate: dueDate)
        return true
    }

    func toggle(_ item: TodoItem) {
        guard let index = tasks.firstIndex(where: { $0.id == item.id }) else { return }
        tasks[index].isCompleted.toggle()
        tasks[index].completedAt = tasks[index].isCompleted ? Date() : nil
        save()
    }

    func updatePriority(_ item: TodoItem, to priority: TaskPriority) {
        guard let index = tasks.firstIndex(where: { $0.id == item.id }) else { return }
        tasks[index].priority = priority
        save()
    }

    func updateDueDate(_ item: TodoItem, to dueDate: Date?) {
        guard let index = tasks.firstIndex(where: { $0.id == item.id }) else { return }
        tasks[index].dueDate = dueDate
        save()
    }

    func update(_ item: TodoItem, title: String, priority: TaskPriority, dueDate: Date?) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, let index = tasks.firstIndex(where: { $0.id == item.id }) else { return }
        tasks[index].title = trimmedTitle
        tasks[index].priority = priority
        tasks[index].dueDate = dueDate
        save()
    }

    func delete(_ item: TodoItem) {
        tasks.removeAll { $0.id == item.id }
        save()
    }

    func clearCompleted() {
        tasks.removeAll(where: \.isCompleted)
        save()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }

        do {
            tasks = try decoder.decode([TodoItem].self, from: Data(contentsOf: fileURL))
        } catch {
            NSLog("TodoBar: unable to load saved tasks: \(error.localizedDescription)")
        }
    }

    private func save() {
        do {
            let data = try encoder.encode(tasks)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("TodoBar: unable to save tasks: \(error.localizedDescription)")
        }
        onTasksChanged?(tasks)
    }

    private static func openTaskOrder(_ lhs: TodoItem, _ rhs: TodoItem) -> Bool {
        switch (lhs.dueDate, rhs.dueDate) {
        case let (left?, right?) where left != right:
            return left < right
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        default:
            if lhs.priority != rhs.priority {
                return priorityRank(lhs.priority) > priorityRank(rhs.priority)
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private static func priorityRank(_ priority: TaskPriority) -> Int {
        switch priority {
        case .high: return 3
        case .medium: return 2
        case .low: return 1
        }
    }
}
