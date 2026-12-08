#!/bin/zsh
# [INPUT]: 依赖 swiftc、xcrun 与本机已安装的 macOS SDK
# [OUTPUT]: 提供 SWIFTC 与 SDK_ARGS
# [POS]: 构建和测试共用的 Swift 工具链选择
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

setopt NULL_GLOB

SWIFTC="${SWIFTC:-$(command -v swiftc)}"
for candidate in \
  "$HOME/Library/Developer/Toolchains"/*.xctoolchain/usr/bin/swiftc \
  "/Library/Developer/Toolchains"/*.xctoolchain/usr/bin/swiftc; do
  if [[ -x "$candidate" ]]; then
    SWIFTC="$candidate"
    break
  fi
done

sdk_path="${SDKROOT:-$(xcrun --show-sdk-path)}"
probe_dir="$(mktemp -d)"
cat > "$probe_dir/SwiftUIProbe.swift" <<'SWIFT'
import SwiftUI
struct SwiftUIProbe: View {
    @State private var value = false
    var body: some View { Text(value ? "1" : "0") }
}
SWIFT

swiftui_sdk_works() {
  "$SWIFTC" -swift-version 5 -typecheck -sdk "$1" \
    -target "$(uname -m)-apple-macosx13.0" "$probe_dir/SwiftUIProbe.swift" \
    > "$probe_dir/diagnostics" 2>&1
}

if ! swiftui_sdk_works "$sdk_path"; then
  if [[ -n "${SDKROOT:-}" ]]; then
    cat "$probe_dir/diagnostics" >&2
    rm -rf "$probe_dir"
    return 1
  fi
  compatible_sdk=""
  for candidate in "${sdk_path:h}"/MacOSX[0-9]*.sdk(On); do
    [[ "$candidate" -ef "$sdk_path" ]] && continue
    if swiftui_sdk_works "$candidate"; then
      compatible_sdk="$candidate"
      break
    fi
  done
  if [[ -z "$compatible_sdk" ]]; then
    cat "$probe_dir/diagnostics" >&2
    rm -rf "$probe_dir"
    return 1
  fi
  sdk_path="$compatible_sdk"
fi

rm -rf "$probe_dir"
SDK_ARGS=(-sdk "$sdk_path")
echo "Swift SDK: $sdk_path"
