// [INPUT]: 依赖 Carbon、快速收集与提醒控制器提供应用服务
// [OUTPUT]: 提供 TodoBarServices、GlobalHotKeyManager
// [POS]: Sources 中的全局快捷键与服务装配
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

@MainActor
final class TodoBarServices {
    private weak var taskStore: TaskStore?
    private let hotKeyManager = GlobalHotKeyManager()
    private let quickCaptureController = QuickCaptureController()
    private let eveningReminderController: EveningReminderController

    init(reminders: ReminderSettings) {
        eveningReminderController = EveningReminderController(settings: reminders)
    }
    private var isConfigured = false

    func configure(with taskStore: TaskStore) {
        guard !isConfigured else { return }
        isConfigured = true
        self.taskStore = taskStore

        quickCaptureController.configure(with: taskStore)
        hotKeyManager.start {
            self.quickCaptureController.toggle()
        }

        LegacyNotificationCleaner.clearTodoBarNotifications()
        eveningReminderController.configure(with: taskStore)
        taskStore.onTasksChanged = { [weak self] tasks in
            self?.eveningReminderController.handleTaskChange(tasks)
        }
    }
}

private let todoBarHotKeyHandler: EventHandlerUPP = { _, _, _ in
    DispatchQueue.main.async {
        GlobalHotKeyManager.sharedAction?()
    }
    return noErr
}

final class GlobalHotKeyManager {
    static var sharedAction: (() -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?

    func start(action: @escaping () -> Void) {
        guard hotKeyRef == nil else { return }
        GlobalHotKeyManager.sharedAction = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            todoBarHotKeyHandler,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        guard handlerStatus == noErr else {
            NSLog("TodoBar: unable to install global hot key handler (\(handlerStatus))")
            return
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x54424B31), id: 1)
        let modifierFlags = UInt32(optionKey | cmdKey)
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_ANSI_T),
            modifierFlags,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if registerStatus != noErr {
            NSLog("TodoBar: unable to register Option-Command-T (\(registerStatus))")
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventHandlerRef { RemoveEventHandler(eventHandlerRef) }
    }
}
