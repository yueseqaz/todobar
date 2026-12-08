// [INPUT]: 依赖 Foundation 与 Combine 提供偏好存储和日期计算
// [OUTPUT]: 提供 ReminderTime、ReminderSettings、ReminderSchedule
// [POS]: Sources 中的提醒时间与调度计算
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

struct ReminderTime: Codable, Equatable, Identifiable {
    let id: UUID
    var minuteOfDay: Int

    init(id: UUID = UUID(), minuteOfDay: Int) {
        self.id = id
        self.minuteOfDay = minuteOfDay
    }

    func date(on day: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: day) ?? day
    }
}

final class ReminderSettings: ObservableObject {
    private let defaults: UserDefaults
    private static let timesKey = "TodoBar.reminders.times"
    private static let enabledKey = "TodoBar.reminders.enabled"

    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.enabledKey) }
    }
    @Published private(set) var times: [ReminderTime]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        let saved = defaults.data(forKey: Self.timesKey)
            .flatMap { try? JSONDecoder().decode([ReminderTime].self, from: $0) } ?? []
        var minutes = Set<Int>()
        var ids = Set<UUID>()
        let valid = saved.filter {
            (0..<1440).contains($0.minuteOfDay) && minutes.insert($0.minuteOfDay).inserted && ids.insert($0.id).inserted
        }.sorted { $0.minuteOfDay < $1.minuteOfDay }
        times = valid.isEmpty ? [ReminderTime(minuteOfDay: 900), ReminderTime(minuteOfDay: 1260)] : valid
    }

    @discardableResult
    func update(id: UUID, minuteOfDay: Int) -> Bool {
        guard (0..<1440).contains(minuteOfDay),
              let index = times.firstIndex(where: { $0.id == id }),
              !times.contains(where: { $0.id != id && $0.minuteOfDay == minuteOfDay }) else { return false }
        var updated = times
        updated[index].minuteOfDay = minuteOfDay
        save(updated)
        return true
    }

    func addTime() {
        let used = Set(times.map(\.minuteOfDay))
        let start = ((times.last?.minuteOfDay ?? 840) + 60) % 1440
        guard let minute = (0..<1440).map({ (start + $0) % 1440 }).first(where: { !used.contains($0) }) else { return }
        save(times + [ReminderTime(minuteOfDay: minute)])
    }

    func remove(id: UUID) {
        guard times.count > 1 else { return }
        save(times.filter { $0.id != id })
    }

    private func save(_ updated: [ReminderTime]) {
        times = updated.sorted { $0.minuteOfDay < $1.minuteOfDay }
        if let data = try? JSONEncoder().encode(times) {
            defaults.set(data, forKey: Self.timesKey)
        }
    }
}

enum ReminderSchedule {
    static func dueTimes(_ times: [ReminderTime], at now: Date, calendar: Calendar = .current) -> [ReminderTime] {
        times.filter { $0.date(on: now, calendar: calendar) <= now }
            .sorted { $0.minuteOfDay < $1.minuteOfDay }
    }

    static func nextDate(_ times: [ReminderTime], after now: Date, calendar: Calendar = .current) -> Date? {
        times.compactMap { time in
            calendar.nextDate(
                after: now,
                matching: DateComponents(hour: time.minuteOfDay / 60, minute: time.minuteOfDay % 60, second: 0),
                matchingPolicy: .nextTime,
                repeatedTimePolicy: .first
            )
        }.min()
    }

    static func dayKey(at now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.era, .year, .month, .day], from: now)
        return "\(parts.era ?? 0)-\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
