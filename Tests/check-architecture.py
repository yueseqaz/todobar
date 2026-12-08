# [INPUT]: 依赖源码、资源、测试、工作流与模块地图
# [OUTPUT]: 提供源码职责头、模块成员与文件规模验证
# [POS]: Tests 统一验证入口的结构门禁
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
PROTOCOL = "[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md"
MAX_SOURCE_LINES = 800
MODULE_PARENTS = {
    "Sources": "/CLAUDE.md",
    "Tests": "/CLAUDE.md",
    "Resources": "/CLAUDE.md",
    ".github": "/CLAUDE.md",
    ".github/workflows": "/.github/CLAUDE.md",
}


def check() -> list[str]:
    failures = []
    if not (ROOT / "CLAUDE.md").is_file():
        failures.append("CLAUDE.md: missing global module map")
    for directory, parent in MODULE_PARENTS.items():
        folder = ROOT / directory
        document = folder / "CLAUDE.md"
        if not document.is_file():
            failures.append(f"{directory}: missing CLAUDE.md")
            continue
        text = document.read_text()
        if PROTOCOL not in text or f"parent: {parent}" not in text:
            failures.append(f"{document.relative_to(ROOT)}: missing protocol or parent")
        declared = set(re.findall(r"^  ([^:]+):", text, re.MULTILINE))
        actual = {p.name for p in folder.iterdir() if p.name != "CLAUDE.md" and not p.name.startswith(".")}
        for name in sorted(actual - declared):
            failures.append(f"{directory}/{name}: missing module entry")
        for name in sorted(declared - actual):
            failures.append(f"{directory}/{name}: stale module entry")
        sources = list(folder.glob("*.swift"))
        if directory == ".github/workflows":
            sources += list(folder.glob("*.yml"))
        for source in sorted(sources):
            lines = source.read_text().splitlines()
            header = "\n".join(lines[:8])
            for marker in ("[INPUT]:", "[OUTPUT]:", "[POS]:", PROTOCOL):
                if marker not in header:
                    failures.append(f"{source.relative_to(ROOT)}: missing {marker}")
            if directory == "Sources" and len(lines) > MAX_SOURCE_LINES:
                failures.append(f"{source.relative_to(ROOT)}: {len(lines)} lines exceeds {MAX_SOURCE_LINES}")
    return failures


if __name__ == "__main__":
    errors = check()
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("PASS: source contracts, module membership, parent links, source size")
