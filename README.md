# 双协议服务器安装脚本 v1.3

在自己管理的 Debian 12+ / Ubuntu 22.04+ 服务器上安装 Hysteria 2 与 Xray VLESS + REALITY。支持 systemd、AMD64 和 ARM64。初始端口为 UDP 8443、TCP 443。

## 一键安装或再次查看原串码

在可信的 **root 交互式 SSH 终端** 中运行。此命令把脚本下载到临时文件，校验 v1.3 的 SHA-256 后执行，不会覆盖当前目录中的同名文件。下载失败或校验失败会停止。

```bash
( set -eu; f=$(mktemp); trap 'rm -f -- "$f"' EXIT; wget -q --timeout=30 --tries=3 --header='Accept: application/vnd.github.raw+json' -O "$f" 'https://api.github.com/repos/LoriZhang2026/dual-proxy/contents/install.sh?ref=main'; echo "95520b3dfb4d1060b8f987b95a0f6fb6f3f50e0a1db9343ccadaf0f2f541368e  $f" | sha256sum -c -; bash "$f" )
```

脚本的 SHA-256 为 `95520b3dfb4d1060b8f987b95a0f6fb6f3f50e0a1db9343ccadaf0f2f541368e`。若以后升级，请从本页获取新版本对应的命令。请勿忽略校验错误。

- **新服务器** 没有检测到旧服务、旧目录或端口占用时，自动安装。
- **已安装本项目的修复版** 继续使用原配置，检查通过后重新显示两条原串码，不重装、不重启、不更新 IP 或密钥。新传入的端口等参数不会覆盖旧值。
- **已有其他节点或端口冲突** 进入下方菜单。没有交互终端时不自动切换。直接回车默认退出。
- **只想看检测结果** 请保存本仓库中的 [install.sh](./install.sh)，在脚本所在目录执行 `sudo bash install.sh scan`。此命令不安装依赖、不改服务、不显示串码。使用已下载的脚本可以继续执行下方的维护命令。

## 检测到旧服务时如何选择

| 选项 | 操作 | 对旧服务的影响 |
| --- | --- | --- |
| 1 | 保留旧节点，另选端口共存 | 推荐。分别选择新的 UDP、TCP 端口，回车使用当前建议。保留旧服务及其文件，不调全机内核参数。 |
| 2 | 备份后切换 | 选择要停用的服务编号，先准备并校验新程序，再备份、核对旧配置。只有输入大写 `REPLACE` 才切换。 |
| 3 | 查看状态 | 刷新已识别的服务、开机设置及端口，再回到菜单。 |
| 0 | 退出 | 不安装新节点，不停用旧服务。 |

**选择 2 会中断选中服务的连接。** 若选择面板，面板以及受它管理的节点可能一起离线。新节点将使用新的密钥和串码。未选中的服务不会被主动停用。未知进程、网站服务、无法确认归属的端口和非标准部署不会被强制接管。遇到这些情况请选 1。旧配置仍保留在原处。取消确认会保留已创建的备份及安装的基础依赖。

切换前会把列出的旧配置、已识别的服务文件和状态备份到 `/var/backups/dual-proxy/legacy-时间-随机编号/`。请保护好该目录，备份包含明文凭据。目录中的 `恢复说明.txt` 记录原有启用和运行状态。切换失败时脚本会尝试恢复原状态。若需手动切回，先确认新服务已卸载及端口空闲，再核对说明。**旧服务备份不能用本项目的 restore 命令直接导入。**

### 检测边界

检查 Hysteria、Xray、X-UI / 3X-UI、sing-box、V2Ray 的常见服务、路径和进程，也会检查目标端口及部分 Web 服务。停止但已设自启的服务也会列出。旧配置中的端口只作保守预警。非标准路径、容器、外部数据库、定时启动及符号链接目标可能无法识别或完整备份。涉及面板和重要数据时应另行保留完整备份。

安装模式在精简系统上可能先通过系统源补齐检测所需的 Python 3。扫描模式要求已有 Python 3.10+ 和标准库。系统依赖与备份不会因取消安装而删除。常规安装默认尝试 BBR 和缓冲设置，传入 `TUNE=0` 可跳过。共存与切换模式自动跳过。

### 安装后核对

- 使用终端提示的实际端口设置云安全组和防火墙。共存时的建议起始值是 UDP 18443、TCP 14443，实际端口以终端输出为准。脚本不更改防火墙。
- 服务器需要能连接 GitHub 发布包和配置的 REALITY 目标。脚本会查询公网 IPv4，必要时通过 `PUBLIC_IP` 指定入站 IPv4。不适用于 IPv6 单栈。
- 安装检查不能代替公网连接测试。请从另一台设备核对两个节点。

## 查看节点和校验证书

在可信 SSH 交互终端重新运行 `sudo bash install.sh`，检查通过后即可再次复制原来的两条串码。不会重新生成密钥，不会重启服务。若只想检查状态，用 `sudo bash install.sh status`。

**节点链接包含登录凭据。** 终端回滚缓冲、会话录制和屏幕共享可能保留这些内容。检查失败、输出重定向到文件、通过管道输出或没有分配终端时，脚本不会自动显示串码。即使导出副本丢失，交互安装检查通过后仍能从已校验的内部原件显示链接。

也可以直接查看已保存的导出文件。常规安装使用第一条，共存及切换安装使用第二条。

```bash
sudo cat /root/proxy_nodes.txt
sudo cat /root/dual_proxy_nodes.txt
```

如果仅删除了导出的节点文件，运行 `sudo bash install.sh export-links` 可以从内部原件重建副本。此命令不显示密钥，不替换任何已有文件，也不重启服务。缺少该副本不再阻止备份或卸载。若副本内容、权限或原件异常，脚本仍会停止以保护数据。

第一行是 Hysteria 2，第二行是 VLESS。文件包含完整凭据，不要上传、截图或粘贴到公开日志。

Hysteria 使用自签名证书。官方客户端的链接同时带有 `insecure=1` 和 `pinSHA256`，由证书指纹校验服务器身份。**若客户端忽略指纹而仅开启“跳过验证”，请勿使用该导入结果。** 请用支持指纹校验的客户端，核对导入后的指纹与以下可信终端输出一致。大小写和冒号格式可不同。不要只打开“跳过验证”。

```bash
sudo openssl x509 -in /opt/dual-proxy/private/server.crt -noout -fingerprint -sha256
```

参考 [Hysteria 官方分享链接规范](https://v2.hysteria.network/docs/developers/URI-Scheme/) 和 [官方 TLS 客户端配置](https://v2.hysteria.network/docs/advanced/Full-Client-Config/#tls)。

## 可选配置

仅首次安装读取节点参数。以下示例改用 TCP 1443，并跳过内核调整。

```bash
sudo env REALITY_PORT=1443 NODE_PREFIX='我的节点' TUNE=0 bash install.sh
```

| 参数 | 默认值 | 作用 |
| --- | --- | --- |
| `HY2_PORT` | `8443` | Hysteria UDP 端口 |
| `REALITY_PORT` | `443` | Xray TCP 端口 |
| `PUBLIC_IP` | 自动查询 | 写入分享链接的公网 IPv4 |
| `NODE_PREFIX` | `US-SV` | 节点名称前缀，支持中文 |
| `HY2_MASQ_DOMAIN` | `www.bing.com` | 自签证书域名及 Hysteria 原配置中的 HTTPS 目标 |
| `REALITY_SNI` | `www.apple.com` | REALITY 的 TLS 目标，需能从服务器通过 TCP 443 连接并完成 TLS 1.3 验证 |
| `TUNE` | `1` | 常规首装或恢复时设为 `0` 可不调整内核 |

## 检查、备份和恢复

```bash
sudo bash install.sh status
sudo bash install.sh backup
```

首次安装成功时和卸载前会自动备份本项目配置。备份在 `/var/backups/dual-proxy/`，包含私钥、密码、证书和节点链接。备份以仅 root 可读的形式保存在本机，未额外加密。请做好服务器访问控制。备份编号是子目录名。

**卸载会断开连接。** 仅在确定要移除本脚本管理的两个服务时执行。

```bash
sudo bash install.sh uninstall --yes
```

卸载会保留备份和已安装的系统依赖。脚本只尝试恢复它修改过且仍保持该值的内核参数。若安装目录、受管配置或服务文件出现异常，脚本会停止，请先保留现场并检查。

仅在本机已经卸载、地址未变且原端口可用时恢复。把下方的 `BACKUP_ID` 换成实际编号。恢复时会重新下载并核验程序，沿用备份中的 IP、端口和密钥。

```bash
sudo bash install.sh restore BACKUP_ID
```

## 排查问题

```bash
sudo systemctl status dual-proxy-hy2 dual-proxy-xray --no-pager
sudo journalctl -u dual-proxy-hy2 -u dual-proxy-xray -n 50 --no-pager
```

服务分别使用 systemd 的动态用户和只读凭据。诊断日志可能包含客户端地址，请先打码。两个程序位于 `/opt/dual-proxy/`，敏感配置位于其 `private/` 目录。脚本在启动失败时会尝试撤回本次创建的服务、文件和调整，系统依赖不会被移除。断电、强制结束进程或 systemd 无响应可能需要人工检查。

## 版本与验证范围

安装包固定为 [Hysteria 2.14.1](https://github.com/HyNetworks/hysteria/releases/tag/app/v2.14.1) 和 [Xray 26.12.22](https://github.com/XTLS/Xray-core/releases/tag/v26.12.22)，按架构核验内置的 SHA-256。重复执行不会自动升级，请关注上游安全更新。

v1.3 通过 19 个隔离菜单场景和 34 组回归测试。沿用已核验的四份 Linux 程序包与架构。协议测试使用同版本 Windows 官方程序在本机回环地址完成，覆盖 Hysteria 正确与错误指纹、Xray 配置及基于分享链接的 REALITY 握手。服务启停和内核参数回滚在隔离模拟环境测试，尚未在真实 Linux systemd 主机上完成整套安装及公网验收。
