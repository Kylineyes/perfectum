#!/usr/bin/env bash
# CookieCloud 部署脚本：统一检查、构建本地镜像和管理容器。
set -euo pipefail

# 固定项目名称，必须与 Compose 项目名、主容器名及本地镜像仓库名一致。
PROJECT_NAME="cookiecloud"
ENV_FILE=".env"
COMPOSE_FILE="docker-compose.yaml"

# 统一错误提示，避免静默失败。
fail() {
    printf '错误：%s\n' "$*" >&2
    exit 1
}

# 不自动切换目录，防止在其他项目中误执行部署或删除命令。
check_directory() {
    local script_dir
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
    [[ $(pwd -P) == "$script_dir" ]] || fail "请先进入项目根目录再执行脚本：$script_dir"
}

# 以实际 Docker 访问能力为准，非 root 用户也可能有权限；root 则不一定能访问守护进程。
check_docker() {
    command -v docker >/dev/null 2>&1 || fail "未安装 Docker CLI，请先安装 Docker Engine。"
    if ! docker info >/dev/null 2>&1; then
        if (( EUID == 0 )); then
            fail "当前为 root，但无法连接 Docker，请检查守护进程及 Docker Context。"
        fi
        fail "当前非 root 且无法连接 Docker，请检查守护进程、用户权限或使用 sudo（若已授权）。"
    fi
}

# 只读取指定的单行字面量参数，不 source .env，避免执行其中的 Shell 代码。
# 必填参数采用唯一的 KEY=value 形式，不允许同名参数重复、引号或行尾注释。
read_env_value() {
    local key=$1
    awk -v key="$key" '
        $0 ~ "^[[:space:]]*(export[[:space:]]+)?" key "[[:space:]]*[:=]" {
            count++
            if (index($0, key "=") == 1) value = substr($0, length(key) + 2)
            else invalid = 1
        }
        END {
            if (count != 1 || invalid || value == "") exit 1
            print value
        }
    ' "$ENV_FILE"
}

# CookieCloud 专属检查：确保镜像构建文件存在、宿主机端口合法、数据路径可作为目录挂载。
check_project() {
    [[ -f Dockerfile ]] || fail "缺少 Dockerfile。"
    check_mount_directory data
    local checked_port
    checked_port=$(read_env_value host_port) || fail "请在 .env 中填写唯一的 host_port 参数。"
    if ! [[ $checked_port =~ ^[1-9][0-9]{0,4}$ ]] || (( checked_port > 65535 )); then
        fail "host_port 必须为 1~65535。"
    fi
    # 让通过校验的 .env 参数优先于调用者环境中的同名参数。
    export host_port="$checked_port"
}

# 统一传入项目名和文件路径，避免 Compose 使用意外的默认配置。
compose() {
    docker compose --project-name "$PROJECT_NAME" --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"
}

# 检查部署所需文件、Docker 权限、Compose V2 以及实际配置。
check() {
    [[ -f "$COMPOSE_FILE" ]] || fail "缺少 $COMPOSE_FILE。"
    [[ -f "$ENV_FILE" ]] || fail "缺少 .env，请复制 .env.example 为 .env 并填写配置。"
    check_docker
    docker compose version >/dev/null 2>&1 || fail "缺少 Docker Compose V2 插件。"

    local checked_version
    checked_version=$(read_env_value version) || fail "请在 .env 中填写唯一的 version=YYYYMMDD-HHMMSS。"
    [[ $checked_version =~ ^[0-9]{8}-[0-9]{6}$ ]] || fail "version 格式错误，应为 YYYYMMDD-HHMMSS。"
    export version="$checked_version"
    check_project
    # quiet 模式只验证配置，不打印完整的解析结果（其中可能包含敏感参数）。
    compose config --quiet || fail "Compose 配置校验失败，请检查 .env 和 $COMPOSE_FILE。"
    printf '环境和配置检查通过。\n'
}

# build 必须先通过检查；--pull 让构建过程尝试获取更新的基础镜像。
build() {
    check
    build_images
}

build_images() {
    compose build --pull
}

# 初始化仅支持项目根目录下的直接子目录，拒绝符号链接和非目录路径，避免误改其他位置。
check_mount_directory() {
    local directory=$1
    [[ -n "$directory" && $directory != */* && $directory != . && $directory != .. ]] ||
        fail "挂载目录必须是项目根目录下的直接子目录：$directory"
    [[ ! -L "$directory" ]] || fail "挂载目录不得是符号链接：$directory"
    [[ ! -e "$directory" || -d "$directory" ]] || fail "挂载路径已存在且不是目录：$directory"
}

# 按宿主机的数字 UID:GID 和八进制权限（例如 700）准备挂载目录，不递归修改已有数据。
init_mount_directory() {
    local directory=$1 owner=$2 mode=$3 current
    check_mount_directory "$directory"
    if [[ ! -d "$directory" ]]; then
        mkdir -m "$mode" -- "$directory" || fail "无法创建挂载目录：$directory"
    fi
    current=$(stat -c '%u:%g:%a' -- "$directory") || fail "无法读取挂载目录的属主和权限：$directory"

    local hint="请使用有权限的账号运行 ./project.sh init（例如经授权使用 sudo）。"
    # 先设权限再改属主；已符合要求的目录无需重复修改，普通部署用户也可再次运行 init。
    # GNU chmod 的 = 前缀也会清除目录上已有的特殊权限位，确保结果与指定权限一致。
    if [[ ${current##*:} != "$mode" ]]; then
        chmod "=$mode" -- "$directory" || fail "无法设置 $directory 的权限为 $mode。$hint"
    fi
    if [[ ${current%:*} != "$owner" ]]; then
        chown --no-dereference -- "$owner" "$directory" || fail "无法设置 $directory 的属主为 $owner。$hint"
    fi
    printf '挂载目录 %s 已就绪（UID:GID=%s，权限=%s）。\n' "$directory" "$owner" "$mode"
}

# CookieCloud 保持上游的 root 运行用户；在未启用 UID/GID 重映射的 Docker 上，宿主机也使用 0:0。
# 数据目录含浏览器会话数据，仅允许目录属主访问。
init() {
    init_mount_directory data 0:0 700
}

# install 同样验证配置，只使用本地已有镜像，不触发隐式构建或拉取。
install() {
    check
    install_containers
}

install_containers() {
    compose up -d --no-build --pull never
}

# 一条龙部署，仅执行一次检查；任何一步失败都会停止后续操作。
all() {
    check
    build_images
    init
    install_containers
}

# 精确匹配主容器名称，并包含已停止的容器；不按模糊名称匹配其他项目。
first_container() {
    local containers
    containers=$(docker ps -a --filter "name=^/${PROJECT_NAME}$" --format '{{.ID}}') || fail "无法查询容器。"
    printf '%s' "${containers%%$'\n'*}"
}

require_container() {
    local container
    container=$(first_container) || return 1
    [[ -n "$container" ]] || fail "未找到容器 $PROJECT_NAME。"
    printf '%s' "$container"
}

# 显示容器的真实状态，--log 额外输出最近 100 行 Docker 日志，不持续跟踪。
status() {
    local container
    container=$(first_container)
    if [[ -z "$container" ]]; then
        printf '容器 %s 不存在，尚未部署。\n' "$PROJECT_NAME"
        return
    fi
    docker inspect --format '{{.Name}}: {{.State.Status}} (running={{.State.Running}})' "$container"
    if [[ ${1:-} == --log ]]; then
        docker logs --tail 100 "$container"
    fi
}

# 只有运行中的容器才允许进入 Bash；若镜像未安装 Bash，让 Docker 返回明确错误。
enter_bash() {
    local container running
    container=$(require_container)
    running=$(docker inspect --format '{{.State.Running}}' "$container")
    [[ $running == true ]] || fail "容器未运行，请先安装或启动容器。"
    docker exec -it "$container" bash
}

# 停止或删除主容器时不处理其他容器，也不删除数据卷；rmc 不强制删除运行中的容器。
stop_container() {
    local container
    container=$(require_container)
    docker stop "$container"
}

remove_container() {
    local container
    container=$(require_container)
    docker rm "$container"
}

# 仅删除与项目同名的本地镜像仓库中的第一个标签，不强制删除，也不递归清理无标签父镜像。
remove_image() {
    local images image
    images=$(docker image ls --filter "reference=${PROJECT_NAME}:*" --format '{{.Repository}}:{{.Tag}}')
    image=${images%%$'\n'*}
    [[ -n "$image" ]] || fail "未找到镜像 ${PROJECT_NAME}:*。"
    printf '提示：rmi 不会清理构建产生的临时镜像或构建缓存。\n'
    docker image rm --no-prune "$image"
}

# 生成时间戳版本。通过同目录临时文件原子替换 .env，并保留其他参数和注释。
# 缺少 version 时追加；存在多个 version 时拒绝覆盖，避免隐藏配置错误。
generate() {
    [[ -f "$ENV_FILE" && ! -L "$ENV_FILE" ]] || fail "请先创建普通 .env 文件。"
    local new_version temporary
    new_version=$(date '+%Y%m%d-%H%M%S')
    temporary=$(mktemp "${ENV_FILE}.XXXXXX")
    if ! awk -v version="$new_version" '
        /^[[:space:]]*(export[[:space:]]+)?version[[:space:]]*[:=]/ {
            count++
            print "version=" version
            next
        }
        { print }
        END {
            if (count > 1) exit 1
            if (count == 0) print "version=" version
        }
    ' "$ENV_FILE" > "$temporary"; then
        rm -f -- "$temporary"
        fail "无法更新 .env，请确认 version 参数没有重复。"
    fi
    # mktemp 创建的文件仅当前用户可读写，避免敏感配置权限被意外放宽。
    if ! mv -f -- "$temporary" "$ENV_FILE"; then
        rm -f -- "$temporary"
        fail "无法替换 .env。"
    fi
    printf '已更新 version=%s\n' "$new_version"
}

# 本地帮助不依赖 Docker、Compose 或 .env。
help() {
    printf '%s\n' \
        '用法：./project.sh <命令> [参数]' \
        '  check         检查部署环境和配置' \
        '  build         检查并构建镜像' \
        '  init          创建挂载目录并设置属主及权限' \
        '  install       检查并创建或更新容器' \
        '  all           依次检查、构建、初始化挂载目录、安装' \
        '  status [--log] 查看容器状态，可附带最近 100 行日志' \
        '  bash          进入运行中容器的 Bash' \
        '  stop          停止容器' \
        '  rmc           删除已停止的容器（保留数据）' \
        '  rmi           删除同名仓库中的第一个镜像标签，不清理构建产生的临时镜像或缓存' \
        '  generate      更新 .env 中的版本时间戳' \
        '  help          查看帮助'
}

# 先检查参数，再按命令需要检查 Docker，确保错误参数不会触发任何容器操作。
main() {
    local command=${1:-help}
    if (( $# > 0 )); then shift; fi
    case "$command" in
        status)
            [[ $# -eq 0 || ( $# -eq 1 && $1 == --log ) ]] || fail "用法：./project.sh status [--log]"
            ;;
        check|build|init|install|all|bash|stop|rmc|rmi|generate|help|-h|--help)
            [[ $# -eq 0 ]] || fail "命令 $command 不接受其他参数。"
            ;;
        *) fail "未知命令 $command，请查看 help。" ;;
    esac

    check_directory
    case "$command" in
        check|build|init|install|all|generate) "$command" ;;
        help|-h|--help) help ;;
        status|bash|stop|rmc|rmi)
            check_docker
            case "$command" in
                status) status "$@" ;;
                bash) enter_bash ;;
                stop) stop_container ;;
                rmc) remove_container ;;
                rmi) remove_image ;;
            esac
            ;;
    esac
}

main "$@"
