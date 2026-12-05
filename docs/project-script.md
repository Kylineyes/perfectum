# project.sh 编写指引

## 1. 新建部署脚本

- 将根目录 `project.sh.example` 复制为项目目录中的 `project.sh`，并执行 `chmod +x project.sh`。
- 修改 `PROJECT_NAME` 为项目目录的小写名称。Compose 项目名、主服务 `container_name` 和本地镜像仓库名保持一致。
  多容器项目另行命名辅助容器，通用运维命令仅操作主容器。
- 在 `docker-compose.yaml` 中配置 `image: 项目名称:${version}` 及 `build`，并提供对应构建上下文和 Dockerfile。
  对使用官方现成镜像的项目，可使用仅包含上游 `FROM` 指令的 Dockerfile 生成本地版本镜像。
  构建上下文应通过 `.dockerignore` 排除 `.env`、持久化数据等敏感内容。
- 在 `.env.example` 中提供全部必填参数的公开示例，必须包含小写 `version=YYYYMMDD-HHMMSS`。
  脚本读取的必填参数使用唯一、无引号、无行尾注释的单行 `KEY=value` 形式；整个文件使用 UTF-8 和 LF 换行。
  其余 Compose 参数按照 Compose 的 dotenv 语法填写。不要使用包含换行的变量值。
- 在 `check_project` 中实现项目特有检查：必需文件、路径、端口、枚举值、密钥是否填写等。
  对已校验的 Compose 插值变量执行 `export`，避免调用者环境中的同名变量覆盖 `.env`。
  对多服务项目，确保 `build` 能准备 `install` 所需的全部镜像（含外部依赖镜像，可显式拉取）。
- 在 `init` 中准备需要预先创建的宿主机挂载目录，参数和权限约定见[挂载目录初始化](#挂载目录初始化)。
- 在项目 README 中说明访问地址、持久化方式、配置参数和升级步骤。

## 2. 运行约束

脚本假定当前工作目录是脚本所在的项目根目录，若不一致则退出。使用 Bash 的 `set -euo pipefail`，
出错则停止后续步骤并返回非零退出码。命令参数必须明确校验，错误命令不会执行容器操作。

Docker 命令执行前检查 Docker CLI 和 `docker info`。使用 `EUID` 区分 root 与普通用户并提供相应提示，
而不是强制要求 root：有授权的普通用户、Rootless Docker 同样可用。脚本不自动申请 sudo 权限。
确保当前 Docker Context 指向预期的本机守护进程；Docker 操作以当前 Context 为准。

`help` 和 `generate` 属于本地操作，不需要 Docker。模板中的 `init` 同样不调用 Docker 或依赖 `.env`。
容器运维命令只依赖 Docker，不要求 `.env` 或 Compose，这样即使部署配置发生变化，也可以管理以前创建的容器。

## 3. 必须支持的命令

| 命令 | 行为 |
| --- | --- |
| `check` | 检查必需文件、Docker 权限、Compose V2、版本格式、项目专属参数及 Compose 配置合法性。 |
| `build` | 先执行 `check`，再执行 `docker compose build --pull` 构建本地镜像。 |
| `init` | 创建需要预先准备的宿主机挂载目录，并设置 UID/GID 和访问权限。 |
| `install` | 先执行 `check`，再执行 `docker compose up -d --no-build --pull never` 创建或更新容器。 |
| `all` | 依次执行检查、构建、挂载目录初始化、安装，任一步失败即停止，不重复检查。 |
| `status [--log]` | 查询主容器，不存在时提示尚未部署；存在则显示实际状态。`--log` 输出最近 100 行 Docker 日志。 |
| `bash` | 进入运行中的主容器，执行 `docker exec -it <容器> bash`；镜像未内置 Bash 时提示失败。 |
| `stop` | 停止主容器。 |
| `rmc` | 移除主容器，不强制删除正在运行的容器，不删除卷或宿主机数据。 |
| `rmi` | 移除同名本地镜像仓库中的第一个标签，不强制删除，并提示不会清理构建产生的临时镜像或缓存。 |
| `generate` | 使用本地时间生成 `YYYYMMDD-HHMMSS`，原子更新 `.env` 中的 `version`。 |
| `help` | 列出全部命令和参数，无参数执行脚本时也显示帮助。 |

### 检查与构建

`check` 使用 `docker compose config --quiet` 检查实际配置，不主动打印完整配置或环境变量值，避免泄露密钥。
检查通过表示静态部署先决条件满足，不保证端口未被其他程序占用、镜像仓库可访问、资源充足或应用健康。
需要网络、磁盘、端口或其他依赖的项目可增加针对性检查。

`install` 使用本地已构建的镜像，镜像缺失时先执行 `build`。`generate` 和构建、安装相互独立：
每次希望使用新标签时先执行 `generate`，同一秒内多次执行可能得到相同标签。
`generate` 不执行 `.env` 中的任何代码，不存在 `version` 时追加，存在重复定义时拒绝修改。
更新时保留其他参数与注释，将文件权限收紧至仅所有者可读写。

### 挂载目录初始化

对每个需要预先准备的项目根目录直接子目录调用 `init_mount_directory <目录名> <宿主机UID:GID> <权限>`。
例如 `init_mount_directory data 1000:1000 700`。使用 Linux 的 `stat`、`chown` 和 `chmod`，
只修改目录本身，不跟随符号链接、不递归修改既有数据。根据容器进程的身份和 Docker 用户命名空间配置，
填写对应的宿主机 UID/GID；启用 Rootless 或 `userns-remap` 时，不能直接照抄容器内的数字。

Compose 的绑定挂载使用 `bind.create_host_path: false`，避免跳过 `init` 时 Compose 自动创建目录。
使用 `install` 单独部署前先完成 `init`。权限不足时停止并提示用户，不自动提权；目录已符合要求时可重复执行。
不需要绑定挂载的项目保留空的 `init`，命名卷由 Docker 管理。

### 容器与镜像定位

使用完整的主容器名称匹配（`docker ps -a --filter "name=^/项目名$"`），取第一条结果。
不依赖模糊名称匹配，不操作同名开头的其他项目。容器不存在时，除 `status` 外的容器命令均返回失败。

镜像按仓库名称匹配（`docker image ls --filter "reference=项目名:*"`），取 Docker 返回的第一个仓库及标签。
这里的第一个不是 `.env` 指定的版本，也不保证是当前运行容器的镜像。
通过 `docker image rm --no-prune` 删除该标签，不按镜像 ID 强制删除其他标签，也不递归删除无标签的父镜像。

`rmi` 不能按当前项目清理构建产生的临时镜像或构建缓存，执行时和 `help` 中都要明确提示这一点。
不要调用 `docker image prune`、`docker builder prune` 或 `docker system prune`，这些命令影响范围不限于本项目。

## 4. 提交前验证

提交前先在仓库根目录运行 `python3 scripts/lint.py`，安装步骤见 [README](../README.md#提交前静态检查)。
再进入项目目录检查实际脚本及部署配置：

```bash
cd cookiecloud
./project.sh help
./project.sh check
```

在单独的测试环境验证构建、安装、状态、停止和删除流程，不操作既有服务和数据。
缺少可用 Docker 守护进程或 Compose 时，至少完成静态检查，并明确记录实际部署尚未验证。
