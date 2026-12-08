project: TodoBar - macOS 菜单栏待办与桌面面板
stack: Swift 5 语言模式 + SwiftUI + AppKit + Carbon + UserNotifications；macOS 13+；arm64

directory:
  Sources/: 原生应用、面板视图、任务存储与提醒
  Resources/: 应用元数据、图标与语言声明
  Tests/: Swift 回归测试与统一验证入口
  docs/screenshots/: 中英文界面示例
  .github/workflows/: macOS 构建与发布
config:
  build.sh: 编译全部 Swift 源码并生成临时签名应用
  Resources/Info.plist: 应用版本、系统要求与菜单栏运行声明
  Tests/run-widget-tests.sh: 结构检查与回归测试入口
  .gitignore: 排除构建产物
