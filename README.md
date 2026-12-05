# Perfectum

收集各项目可复用的 Docker Compose 部署配置，统一环境检查、镜像构建和容器运维方式。

## 项目索引

| 项目 | 用途 | 主项目 | 部署目录 |
| --- | --- | --- | --- |
| CookieCloud | 自托管浏览器 Cookie 和 Local Storage 的加密同步服务。 | [GitHub](https://github.com/easychen/CookieCloud) | [cookiecloud/](cookiecloud/) |

## 快速开始

以 CookieCloud 为例，在支持 Bash、Docker Engine 和 Docker Compose V2 的机器上执行：

```bash
cd cookiecloud
cp .env.example .env
# 按需修改 .env，再刷新本地镜像版本。
./project.sh generate
./project.sh all
./project.sh status --log
```

各项目的具体配置和注意事项见对应目录的 README。`all` 会在安装前运行 `init`，准备宿主机挂载目录。
`rmi` 的镜像删除范围见 [容器与镜像定位](docs/project-script.md#容器与镜像定位)。

## 提交前静态检查

在仓库根目录安装 Git、Bash 和 Python 3（含 `venv` 和 `pip`），执行：

```bash
# 使用独立的虚拟环境安装检查工具，不修改系统 Python。
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r scripts/requirements-lint.txt
python scripts/lint.py
```

统一入口运行 Bash 语法检查、ShellCheck、yamllint、EditorConfig 格式检查（`ec`）及 120 字符行宽检查。
它检查 Git 已跟踪文件和未忽略的新文件，不读取被忽略的真实 `.env`，也不需要 Docker。
编辑器可直接使用 [`.editorconfig`](.editorconfig)；`ec` 首次运行需要联网下载对应平台的二进制文件。
GitHub Actions 在推送到 `main` 或发起 PR 时执行同一套静态检查。

新增项目时，请参考 [AGENTS.md](AGENTS.md)、[脚本编写指引](docs/project-script.md)
及 [project.sh.example](project.sh.example)。
