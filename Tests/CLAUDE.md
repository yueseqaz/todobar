module: Tests/
level: L2
parent: /CLAUDE.md
members:
  check-architecture.py: 验证职责头、模块成员、父级链接与源码规模
  InlineTaskComposerTests.swift: 原地新建、默认日期与草稿持久化
  InlineTaskEditingTests.swift: 原地编辑、焦点与外部点击
  PanelSessionTests.swift: 页面切换、分秒输入边界与共享计时生命周期
  PomodoroSessionTests.swift: 截止计时、暂停恢复、阶段轮换与损坏快照验证
  QuickCaptureTests.swift: 快速收集窗口与提交反馈
  ReminderSettingsTests.swift: 提醒偏好、时间调度与投递去重
  ReminderTimeInputTests.swift: 小时分钟输入与自动选区
  WidgetEdgeTabTests.swift: 回归测试入口、边缘位置与鼠标拖动
  run-widget-tests.sh: 合并 Swift 源码并运行回归测试
[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
