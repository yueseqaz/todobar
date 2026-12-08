// [INPUT]: 依赖 AppKit、任务存储、共享面板会话与应用服务
// [OUTPUT]: 提供 TodoBarMain 与 TodoBarModel
// [POS]: Sources 中的应用入口与对象装配根
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import AppKit
import Combine
import Foundation

@main
final class TodoBarMain: NSObject, NSApplicationDelegate {
    private var model: TodoBarModel?

    static func main() {
        let app = NSApplication.shared
        let delegate = TodoBarMain()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = TodoBarModel()
        self.model = model
        model.statusBarController.start()
    }
}


@MainActor
final class TodoBarModel: ObservableObject {
    let taskStore: TaskStore
    let panelSession: PanelSession
    let widgetController: DesktopWidgetController
    let statusBarController: StatusBarController
    private let services: TodoBarServices

    init() {
        let store = TaskStore()
        let reminders = ReminderSettings()
        let session = PanelSession()
        self.taskStore = store
        self.panelSession = session
        self.widgetController = DesktopWidgetController(taskStore: store, session: session)
        self.statusBarController = StatusBarController(taskStore: store, widgetController: widgetController, reminders: reminders)
        self.services = TodoBarServices(reminders: reminders)
        self.services.configure(with: store)

        DispatchQueue.main.async { [weak self] in
            self?.widgetController.restoreIfNeeded()
        }
    }
}
