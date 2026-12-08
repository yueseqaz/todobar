// [INPUT]: 依赖 TaskStore、SwiftUI 与 AppKit 提供编辑与焦点
// [OUTPUT]: 提供 InlineInteractionSession 与原地新建编辑组件
// [POS]: Sources 中的待办输入、元数据弹层与外部点击边界
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

@MainActor
final class InlineInteractionSession: ObservableObject {
    private static let activeSessions = NSHashTable<InlineInteractionSession>.weakObjects()
    private let regions = NSHashTable<NSView>.weakObjects()
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var onOutside: (() -> Void)?
    private var generation = 0
    private(set) var isActive = false

    func register(_ view: NSView) { regions.add(view) }
    func unregister(_ view: NSView) { regions.remove(view) }

    static func containsPopupClick(for panel: NSWindow, at point: NSPoint) -> Bool {
        activeSessions.allObjects.contains { session in
            let views = session.regions.allObjects
            guard views.contains(where: { $0.window === panel }) else { return false }
            return views.contains { view in
                guard let window = view.window, window !== panel, window.isVisible else { return false }
                return window.frame.contains(point)
            }
        }
    }

    func start(onOutside: @escaping () -> Void) {
        stop()
        self.onOutside = onOutside
        isActive = true
        Self.activeSessions.add(self)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handlePointerDown(event)
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.dismiss() }
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.isActive else { return }
                if !self.regions.allObjects.contains(where: { $0.window?.isKeyWindow == true }) {
                    self.dismiss()
                }
            }
        }
    }

    func stop() {
        generation += 1
        isActive = false
        Self.activeSessions.remove(self)
        onOutside = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        localMonitor = nil
        globalMonitor = nil
        resignObserver = nil
    }

    func contains(_ event: NSEvent) -> Bool {
        guard let window = event.window else { return false }
        return regions.allObjects.contains { view in
            guard view.window === window, !view.isHiddenOrHasHiddenAncestor else { return false }
            return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
        }
    }

    func handlePointerDown(_ event: NSEvent) {
        if isActive && !contains(event) { dismiss() }
    }

    func requestFocus(_ action: @escaping () -> Void) {
        let expectedGeneration = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive, self.generation == expectedGeneration else { return }
            guard self.regions.allObjects.contains(where: { $0.window?.isKeyWindow == true }) else { return }
            action()
        }
    }

    func dismiss() {
        guard isActive else { return }
        let callback = onOutside
        stop()
        let expectedGeneration = generation
        // Do not consume the click or reflow the list before its target handles it.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == expectedGeneration else { return }
            callback?()
        }
    }

    deinit {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }
}

private struct InlineInteractionRegion: NSViewRepresentable {
    let session: InlineInteractionSession

    func makeNSView(context: Context) -> InlineInteractionRegionView {
        let view = InlineInteractionRegionView()
        session.register(view)
        view.session = session
        return view
    }

    func updateNSView(_ view: InlineInteractionRegionView, context: Context) {}

    static func dismantleNSView(_ view: InlineInteractionRegionView, coordinator: ()) {
        view.session?.unregister(view)
    }
}

private final class InlineInteractionRegionView: NSView {
    weak var session: InlineInteractionSession?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct InlineTaskComposer: View {
    @EnvironmentObject private var taskStore: TaskStore
    @ObservedObject private var languageSettings = LanguageSettings.shared
    let onActivate: () -> Void
    @State private var isExpanded = false
    @State private var isHovering = false

    var body: some View {
        Group {
            if isExpanded {
                InlineTaskInput(
                    draft: $taskStore.inlineDraft,
                    showsPlus: true,
                    submitTitle: t("添加", "Add"),
                    onActivate: onActivate,
                    onSubmit: { taskStore.submitInlineDraft() },
                    onEnd: { isExpanded = false }
                )
            } else {
                Button { isExpanded = true } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(taskStore.inlineDraft.title.isEmpty ? t("添加待办…", "Add a task…") : taskStore.inlineDraft.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(taskStore.inlineDraft.title.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .contentShape(Rectangle())
                    .background(Color.primary.opacity(isHovering ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.03), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(taskStore.inlineDraft.title.isEmpty ? t("新建待办", "New task") : t("继续编辑待办草稿", "Continue task draft"))
            }
        }
        .onHover { isHovering = $0 }
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}

struct InlineTaskEditor: View {
    @EnvironmentObject private var taskStore: TaskStore
    @ObservedObject private var languageSettings = LanguageSettings.shared
    let item: TodoItem
    let onActivate: () -> Void
    let onFinish: () -> Void
    @State private var draft: InlineTaskDraft
    @State private var didFinish = false

    init(item: TodoItem, onActivate: @escaping () -> Void, onFinish: @escaping () -> Void) {
        self.item = item
        self.onActivate = onActivate
        self.onFinish = onFinish
        _draft = State(initialValue: InlineTaskDraft(item: item))
    }

    var body: some View {
        InlineTaskInput(
            draft: $draft,
            showsPlus: false,
            submitTitle: languageSettings.text("保存", "Save"),
            onActivate: onActivate,
            onSubmit: { finish(); return false },
            onEnd: finish,
            onDelete: {
                didFinish = true
                taskStore.delete(item)
                onFinish()
            }
        )
        .onDisappear {
            // Switching rows or collapsing a window must not discard valid edits.
            if !didFinish { taskStore.saveInlineEdit(id: item.id, draft: draft) }
        }
    }

    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        taskStore.saveInlineEdit(id: item.id, draft: draft)
        onFinish()
    }
}

struct InlineTaskInput: View {
    @Binding var draft: InlineTaskDraft
    let showsPlus: Bool
    let submitTitle: String
    let onActivate: () -> Void
    let onSubmit: () -> Bool
    let onEnd: () -> Void
    var onDelete: (() -> Void)? = nil
    @ObservedObject private var languageSettings = LanguageSettings.shared
    @StateObject private var interaction = InlineInteractionSession()
    @State private var showsPriorityPicker = false
    @State private var showsDatePicker = false
    @State private var customDate = Date()
    @FocusState private var titleIsFocused: Bool

    private var scheduleLabel: String {
        switch draft.schedule {
        case .today: return t("今天", "Today")
        case .tomorrow: return t("明天", "Tomorrow")
        case .unscheduled: return t("不设日期", "No date")
        case .custom(let date):
            let format = Date.FormatStyle.dateTime.locale(languageSettings.language.locale)
            return Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
                ? date.formatted(format.month(.abbreviated).day())
                : date.formatted(format.year().month(.abbreviated).day())
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                if showsPlus {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                TextField(showsPlus ? t("添加待办…", "Add a task…") : t("待办内容", "Task title"), text: $draft.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .focused($titleIsFocused)
                    .onSubmit { submit() }
                    .onExitCommand { end() }
                    .accessibilityLabel(t("待办内容", "Task title"))
            }
            HStack(spacing: 8) {
                priorityButton
                dateButton
                Spacer(minLength: 0)
                if let onDelete {
                    Button(action: {
                        interaction.stop()
                        titleIsFocused = false
                        onDelete()
                    }) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t("删除事项", "Delete task"))
                }
                Button(submitTitle) { submit() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(draft.canSubmit ? .primary : .tertiary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .buttonStyle(.plain)
                    .disabled(!draft.canSubmit)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .background(InlineInteractionRegion(session: interaction))
        .onAppear {
            interaction.start(onOutside: end)
            onActivate()
            focusTitle()
        }
        .onDisappear {
            interaction.stop()
            titleIsFocused = false
        }
    }

    private var priorityButton: some View {
        Button { showsPriorityPicker = true } label: {
            optionLabel(draft.priority.priorityLabel(in: languageSettings.language))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t("选择优先级", "Choose priority"))
        .popover(isPresented: $showsPriorityPicker) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(TaskPriority.allCases) { option in
                    Button {
                        draft.priority = option
                        showsPriorityPicker = false
                        focusTitle()
                    } label: {
                        Text(option.priorityLabel(in: languageSettings.language))
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color.primary.opacity(draft.priority == option ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(7)
            .frame(width: 150)
            .background(InlineInteractionRegion(session: interaction))
        }
    }

    private var dateButton: some View {
        Button {
            customDate = draft.schedule.dueDate() ?? Date()
            showsDatePicker = true
        } label: {
            optionLabel(scheduleLabel)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t("选择日期", "Choose date"))
        .popover(isPresented: $showsDatePicker) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    quickDateButton(t("今天", "Today"), schedule: .today)
                    quickDateButton(t("明天", "Tomorrow"), schedule: .tomorrow)
                    quickDateButton(t("不设日期", "No date"), schedule: .unscheduled)
                }
                Divider()
                DatePicker(t("截止日期", "Due date"), selection: $customDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                HStack {
                    Spacer()
                    Button(t("确定", "Done")) { selectSchedule(.custom(customDate)) }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                }
            }
            .padding(14)
            .frame(width: 280)
            .environment(\.locale, languageSettings.language.locale)
            .background(InlineInteractionRegion(session: interaction))
        }
    }

    private func optionLabel(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 7, weight: .semibold))
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func quickDateButton(_ label: String, schedule: InlineTaskSchedule) -> some View {
        Button(label) { selectSchedule(schedule) }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .buttonStyle(.plain)
    }

    private func selectSchedule(_ schedule: InlineTaskSchedule) {
        draft.schedule = schedule
        showsDatePicker = false
        focusTitle()
    }

    private func focusTitle() {
        interaction.requestFocus { titleIsFocused = true }
    }

    private func end() {
        interaction.stop()
        titleIsFocused = false
        onEnd()
    }

    private func submit() {
        guard draft.canSubmit else { return }
        if onSubmit() {
            focusTitle()
        } else {
            interaction.stop()
            titleIsFocused = false
        }
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}
