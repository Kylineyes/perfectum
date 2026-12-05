#!/usr/bin/env python3
"""检查仓库内自维护的配置文件及脚本是否超过约定的 120 字符行宽。"""

import subprocess
import sys
from pathlib import Path

# 以 Unicode 字符数量计量行宽，而非 UTF-8 字节数；不读取被 Git 忽略的真实环境文件。
ROOT = Path(__file__).resolve().parent.parent
MAX_WIDTH = 120
CONFIG_SUFFIXES = {".yaml", ".yml", ".json", ".toml", ".ini", ".cfg", ".conf", ".xml", ".properties"}
SCRIPT_SUFFIXES = {".sh", ".bash", ".py", ".ps1"}


def is_config_or_script(path: Path) -> bool:
    """识别常见配置文件和脚本，包括没有常规扩展名的 Docker 配置及脚本模板。"""
    return (
        path.suffix in CONFIG_SUFFIXES | SCRIPT_SUFFIXES
        or path.name in {"Dockerfile", ".dockerignore", ".gitignore", ".env.example", ".editorconfig", ".yamllint"}
        or path.name == "requirements-lint.txt"
        or path.name.endswith(".sh.example")
        or path.name.startswith("Dockerfile.")
    )


def main() -> int:
    """报告全部超宽位置，由维护者确认是否为无法拆分的长字符串；不输出文件内容。"""
    # 同时检查已纳入 Git 管理及尚未暂存的新文件，跳过忽略文件和已删除文件。
    result = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT
    )
    violations = 0
    for name in sorted(set(result.decode("utf-8").split("\0"))):
        path = ROOT / name
        if not name or not is_config_or_script(path) or not path.is_file() or path.is_symlink():
            continue
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            # 不自动判断长字面量例外，以免遗漏不符合规范的配置；仅报告路径、行号和长度。
            if len(line) > MAX_WIDTH:
                print(f"{name}:{number}: {len(line)} 字符（上限 {MAX_WIDTH}）", file=sys.stderr)
                violations += 1
    if violations:
        print(f"共 {violations} 行超宽，请拆行或确认属于长字符串字面量例外。", file=sys.stderr)
        return 1
    print(f"行宽检查通过：配置和脚本均不超过 {MAX_WIDTH} 字符。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
