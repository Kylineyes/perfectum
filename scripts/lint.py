#!/usr/bin/env python3
"""统一运行 Bash、YAML、EditorConfig 与仓库行宽检查，无需 Docker。"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REQUIRED_TOOLS = ("git", "bash", "shellcheck", "yamllint", "ec")


def repository_files() -> list[str]:
    """列出已跟踪及未忽略的新文件，跳过已删除文件和符号链接。"""
    output = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT
    )
    # 用 NUL 分隔以保留空格等合法文件名字符；./ 防止文件名被工具当成选项。
    return [
        f"./{name}"
        for name in sorted(set(os.fsdecode(output).split("\0")) - {""})
        if (ROOT / name).is_file() and not (ROOT / name).is_symlink()
    ]


def main() -> int:
    """执行所有适用的检查，任一检查失败或依赖缺失时返回非零。"""
    missing = [tool for tool in REQUIRED_TOOLS if not shutil.which(tool)]
    if missing:
        print(f"缺少工具：{', '.join(missing)}。请按 README 安装检查依赖。", file=sys.stderr)
        return 1

    files = repository_files()
    shell_files = [name for name in files if name.endswith((".sh", ".bash", ".sh.example"))]
    yaml_files = [name for name in files if name.endswith((".yaml", ".yml")) or name == "./.yamllint"]

    # 每个 Bash 文件单独做语法检查；Bash 会将脚本路径后的参数视为脚本参数，而非其他文件。
    checks = [(f"Bash 语法：{name}", ["bash", "-n", name]) for name in shell_files]
    if shell_files:
        checks.append(("ShellCheck", ["shellcheck", *shell_files]))
    if yaml_files:
        checks.append(("yamllint", ["yamllint", "--strict", "-c", ".yamllint", *yaml_files]))
    if files:
        checks.append(("EditorConfig", ["ec", *files]))
    checks.append(("120 字符行宽", [sys.executable, "scripts/check-width.py"]))

    # 不因单项失败而提前退出，便于一次看到所有问题。
    success = True
    for label, command in checks:
        print(f"==> {label}", flush=True)
        if subprocess.run(command, cwd=ROOT).returncode != 0:
            success = False
    return 0 if success else 1


if __name__ == "__main__":
    sys.exit(main())
