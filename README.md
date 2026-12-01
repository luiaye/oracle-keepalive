# oracle-keepalive

Oracle 云免费实例保活脚本：通过随机 CPU / 内存 / 网络活动，让长期空闲的实例看起来像在正常使用，降低因空闲被回收的风险。

`install-keepalive.sh` 是一个自包含的交互式脚本，内嵌了保活脚本 `keepalive.sh` 与 systemd 服务 `keepalive.service`，一键安装、卸载或查看状态。

## 保活脚本做了什么

`keepalive.sh` 循环执行三类活动，每轮参数都是随机的，看起来更像真实使用：

- **CPU**：每轮随机 10–40% 负载，持续 5–30 秒（优先用 `stress-ng`，没有则用 bash 忙循环）
- **内存**：每轮随机占用总内存的 5–20%，保持 10 秒（优先用 `stress-ng`，没有则用 Python）
- **网络**：每轮随机从 google.com / cloudflare.com / wikipedia.org 里挑 2 个发起请求
- **间隔**：每轮之间随机休眠 5–20 分钟

活动日志写到 `/var/log/keepalive.log`。

## 使用方法

一键下载并运行：

```bash
curl -fsSL https://raw.githubusercontent.com/luiaye/oracle-keepalive/refs/heads/main/install-keepalive.sh -o install-keepalive.sh && sudo bash install-keepalive.sh
```

脚本会下载到当前目录，以后想卸载或查看状态时直接再跑 `sudo bash install-keepalive.sh` 即可，无需重新下载。

运行后显示当前状态，并出现菜单：

```
1) 安装服务
2) 卸载服务
3) 查看服务状态
0) 退出
```

- **安装**：把 `keepalive.sh` 写到 `/opt/keepalive/keepalive.sh`，把服务文件写到 `/etc/systemd/system/keepalive.service`，执行 `systemctl daemon-reload` 并 `enable --now` 启动。重复运行会覆盖文件并重启服务。
- **卸载**：停止并禁用服务，删除服务文件、脚本 `keepalive.sh` 与 `/opt/keepalive` 目录，并询问是否删除日志 `/var/log/keepalive.log`。
- **查看状态**：显示完整的 `systemctl status keepalive.service`。

## 要求

- Linux + systemd
- root 权限运行
- `stress-ng` 可选（没有会自动用 bash / Python 兜底）

## 可调参数

保活行为可通过服务文件里的环境变量调整（改完执行 `systemctl daemon-reload && systemctl restart keepalive`）：

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `MIN_INTERVAL` / `MAX_INTERVAL` | 300 / 1200 | 每轮间隔（秒），随机取值 |
| `CPU_LOAD_MIN_PERCENT` / `CPU_LOAD_MAX_PERCENT` | 10 / 40 | CPU 负载百分比区间 |
| `CPU_MIN_SEC` / `CPU_MAX_SEC` | 5 / 30 | CPU 每轮持续秒数区间 |
| `CPU_CORES_PERCENT` | 100 | 使用的核心比例 |
| `MEM_LOAD_MIN_PERCENT` / `MEM_LOAD_MAX_PERCENT` | 5 / 20 | 内存占用百分比区间 |
| `MEM_HOLD_SEC` | 10 | 内存每轮保持秒数 |
| `NET_TARGETS` | google.com, cloudflare.com, wikipedia.org | 网络请求目标（逗号分隔） |
| `NET_REQUESTS_PER_ROUND` | 2 | 每轮网络请求次数 |

## 说明

- 本脚本仅用于保持你自己的实例处于活跃状态，请遵守云服务商的使用条款。
- 与 [spiritLHLS/Oracle-server-keep-alive-script](https://github.com/spiritLHLS/Oracle-server-keep-alive-script) 不同，本脚本的时间、CPU、内存参数每轮都是随机的，而非固定值。
