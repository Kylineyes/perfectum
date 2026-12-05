# CookieCloud

[CookieCloud](https://github.com/easychen/CookieCloud) 用于在自托管服务上加密同步浏览器 Cookie 和 Local Storage。
本目录复用官方镜像 [easychen/cookiecloud](https://hub.docker.com/r/easychen/cookiecloud)，仅维护部署配置。

## 部署

需要 Docker Engine、Docker Compose V2、Bash，以及能够访问官方镜像仓库的网络。
从本目录执行以下命令：

```bash
cp .env.example .env
# 按需修改 .env 的宿主机端口，再生成本地镜像标签。
./project.sh generate
./project.sh check
./project.sh all
./project.sh status --log
```

通过 `all` 部署时，会在构建后、安装前执行 `init`。如果当前账号无权设置目录属主，
请在授权后运行 `sudo ./project.sh init`，再用原账号继续部署。分步部署时请在 `install` 前执行 `init`。

默认服务地址为 `http://127.0.0.1:8088`。默认只允许宿主机访问；跨设备使用时，建议通过配置了 HTTPS 的
反向代理提供访问，并妥善保护浏览器会话数据。客户端配置、加密密码及同步方式参照上游文档。

## 配置与数据

| 参数或路径 | 说明 |
| --- | --- |
| `version` | 本地镜像 `cookiecloud:<version>` 的标签，由 `generate` 刷新，不代表上游发行版本。 |
| `host_port` | 宿主机端口，默认 8088；容器内部端口保持为 8088。 |
| `./data/` | 服务端持久化数据，对应官方镜像的 `/data/api/data`；请定期备份，切勿提交 Git。 |
| `Dockerfile` | 使用官方 `latest` 镜像作为基础，构建时拉取更新；需要可复现部署时可固定上游标签或摘要。 |

`init` 将 `./data` 设置为 `0:0`、权限 `700`，与容器的运行身份对应，只修改目录本身，不递归修改已有数据。
这个属主设置适用于未启用 UID/GID 重映射的本机 Linux Docker；Rootless 或 `userns-remap` 环境需先按
实际映射调整 `project.sh` 中传给 `init_mount_directory` 的宿主机属主，不能直接套用 `0:0`。

## 日常操作

```bash
# 查看状态、最近 100 行 Docker 日志。
./project.sh status --log
# 进入容器的 Bash（需要镜像本身包含 Bash）。
./project.sh bash
# 刷新标签并构建更新版本，再重建容器；初始化只检查或更新 data 目录本身，不改动内部文件。
./project.sh generate
./project.sh all
# 不再需要服务时，先停止再移除容器。
./project.sh stop
./project.sh rmc
./project.sh rmi
```

`rmi` 只删除 Docker 返回的第一个 `cookiecloud` 镜像标签，不清理其他版本、构建产生的临时镜像或缓存。
完整命令约定见 [脚本编写指引](../docs/project-script.md)。
