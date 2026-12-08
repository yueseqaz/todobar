#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

python3 "$ROOT/Tests/check-architecture.py"
source "$ROOT/swift-environment.sh"

# Compile tests alongside the app types without launching the app's entry point.
for source in "$ROOT"/Sources/*.swift; do
  sed '/^@main$/d' "$source" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
done
cat "$ROOT/Tests/InlineTaskComposerTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
cat "$ROOT/Tests/InlineTaskEditingTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
cat "$ROOT/Tests/ReminderSettingsTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
cat "$ROOT/Tests/ReminderTimeInputTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
cat "$ROOT/Tests/QuickCaptureTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
cat "$ROOT/Tests/PomodoroSessionTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
cat "$ROOT/Tests/PanelSessionTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
cat "$ROOT/Tests/WidgetEdgeTabTests.swift" >> "$TEST_DIR/WidgetEdgeTabTests.swift"
"$SWIFTC" -swift-version 5 -parse-as-library \
  ${SDK_ARGS[@]} \
  -target "$(uname -m)-apple-macosx13.0" \
  -framework SwiftUI -framework AppKit -framework Carbon -framework UserNotifications \
  "$TEST_DIR/WidgetEdgeTabTests.swift" -o "$TEST_DIR/WidgetEdgeTabTests"
"$TEST_DIR/WidgetEdgeTabTests"
