// [INPUT]: 依赖 桌面控制器、提醒设置与语言设置提供偏好
// [OUTPUT]: 提供 SettingsWindowController、TodoBarSettingsView、ReminderTimeInput
// [POS]: Sources 中的独立设置窗口与分段时间输入
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

@MainActor
final class SettingsWindowController {
    private let widget: DesktopWidgetController
    private let reminders: ReminderSettings
    private var window: NSWindow?

    init(widget: DesktopWidgetController, reminders: ReminderSettings) {
        self.widget = widget
        self.reminders = reminders
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 700),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered, defer: false
            )
            window.title = "TodoBar"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: TodoBarSettingsView(widget: widget, reminders: reminders))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct BlueSwitchStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            ZStack {
                Capsule().fill(configuration.isOn ? Color.blue : Color.primary.opacity(0.18))
                Circle().fill(.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                    .offset(x: configuration.isOn ? 8 : -8)
            }
            .frame(width: 36, height: 20)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private final class ReminderTimeSegmentField: NSTextField {
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        selectText(nil)
    }
}

/// Separate editable segments give predictable HH -> mm keyboard navigation.
final class ReminderTimeControl: NSView, NSTextFieldDelegate {
    let hourField: NSTextField = ReminderTimeSegmentField()
    let minuteField: NSTextField = ReminderTimeSegmentField()
    private(set) var minuteOfDay = 0
    var onChange: (Int) -> Bool = { _ in true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        for field in [hourField, minuteField] {
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.alignment = .center
            field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            field.delegate = self
            addSubview(field)
        }
        hourField.frame = NSRect(x: 7, y: 4, width: 25, height: 18)
        minuteField.frame = NSRect(x: 40, y: 4, width: 25, height: 18)
        hourField.nextKeyView = minuteField
        displayValue()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: 72, height: 26) }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()
        (":" as NSString).draw(at: NSPoint(x: 33, y: 5), withAttributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor
        ])
    }

    func update(minuteOfDay: Int, isEnabled: Bool) {
        hourField.isEnabled = isEnabled
        minuteField.isEnabled = isEnabled
        // SwiftUI updates must not overwrite a partially entered segment.
        guard hourField.currentEditor() == nil && minuteField.currentEditor() == nil else { return }
        self.minuteOfDay = minuteOfDay
        displayValue()
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        (notification.object as? NSTextField)?.currentEditor()?.selectAll(nil)
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let digits = String(field.stringValue.filter { $0 >= "0" && $0 <= "9" }.prefix(2))
        if field.stringValue != digits { field.stringValue = digits }
        guard digits.count == 2, let number = Int(digits) else { return }
        if field === hourField && number < 24 {
            window?.makeFirstResponder(minuteField)
            minuteField.selectText(nil)
        } else if field === minuteField && number < 60 {
            commit()
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        // Moving between segments is not a submission of the intermediate time.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hourField.currentEditor() == nil && self.minuteField.currentEditor() == nil else { return }
            self.commit()
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commit()
            window?.makeFirstResponder(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            displayValue()
            window?.makeFirstResponder(nil)
            return true
        }
        return false
    }

    private func commit() {
        guard let hour = Int(hourField.stringValue), (0..<24).contains(hour),
              let minute = Int(minuteField.stringValue), (0..<60).contains(minute) else {
            displayValue()
            return
        }
        let value = hour * 60 + minute
        if value != minuteOfDay && onChange(value) { minuteOfDay = value }
        displayValue()
    }

    private func displayValue() {
        hourField.stringValue = String(format: "%02d", minuteOfDay / 60)
        minuteField.stringValue = String(format: "%02d", minuteOfDay % 60)
    }
}

struct ReminderTimeInput: NSViewRepresentable {
    let minuteOfDay: Int
    let onChange: (Int) -> Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> ReminderTimeControl { ReminderTimeControl(frame: .zero) }

    func updateNSView(_ view: ReminderTimeControl, context: Context) {
        view.onChange = onChange
        view.hourField.setAccessibilityLabel(LanguageSettings.shared.text("提醒小时，24 小时制", "Reminder hour, 24-hour time"))
        view.minuteField.setAccessibilityLabel(LanguageSettings.shared.text("提醒分钟", "Reminder minute"))
        view.update(minuteOfDay: minuteOfDay, isEnabled: isEnabled)
    }
}

struct TodoBarSettingsView: View {
    @ObservedObject var widget: DesktopWidgetController
    @ObservedObject var reminders: ReminderSettings
    @ObservedObject private var language = LanguageSettings.shared
    @State private var duplicateTime = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(t("设置", "Settings"))
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                    Text(t("按你的节奏，安排每一天。", "Make room for your daily rhythm."))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }

                section(t("待办提醒", "Daily reminders")) {
                    VStack(spacing: 0) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t("今日待办清单", "Today's to-do list")).fontWeight(.medium)
                                Text(reminders.isEnabled
                                     ? t("每天提醒 \(reminders.times.count) 次", "\(reminders.times.count) reminders per day")
                                     : t("已暂停提醒，时间设置会保留", "Paused. Your times are saved."))
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle(t("开启提醒", "Enable reminders"), isOn: $reminders.isEnabled)
                                .labelsHidden().toggleStyle(BlueSwitchStyle())
                        }
                        .padding(14)
                        Divider().padding(.horizontal, 14)
                        VStack(spacing: 9) {
                            ForEach(Array(reminders.times.enumerated()), id: \.element.id) { index, time in
                                HStack {
                                    Text(t("第 \(index + 1) 次", "Reminder \(index + 1)"))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    ReminderTimeInput(minuteOfDay: time.minuteOfDay) { minute in
                                        let accepted = reminders.update(id: time.id, minuteOfDay: minute)
                                        duplicateTime = !accepted
                                        return accepted
                                    }
                                    .frame(width: 72, height: 26)
                                    Button { reminders.remove(id: time.id) } label: {
                                        Image(systemName: "minus").font(.system(size: 11, weight: .medium))
                                            .frame(width: 26, height: 26).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain).foregroundStyle(.secondary)
                                    .disabled(reminders.times.count == 1)
                                    .help(t("移除此时间", "Remove this time"))
                                    .accessibilityLabel(t("移除此提醒时间", "Remove reminder time"))
                                }
                            }
                            HStack {
                                Button { reminders.addTime() } label: {
                                    Label(t("添加提醒时间", "Add reminder time"), systemImage: "plus")
                                        .font(.system(size: 11, weight: .medium))
                                        .padding(.horizontal, 10).padding(.vertical, 7)
                                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain).disabled(reminders.times.count == 1440)
                                Spacer()
                            }
                            .padding(.top, 3)
                        }
                        .padding(14)
                        .disabled(!reminders.isEnabled)
                        .opacity(reminders.isEnabled ? 1 : 0.45)
                    }
                }
                Text(t("仅提醒今天到期且未完成的事项；没有待办时不打扰。请保持 TodoBar 运行。", "Only unfinished tasks due today appear. No tasks, no interruption. Keep TodoBar running."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.top, -14)

                section(t("桌面小组件", "Desktop widget")) {
                    VStack(spacing: 14) {
                        HStack {
                            Text(t("常驻桌面", "Pin to desktop"))
                            Spacer()
                            Toggle(t("常驻桌面", "Pin to desktop"), isOn: Binding(get: { widget.isEnabled }, set: { widget.setEnabled($0) }))
                                .labelsHidden().toggleStyle(BlueSwitchStyle())
                        }
                        Divider()
                        HStack {
                            Text(t("显示屏幕", "Displays"))
                            Spacer()
                            Picker(t("显示屏幕", "Displays"), selection: Binding(get: { widget.displayMode }, set: { widget.setDisplayMode($0) })) {
                                Text(t("仅主屏幕", "Main display")).tag(DesktopWidgetController.DisplayMode.mainDisplay)
                                Text(t("所有屏幕", "All displays")).tag(DesktopWidgetController.DisplayMode.allDisplays)
                            }
                            .labelsHidden().frame(width: 165)
                        }
                        .disabled(!widget.isEnabled)
                        HStack {
                            Text(t("停靠侧边", "Dock side"))
                            Spacer()
                            Picker(t("停靠侧边", "Dock side"), selection: Binding(get: { widget.currentSide }, set: { widget.snap(to: $0) })) {
                                Text(t("左侧", "Left")).tag(WidgetSide.left)
                                Text(t("右侧", "Right")).tag(WidgetSide.right)
                            }
                            .labelsHidden().pickerStyle(.segmented).frame(width: 165)
                        }
                        .disabled(!widget.isEnabled)
                    }
                    .padding(14)
                }

                section(t("通用", "General")) {
                    VStack(spacing: 14) {
                        HStack {
                            Text(t("界面语言", "Language"))
                            Spacer()
                            Picker(t("界面语言", "Language"), selection: $language.language) {
                                ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                            }
                            .labelsHidden().frame(width: 165)
                        }
                        Divider()
                        HStack {
                            Text(t("快速新建", "Quick capture"))
                            Spacer()
                            Text("⌥ ⌘ T").foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                }
                Text(t("所有更改自动保存", "Changes are saved automatically"))
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            .font(.system(size: 12))
            .padding(24)
        }
        .frame(width: 480, height: 700)
        .background { GlassEffectView(material: .sidebar) }
        .tint(.primary)
        .environment(\.locale, language.language.locale)
        .alert(t("这个时间已存在", "Time already added"), isPresented: $duplicateTime) {
            Button(t("知道了", "Got it"), role: .cancel) {}
        } message: {
            Text(t("请选择另一个时间，同一时间只提醒一次。", "Choose another time. Each time only needs one reminder."))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            content()
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11))
                .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(Color.primary.opacity(0.03), lineWidth: 1) }
        }
    }

    private func t(_ chinese: String, _ english: String) -> String { language.text(chinese, english) }
}
