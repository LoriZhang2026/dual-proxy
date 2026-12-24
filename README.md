# 双协议服务器安装脚本 v1.2

在自己管理的 Debian 12+ 或 Ubuntu 22.04+ 服务器上安装 Hysteria 2 和 Xray VLESS + REALITY。支持 AMD64、ARM64，使用 systemd。首次安装生成独立密钥。首次安装成功或重复运行检查通过后，交互终端会显示两条完整节点串码，分别是 Hysteria 2 和 VLESS + REALITY。

**若已用原始的 `deploy_clean_dual_proxy(1).sh` 安装，请先停下。** 脚本不接管原版目录或其他软件创建的同名文件，也不自动迁移旧节点。请不要为了通过检查直接删除旧配置。新版的恢复命令仅接受它自己生成的完整备份。

## 已经装过一次

如果先前使用的是本项目的安装脚本，优先用 `sudo bash install.sh status` 检查。v1.2 可识别此前修复版使用的安装目录和备份。重复执行安装命令会检查并显示原来的两条链接，不会重置密钥、切换 IP、应用新端口、重启服务或更新程序。检查会临时创建本地测试文件，并连接已配置的 REALITY 目标。检测失败时先查看报错，无需直接重装。

如果先前使用的是原始的 `deploy_clean_dual_proxy(1).sh`，原版重跑会重新生成凭据。当前脚本会在检测到旧目录或原节点文件时停止。其他工具安装的节点若使用不同路径、不同端口，可能不会被识别。

如果机器没有安装记录，`install` 会全新安装。卸载后若需沿用原链接，请用 `restore` 加完整备份编号，空编号会被拒绝。

## 从私有仓库一键安装

**只在自己管理的可信服务器上运行。** 本仓库为私有，匿名下载地址无法使用。如果不想在服务器上保存 GitHub 登录信息，可以先在个人电脑上下载 [install.sh](./install.sh)，用 SSH 文件传输到服务器，然后按下节方式运行。

服务器已安装 [GitHub CLI](https://cli.github.com/) 且当前用户有此仓库的读取权限时，可在交互式 Bash 终端直接复制下面一行。它会下载指定提交的脚本，核对 SHA-256，再以 root 权限运行。临时文件会自动清除，重复运行会显示原节点串码。

```bash
( set -eu; f=$(mktemp); trap 'rm -f -- "$f"' EXIT; gh api --hostname github.com -H 'Accept: application/vnd.github.raw+json' 'repos/LoriZhang2026/dual-proxy/contents/install.sh?ref=d4e963cb3c71ac3e7be2d38296df09a5e6899075' > "$f"; printf '%s  %s\n' '93a8e5ebdd31830b2f088386a5357bb6d5bfb93fd927f0955c3d6c851f29657a' "$f" | sha256sum -c -; if (( EUID == 0 )); then bash "$f"; else sudo bash "$f"; fi )
```

如果已安装 GitHub CLI 但尚未登录，可在可信服务器用 `gh auth login --hostname github.com` 完成登录。请勿把令牌写进脚本、仓库或分享链接。若要长期在本地运行 `status`、`backup` 等命令，请保留校验过的脚本副本。

v1.2 的 SHA-256 为 `93a8e5ebdd31830b2f088386a5357bb6d5bfb93fd927f0955c3d6c851f29657a`。本仓库中的 [SHA256SUMS](./SHA256SUMS) 可用于核对下载文件。脚本版本对应 [d4e963c](https://github.com/LoriZhang2026/dual-proxy/commit/d4e963cb3c71ac3e7be2d38296df09a5e6899075)。

## 从已下载的文件运行

把 `install.sh` 放到服务器当前目录，在可信终端执行以下命令。使用 root 登录时可省略 `sudo`。

```bash
sudo bash install.sh
```

- 服务器需能访问 GitHub 发布包、系统软件源和配置的 REALITY 目标。缺少的依赖会从系统软件源安装。需要 Bash、systemd 和标准的 util-linux 工具。
- 默认使用 **UDP 8443** 和 **TCP 443**。检查云安全组与系统防火墙，建议仅向需要的来源开放。脚本不改防火墙，不停止占用端口的程序。
- 自动查询公网 IPv4 时会访问 api.ipify.org，必要时再访问 ifconfig.me。多 IP 或 NAT 服务器请用 `PUBLIC_IP` 指定实际入站地址，并确认端口映射。IPv6 单栈服务器不适用。
- 默认会尝试启用 BBR、fq 和增大 UDP 缓冲上限。这些是全机设置，不希望调整时用 `sudo env TUNE=0 bash install.sh`。内核不支持时会提示并保留原设置。
- 完成提示代表安装和本机检查已通过。用另一台设备分别连接两个节点，才能确认公网路由、防火墙和客户端兼容性。

## 查看节点和校验证书

在可信 SSH 交互终端重新运行 `sudo bash install.sh`，检查通过后即可再次复制原来的两条串码。不会重新生成密钥，不会重启服务。若只想检查状态，用 `sudo bash install.sh status`。

**节点链接包含登录凭据。** 终端回滚缓冲、会话录制和屏幕共享可能保留这些内容。检查失败、输出重定向到文件、通过管道输出或没有分配终端时，脚本不会自动显示串码。即使导出副本丢失，交互安装检查通过后仍能从已校验的内部原件显示链接。

也可以直接查看已保存的导出文件。

```bash
sudo cat /root/proxy_nodes.txt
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
| `TUNE` | `1` | 首装或恢复时设为 `0` 可不调整内核 |

## 检查、备份和恢复

```bash
sudo bash install.sh status
sudo bash install.sh backup
```

首次安装和卸载前会自动备份。备份在 `/var/backups/dual-proxy/`，包含私钥、密码、证书和节点链接。备份以仅 root 可读的形式保存在本机，未额外加密。请做好服务器访问控制。备份编号是子目录名。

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

本版本核验了四份 Linux 安装包与架构。协议测试使用同版本 Windows 官方程序在本机回环地址完成，覆盖 Hysteria 正确与错误指纹、Xray 配置及基于分享链接的 REALITY 握手。服务启停和内核参数回滚在隔离模拟环境测试，尚未在真实 Linux systemd 主机上完成整套安装及公网验收。
