# oracle-keepalive

Oracle 云免费实例保活脚本：通过随机 CPU / 内存 / 网络活动，让长期空闲的实例看起来像在正常使用，降低因空闲被回收的风险。

> 请仅在你自己有权管理的主机上使用，且注意遵守所在云服务商的服务条款。

## 一键部署（推荐）

在目标主机上以 root 权限运行一条命令即可完成安装并启动：

```bash
curl -fsSL https://raw.githubusercontent.com/luiaye/oracle-keepalive/main/install-keepalive.sh -o install-keepalive.sh && sudo bash install-keepalive.sh install
```

这一条命令会自动完成：

1. 安装依赖（curl、stress-ng、python3，缺失也有 fallback）
2. 把内嵌的 keepalive 逻辑写到 `/opt/keepalive/keepalive.sh`
3. 注册为 systemd service `keepalive`，开机自启、异常自动重启
4. 立即启动

需要自定义参数时，先设置环境变量再运行，例如：

```bash
sudo MIN_INTERVAL=600 MAX_INTERVAL=1800 \
     CPU_LOAD_MIN_PERCENT=5 CPU_LOAD_MAX_PERCENT=25 \
     MEM_LOAD_MIN_PERCENT=5 MEM_LOAD_MAX_PERCENT=15 \
     bash install-keepalive.sh install
```

## 交互菜单

不带参数运行，会显示当前状态和菜单：

```bash
sudo bash install-keepalive.sh
```

```
1) 安装服务
2) 卸载服务
3) 查看服务状态
0) 退出
```

- **安装**：与一键部署相同，安装依赖、写脚本与服务文件、启动服务。
- **卸载**：停止并禁用服务，删除服务文件、脚本 `keepalive.sh` 与 `/opt/keepalive` 目录，并询问是否删除日志 `/var/log/keepalive.log`。
- **查看状态**：显示完整的 `systemctl status keepalive.service`。

## 手动运行（不装 service，仅前台测试）

```bash
git clone https://github.com/luiaye/oracle-keepalive.git
cd oracle-keepalive
chmod +x keepalive.sh
./keepalive.sh
```

## 保活脚本做了什么

`keepalive.sh` 循环执行三类活动，每轮参数都是随机的，看起来更像真实使用：

- **CPU**：每轮随机 10–40% 负载，持续 5–30 秒（优先用 `stress-ng`，没有则用 bash 忙循环）
- **内存**：每轮随机占用总内存的 5–20%，保持 10 秒（优先用 `stress-ng`，没有则用 Python）
- **网络**：每轮随机从 google.com / cloudflare.com / wikipedia.org 里挑 2 个发起请求
- **间隔**：每轮之间随机休眠 5–20 分钟

活动日志写到 `/var/log/keepalive.log`。

## 配置项

通过环境变量调整（安装时传入，或写进 systemd service 的 `Environment=`）：

CPU 和内存都按**系统当前配置的百分比**动态计算，不用再关心这台机器到底是 1 核 1G 还是 8 核 16G。

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `MIN_INTERVAL` / `MAX_INTERVAL` | 300 / 1200 | 每轮活动之间的随机间隔（秒） |
| `CPU_LOAD_MIN_PERCENT` / `CPU_LOAD_MAX_PERCENT` | 10 / 40 | 目标 CPU 负载百分比区间（占整机，自动按核数换算） |
| `CPU_MIN_SEC` / `CPU_MAX_SEC` | 5 / 30 | 单次 CPU 压测时长范围（秒） |
| `CPU_CORES_PERCENT` | 100 | 本次压测使用全部核心的百分之多少，比如 50 表示只用一半核心 |
| `MEM_LOAD_MIN_PERCENT` / `MEM_LOAD_MAX_PERCENT` | 5 / 20 | 目标内存占用百分比区间（占总内存，自动换算成 MB） |
| `MEM_HOLD_SEC` | 10 | 内存占用后持有时间（秒） |
| `NET_TARGETS` | google.com, cloudflare.com, wikipedia.org | 逗号分隔的网络请求目标，建议换成自己的服务地址 |
| `NET_REQUESTS_PER_ROUND` | 2 | 每轮发起的网络请求数 |
| `LOG_FILE` | /var/log/keepalive.log | 日志文件路径 |

举例：一台 4 核 8G 的机器，默认配置下每轮会产生约 10%-40% 的整机 CPU 负载、约 400MB-1.6GB 的内存占用；换到 1 核 1G 的机器上，同样的百分比会自动缩小到几十 MB 内存、对应比例的 CPU，不需要手动改数值。

## 常用管理命令

```bash
systemctl status keepalive      # 查看运行状态
journalctl -u keepalive -f      # 查看实时日志
systemctl stop keepalive        # 停止服务
systemctl disable keepalive     # 取消开机自启
```

也可以直接用安装脚本：`sudo bash install-keepalive.sh status`。

## 卸载

用安装脚本一键卸载：

```bash
sudo bash install-keepalive.sh uninstall
```

或手动执行：

```bash
sudo systemctl stop keepalive
sudo systemctl disable keepalive
sudo rm /etc/systemd/system/keepalive.service
sudo rm -rf /opt/keepalive
sudo systemctl daemon-reload
```

## 说明

- 本脚本仅用于保持你自己的实例处于活跃状态，请遵守云服务商的使用条款。
- 与 [spiritLHLS/Oracle-server-keep-alive-script](https://github.com/spiritLHLS/Oracle-server-keep-alive-script) 不同，本脚本的时间、CPU、内存参数每轮都是随机的，而非固定值。
- 参考了 [zhenzhenjunzilu/oci-keep](https://github.com/zhenzhenjunzilu/oci-keep) 的一键部署与配置方式，并在此基础上增加了交互式安装 / 卸载 / 状态查看。
