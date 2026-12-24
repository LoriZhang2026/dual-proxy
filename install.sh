#!/usr/bin/env bash
# Revision 1.2. Compatible with existing dual-proxy/1 installations.
# Debian 12+ / Ubuntu 22.04+, systemd, amd64 / arm64. Save as UTF-8 with LF.
# Install only on servers you administer. Use a verified complete file.
set +x
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
umask 077
if (( $# == 0 )); then set -- install; fi
case "$1" in
  -h|--help|help)
    cat <<'HELP'
双协议安装与维护（使用 root 运行，默认 install）
  bash install.sh install            首次安装或重复检查成功后，在交互终端显示两条节点串码
  bash install.sh status             只检查状态，不显示节点串码
  bash install.sh backup             创建仅 root 可读的配置备份
  bash install.sh export-links       从已校验的原件重建缺失的节点文件，不显示凭据
  bash install.sh uninstall --yes    自动备份后卸载本脚本管理的服务和配置
  bash install.sh restore 备份编号    仅在未安装时从本机备份恢复，沿用原 IP 和凭据
首次安装环境变量：
  HY2_PORT=8443  REALITY_PORT=443  NODE_PREFIX=US-SV  PUBLIC_IP=自动检测
  HY2_MASQ_DOMAIN=www.bing.com  REALITY_SNI=www.apple.com  TUNE=1（设为 0 不调内核）
不会修改云防火墙。发现旧版目录、节点文件或占用的端口时拒绝覆盖。
链接含完整凭据。请在可信终端运行，避免录屏或共享屏幕。输出重定向时隐藏串码。
凭据保存在 /root/proxy_nodes.txt，导入 Hysteria 前请确认客户端强制验证 pinSHA256。
HELP
    exit 0 ;;
  install|status|backup|export-links) [[ $# == 1 ]] || { echo "参数错误，参见 --help" >&2; exit 2; } ;;
  restore) [[ $# == 2 && "${2:-}" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{8}$ ]] || { echo "请指定有效的备份编号，不能留空或传入路径" >&2; exit 2; } ;;
  uninstall) [[ $# == 2 && "${2:-}" == --yes ]] || { echo "卸载须明确指定 uninstall --yes" >&2; exit 2; } ;;
  *) echo "未知参数，参见 --help" >&2; exit 2 ;;
esac

fail() { printf '[错误] %s\n' "$*" >&2; exit 1; }
[[ $EUID == 0 ]] || fail "请用 root 运行，例如 sudo bash install.sh"
[[ -r /etc/os-release && -d /run/systemd/system ]] || fail "需要使用 systemd 的 Debian 或 Ubuntu 服务器"
# shellcheck disable=SC1091
. /etc/os-release
case "${ID:-}" in
  debian) [[ ${VERSION_ID:-} =~ ^[0-9]+$ ]] && (( VERSION_ID >= 12 )) || fail "需要 Debian 12 或更新版" ;;
  ubuntu) [[ ${VERSION_ID:-} =~ ^([0-9]+)\.([0-9]+)$ ]] || fail "无法识别 Ubuntu 版本"
          (( 10#${BASH_REMATCH[1]} > 22 || (10#${BASH_REMATCH[1]} == 22 && 10#${BASH_REMATCH[2]} >= 4) )) || fail "需要 Ubuntu 22.04 或更新版" ;;
  *) fail "仅支持 Debian 12+ / Ubuntu 22.04+" ;;
esac
case "$(uname -m)" in x86_64|aarch64) ;; *) fail "仅支持 AMD64 / ARM64" ;; esac
command -v flock >/dev/null || fail "需要 util-linux 中的 flock"
exec 9>>/run/dual-proxy-installer.lock
flock -n 9 || fail "已有安装或维护任务正在运行"
cd /
if [[ ( $1 == install || $1 == restore ) && ! -e /opt/dual-proxy && ! -L /opt/dual-proxy ]]; then
    for path in /etc/hysteria /usr/local/etc/xray /etc/sysctl.d/99-proxy-tuning.conf /root/proxy_nodes.txt; do
        [[ ! -e $path && ! -L $path ]] || fail "检测到旧版文件 $path，停止安装以保护既有节点"
    done
    packages=()
    python3 -I -c 'import ssl, zipfile, ipaddress, secrets, uuid' >/dev/null 2>&1 || packages+=(python3)
    for pair in 'ss:iproute2' 'openssl:openssl' 'curl:curl' 'sysctl:procps'; do
        command -v "${pair%:*}" >/dev/null || packages+=("${pair#*:}")
    done
    [[ -s /etc/ssl/certs/ca-certificates.crt ]] || packages+=(ca-certificates)
    if (( ${#packages[@]} )); then
        printf '正在安装缺少的系统依赖：%s\n' "${packages[*]}"
        (umask 022
         export DEBIAN_FRONTEND=noninteractive
         apt-get -o APT::Update::Error-Mode=any update -qq
         apt-get install --no-install-recommends -y "${packages[@]}")
    fi
    for path in /opt /var/backups /etc/sysctl.d; do
        [[ -d $path ]] || install -d -o root -g root -m 0755 "$path"
    done
fi
command -v python3 >/dev/null || fail "依赖缺失：python3"
python3 -I -c 'import sys, ssl, zipfile, ipaddress; sys.exit(sys.version_info < (3,10))' || fail "需要完整的 Python 3.10+ 标准库"
# 保留锁直到操作结束。传入源码只从此固定的 here-document 读取。
python3 -I - "$@" <<'DUAL_PY'
# Python 3.10+ standard library. No network-fetched installer is executed.
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import platform
import re
import secrets
import shutil
import signal
import socket
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.parse
import uuid
import zipfile

HY_VER, XR_VER = "2.14.1", "26.12.22"
# SHA-256 of official release assets. Never trust a checksum fetched beside the payload.
ASSETS = {
    "x86_64": ("amd64", "64",
               "365d2ad2c8c3c5318930ed85f9ed2c204154af4159da327d44253f66fc200115",
               "70d9c5eaee8950b117c1a00ee118ae1e65d3bfd4217c7447a4b37b0cb9d7d34e"),
    "aarch64": ("arm64", "arm64-v8a",
                "01dc94b66fbe0b59e8ccfcc9884bf86436f705aa85d5ad91b41e4392edc2ac18",
                "8285bb6947cd549abdee391ec022860bdf1230a410b4fc57bd2ecbedbe9c4bd6"),
}
BASE = Path("/opt/dual-proxy")
PRIV = BASE / "private"
LINKS = Path("/root/proxy_nodes.txt")
BACKUPS = Path("/var/backups/dual-proxy")
UNITDIR = Path("/etc/systemd/system")
TUNING = Path("/etc/sysctl.d/99-dual-proxy.conf")
HY, XR = "dual-proxy-hy2.service", "dual-proxy-xray.service"
UNITS = (HY, XR)
MARK = "dual-proxy/1"
FILES = ("profile.json", "server.crt", "server.key", "hy2.json", "xray.json", "nodes.txt")
LEGACY = ("/etc/hysteria", "/usr/local/etc/xray", "/etc/sysctl.d/99-proxy-tuning.conf")
SYSKEYS = ("net.core.default_qdisc", "net.ipv4.tcp_congestion_control",
           "net.core.rmem_max", "net.core.wmem_max")


class Problem(Exception):
    pass


def require(ok, why):
    if not ok:
        raise Problem(why)


def log(msg):
    print(msg, flush=True)


def warn(msg):
    print("[提示] " + msg, file=sys.stderr, flush=True)


def command(*args, check=True, timeout=35):
    # 不回显参数或子进程输出，以免出错时将私钥写到终端或自动化日志中。
    exe = Path(args[0]).name
    try:
        r = subprocess.run([str(a) for a in args], stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise Problem(f"{exe} 超时") from None
    except OSError:
        raise Problem(f"无法执行 {exe}，请检查依赖、架构及挂载权限") from None
    if check:
        require(r.returncode == 0, f"{exe} 失败，退出码 {r.returncode}")
        return r.stdout.decode("utf-8", "replace").strip()
    return r.returncode == 0


def system(*args, check=True):
    return command("systemctl", "--no-pager", *args, check=check, timeout=110)


def exists(p):
    return os.path.lexists(p)


def safe_dir(p, private=False):
    require(not p.is_symlink() and p.is_dir() and p.stat().st_uid == 0 and
            not (p.stat().st_mode & (0o077 if private else 0o022)), f"目录权限不安全：{p}")


def regular(p):
    require(not p.is_symlink() and p.is_file() and p.stat().st_uid == 0 and
            not (p.stat().st_mode & 0o022), f"缺少文件或属主/权限异常：{p}")


def write(p, contents, mode=0o600, replace=False):
    # 同目录原子提交。默认不覆盖已有路径，包括符号链接。
    fd, tmp = tempfile.mkstemp(dir=p.parent, prefix=".dual-")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(contents.encode("utf-8") if isinstance(contents, str) else contents)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, mode)
        if replace:
            os.replace(tmp, p)
        else:
            os.link(tmp, p)
    finally:
        Path(tmp).unlink(missing_ok=True)


def encode(data):
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"


def read(p):
    regular(p)
    return json.loads(p.read_text("utf-8"))


def digest(p):
    h = hashlib.sha256()
    with p.open("rb") as f:
        for part in iter(lambda: f.read(1024 * 1024), b""):
            h.update(part)
    return h.hexdigest()


def addr(s):
    try:
        a = ipaddress.IPv4Address(s)
        return a.is_global and not a.is_multicast and str(a) == s
    except ValueError:
        return False


def public_ip():
    ip = os.getenv("PUBLIC_IP", "")
    if ip:
        require(addr(ip), "PUBLIC_IP 必须为有效公网 IPv4")
        return ip
    for url in ("https://api.ipify.org", "https://ifconfig.me/ip"):
        try:
            ip = command("curl", "-q", "-4fsS", "--proto", "=https", "--max-time", "8",
                         "--max-filesize", "128", url, timeout=12)
            if addr(ip):
                return ip
        except Problem:
            pass
    raise Problem("公网 IPv4 检测失败，请用 PUBLIC_IP 指定服务器实际入站 IPv4")


def domain(s):
    return (isinstance(s, str) and len(s) <= 253 and "." in s and
            not s.rsplit(".", 1)[1].isdigit() and
            all(re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?", part)
                for part in s.split(".")))


def options():
    ports = []
    for k, default in (("HY2_PORT", "8443"), ("REALITY_PORT", "443")):
        value = os.getenv(k, default)
        require(re.fullmatch(r"[1-9][0-9]{0,4}", value) and int(value) <= 65535,
                f"{k} 必须为 1–65535 的十进制整数，不带前导零")
        ports.append(int(value))
    host = os.getenv("HY2_MASQ_DOMAIN", "www.bing.com").lower()
    target = os.getenv("REALITY_SNI", "www.apple.com").lower()
    require(domain(host) and domain(target), "请填写纯 DNS 域名，不能含协议、路径或端口")
    name = os.getenv("NODE_PREFIX", "US-SV").strip()
    require(name and name.isprintable() and len(name) <= 64, "NODE_PREFIX 应为 1–64 个可打印字符")
    require(os.getenv("TUNE", "1") in ("0", "1"), "TUNE 只能为 0 或 1")
    return dict(udp=ports[0], tcp=ports[1], host=host, target=target, name=name)


def fetch(url, dst, expected):
    command("curl", "-q", "-fsSL", "--proto", "=https", "--proto-redir", "=https",
            "--retry", "2", "--connect-timeout", "12", "--max-time", "150",
            "--max-filesize", "100000000", "-o", dst, url, timeout=475)
    require(dst.is_file() and dst.stat().st_size > 0 and digest(dst) == expected,
            f"{dst.name} 下载不完整或 SHA-256 不匹配，已停止")


def binaries(d):
    arch = platform.machine()
    require(arch in ASSETS, "仅支持 x86_64 和 aarch64")
    h, x, hsum, xsum = ASSETS[arch]
    log(f"正在下载并校验 Hysteria {HY_VER} 和 Xray {XR_VER}（{arch}）")
    fetch(f"https://github.com/HyNetworks/hysteria/releases/download/app/v{HY_VER}/hysteria-linux-{h}",
          d / "hysteria", hsum)
    fetch(f"https://github.com/XTLS/Xray-core/releases/download/v{XR_VER}/Xray-linux-{x}.zip",
          d / "xray.zip", xsum)
    with zipfile.ZipFile(d / "xray.zip") as z:
        info = z.getinfo("xray")
        require(0 < info.file_size < 150_000_000, "Xray 压缩包格式异常")
        with z.open(info) as src, (d / "xray").open("xb") as dst:
            shutil.copyfileobj(src, dst)
    (d / "xray.zip").unlink()
    for n in ("xray", "hysteria"):
        (d / n).chmod(0o755)
    require("v" + HY_VER in command(d / "hysteria", "version") and
            XR_VER in command(d / "xray", "version"), "程序版本与预期不一致")


def parse_keys(out):
    fields = {}
    for line in out.splitlines():
        label, _, value = line.partition(":")
        label = label.strip().lower().replace(" ", "")
        if label in ("privatekey", "password(publickey)", "publickey", "password"):
            fields["private" if label == "privatekey" else "public"] = value.strip()
    require(all(re.fullmatch(r"[A-Za-z0-9_-]{43}", fields.get(k, "")) for k in ("private", "public"))
            and fields["private"] != fields["public"], "Xray 密钥生成或解析异常，原始输出已隐藏")
    return fields["private"], fields["public"]


def generate(d, xbin, p):
    host, target = p["host"], p["target"]
    command("openssl", "req", "-new", "-x509", "-newkey", "ec", "-pkeyopt",
            "ec_paramgen_curve:P-256", "-nodes", "-sha256", "-days", "3650",
            "-keyout", d / "server.key", "-out", d / "server.crt", "-subj", "/CN=" + host,
            "-addext", "subjectAltName=DNS:" + host, "-addext", "basicConstraints=critical,CA:FALSE",
            "-addext", "extendedKeyUsage=serverAuth")
    for f in ("server.key", "server.crt"):
        (d / f).chmod(0o600)
    cert_der = ssl.PEM_cert_to_DER_cert((d / "server.crt").read_text("ascii"))
    pin = hashlib.sha256(cert_der).hexdigest()
    priv, pub = parse_keys(command(xbin, "x25519"))
    user = str(uuid.uuid4())
    sid = secrets.token_hex(8)
    auth, obfs = secrets.token_hex(24), secrets.token_hex(16)
    hy = {
        "listen": "0.0.0.0:" + str(p["udp"]),
        "tls": {"cert": "server.crt", "key": "server.key"},
        "quic": {"initStreamReceiveWindow": 16777216, "maxStreamReceiveWindow": 16777216,
                 "initConnReceiveWindow": 33554432, "maxConnReceiveWindow": 33554432},
        "obfs": {"type": "salamander", "salamander": {"password": obfs}},
        "auth": {"type": "password", "password": auth},
        "masquerade": {"type": "proxy", "proxy": {"url": "https://" + host, "rewriteHost": True}}
    }
    xr = {
        "log": {"loglevel": "warning"},
        "inbounds": [{
            "tag": "vless-reality", "listen": "0.0.0.0", "port": p["tcp"], "protocol": "vless",
            "settings": {"clients": [{"id": user, "flow": "xtls-rprx-vision"}], "decryption": "none"},
            "streamSettings": {"network": "raw", "security": "reality", "realitySettings": {
                "show": False, "target": target + ":443", "xver": 0, "serverNames": [target],
                "privateKey": priv, "shortIds": [sid]}},
            "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"]}
        }],
        "outbounds": [{"protocol": "freedom", "tag": "direct"}]
    }
    write(d / "hy2.json", encode(hy))
    write(d / "xray.json", encode(xr))
    write(d / "profile.json", encode(p))
    label = urllib.parse.quote(p["name"], safe="")
    # 官方客户端分别处理常规 CA 验证和证书指纹。必须确认客户端保留并强制校验指纹。
    hy_url = (f"hysteria2://{auth}@{p['ip']}:{p['udp']}/?sni={host}&insecure=1&pinSHA256={pin}"
              f"&obfs=salamander&obfs-password={obfs}#{label}-HY2-Main")
    xr_url = (f"vless://{user}@{p['ip']}:{p['tcp']}?encryption=none&flow=xtls-rprx-vision"
              f"&security=reality&sni={target}&fp=chrome&pbk={pub}&sid={sid}&type=tcp#{label}-Reality-Backup")
    write(d / "nodes.txt", f"{hy_url}\n{xr_url}\n")


def unit(name):
    if name == HY:
        files = ["hy2.json", "server.crt", "server.key"]
        start = f"{BASE}/hysteria server --disable-update-check -c hy2.json"
    else:
        files = ["xray.json"]
        start = f"{BASE}/xray run -config xray.json"
    creds = "".join(f"LoadCredential={n}:{PRIV}/{n}\n" for n in files)
    return f"""# Managed by {MARK}
[Unit]
Description={name} (dual-proxy)
Wants=network-online.target
After=network-online.target

[Service]
Type=exec
DynamicUser=yes
UMask=0077
{creds}ExecStart=/usr/bin/env -C ${{CREDENTIALS_DIRECTORY}} {start}
Restart=on-failure
RestartSec=4
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_BIND_SERVICE
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
"""


def probe(hbin, d, udp, scratch):
    # 实际走一遍分享链接、混淆、TLS 和密码认证，仅访问本机临时 TCP 监听器。
    line = (d / "nodes.txt").read_text("utf-8").splitlines()[0]
    local = re.sub(r"@[^/]+/", f"@127.0.0.1:{udp}/", line, count=1)
    require(re.search(r"[?&]insecure=1&pinSHA256=[0-9a-f]{64}&", local), "缺少证书固定参数")
    conf = scratch / "probe.json"
    write(conf, encode({"server": local}), replace=True)
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(2)
        target = "127.0.0.1:" + str(listener.getsockname()[1])
        ok = command(hbin, "ping", target, "--disable-update-check", "-c", conf,
                     timeout=15, check=False)
        if not ok:
            return False
        try:
            conn, _ = listener.accept()
            conn.close()
            return True
        except socket.timeout:
            return False


def listeners(proto, port):
    require(proto in ("tcp", "udp") and type(port) is int and 1 <= port <= 65535, "端口信息无效")
    return command("ss", "-Hlnpt" if proto == "tcp" else "-Hlnpu", f"sport = :{port}")


def preflight(p):
    for path in [BASE, LINKS, TUNING, *(Path(s) for s in LEGACY)]:
        require(not exists(path), f"发现已有路径 {path}，为保护旧节点已停止，未覆盖")
    for u in UNITS:
        for path in [UNITDIR / u, UNITDIR / (u + ".d"), UNITDIR / "multi-user.target.wants" / u]:
            require(not exists(path), f"发现已有 systemd 文件 {path}，已停止")
        state = system("show", "--property=LoadState", "--value", u)
        require(state == "not-found", f"systemd 中已存在 {u}，已停止")
    for proto in ("udp", "tcp"):
        port = p[proto]
        require(not listeners(proto, port), f"{proto.upper()} {port} 已被占用，未停止任何现有服务")
    for path in (BASE.parent, LINKS.parent, UNITDIR, BACKUPS.parent, TUNING.parent):
        safe_dir(path)
    if exists(BACKUPS):
        safe_dir(BACKUPS, private=True)


def target_check(p):
    # 只检测配置中指定的单个 REALITY 目标。不会因网络阻断而报告部署成功。
    host = p["target"]
    try:
        tls = ssl.create_default_context()
        tls.minimum_version = ssl.TLSVersion.TLSv1_3
        tls.set_alpn_protocols(["h2", "http/1.1"])
        with socket.create_connection((host, 443), timeout=8) as sock:
            with tls.wrap_socket(sock, server_hostname=host) as peer:
                if peer.selected_alpn_protocol() != "h2":
                    warn("REALITY 目标未协商 HTTP/2，建议核对目标兼容性")
    except OSError:
        raise Problem(f"无法与 {host}:443 完成受信任的 TLS 1.3 握手，请检查时间、DNS 和出站连接") from None


def running(p):
    for u, proto in [(HY, "udp"), (XR, "tcp")]:
        if not system("is-active", "--quiet", u, check=False):
            return False
        pid = system("show", "--property=MainPID", "--value", u)
        if not pid.isdecimal() or int(pid) <= 1 or f"pid={pid}," not in listeners(proto, p[proto]):
            return False
    return True


def health(p):
    deadline = time.monotonic() + 20
    for name in UNITS:
        require(system("is-enabled", "--quiet", name, check=False), name + " 未启用开机启动")
    while not running(p):
        require(time.monotonic() < deadline, "服务未稳定启动，或端口并非由预期进程监听")
        time.sleep(0.6)
    with tempfile.TemporaryDirectory(dir=PRIV) as tmp:
        require(probe(BASE / "hysteria", PRIV, p["udp"], Path(tmp)), "Hysteria 本机指纹/认证测试失败")
    time.sleep(1)
    require(running(p), "服务在就绪检查期间退出")
    log(f"本机检查通过：Hysteria UDP {p['udp']}（含认证），Xray TCP {p['tcp']}（配置及监听进程）")


def sysget(key):
    return command("sysctl", "-n", key)


def sysset(key, value):
    require(key in SYSKEYS and re.fullmatch(r"[A-Za-z0-9_-]+", value), "不支持的内核参数")
    command("sysctl", "-q", "-w", key + "=" + value)
    require(sysget(key) == value, f"内核参数 {key} 未生效")


def tuning_text(changes):
    return "# Managed by " + MARK + "\n" + "".join(f"{k} = {v[1]}\n" for k, v in changes.items())


def untune(changes):
    if not changes:
        return
    if exists(TUNING):
        regular(TUNING)
        require(TUNING.read_text("utf-8") == tuning_text(changes), f"{TUNING} 已被修改，请先人工核对")
        TUNING.unlink()
    for key, (old, new) in reversed(list(changes.items())):
        try:
            if sysget(key) == new:
                sysset(key, old)
            else:
                warn(f"{key} 已改变，保留当前值")
        except Problem:
            warn(f"无法自动恢复 {key}，原值为 {old}，请核查")


def tune(changes):
    if os.getenv("TUNE", "1") == "0":
        log("已按 TUNE=0 跳过系统网络参数修改")
        return
    try:
        wanted = {}
        available = "net.ipv4.tcp_available_congestion_control"
        if "bbr" not in sysget(available).split() and shutil.which("modprobe"):
            command("modprobe", "tcp_bbr", check=False)
        if "bbr" in sysget(available).split():
            wanted.update({SYSKEYS[0]: "fq", SYSKEYS[1]: "bbr"})
        else:
            warn("内核当前没有提供 BBR，保留原拥塞控制算法")
        for k in SYSKEYS[2:]:
            if int(sysget(k)) < 16777216:
                wanted[k] = "16777216"
        for k, new in wanted.items():
            old = sysget(k)
            if old != new:
                require(re.fullmatch(r"[A-Za-z0-9_-]+", old), "无法记录原内核参数")
                changes[k] = [old, new]
                try:
                    sysset(k, new)
                except Problem:
                    if sysget(k) == old:
                        changes.pop(k)
                    raise
        if changes:
            write(TUNING, tuning_text(changes), 0o644)
        log("当前 TCP 拥塞控制算法：" + sysget(SYSKEYS[1]))
    except (Problem, OSError, ValueError) as e:
        warn("网络参数调整未完成，正在撤回本次调整：" + type(e).__name__)
        untune(changes)
        changes.clear()


def hashes(d):
    result = {}
    for n in FILES:
        regular(d / n)
        require(not ((d / n).stat().st_mode & 0o077), f"{n} 文件权限过宽")
        result[n] = digest(d / n)
    return result


def backup(d):
    if not exists(BACKUPS):
        BACKUPS.mkdir(mode=0o700)
    safe_dir(BACKUPS, private=True)
    token = time.strftime("%Y%m%d-%H%M%S-") + secrets.token_hex(4)
    dest = BACKUPS / token
    before = hashes(d)
    dest.mkdir(mode=0o700)
    for n in FILES:
        write(dest / n, (d / n).read_bytes())
    require(before == hashes(dest), "备份完整性检查失败")
    write(dest / "manifest.json", encode({"format": MARK, "sha256": before}))
    log(f"已保存仅 root 可读的配置备份：{dest}")
    return token


def source(token):
    require(re.fullmatch(r"[0-9]{8}-[0-9]{6}-[a-f0-9]{8}", token), "请填写备份目录的名称，不含路径")
    src = BACKUPS / token
    safe_dir(BACKUPS, private=True)
    safe_dir(src, private=True)
    m = read(src / "manifest.json")
    require(m["format"] == MARK and hashes(src) == m["sha256"], "备份校验失败，未恢复")
    return src


def metadata():
    safe_dir(BASE)
    safe_dir(PRIV, private=True)
    m = read(PRIV / "state.json")
    require(m["format"] == MARK, "安装标记不匹配，拒绝处理")
    return m


def check_install():
    m = metadata()
    for n in ("xray", "hysteria"):
        regular(BASE / n)
        require(m["bin"][n] == digest(BASE / n), f"{n} 文件完整性校验失败")
    for name in UNITS:
        regular(UNITDIR / name)
        require((UNITDIR / name).read_text("utf-8") == unit(name), f"{name} 已改变，拒绝覆盖")
    require(hashes(PRIV) == m["sha256"], "配置发生变化，原文件已保留。请核对备份")
    if exists(LINKS):
        verify_export(m)
    return m


def verify_export(m):
    # 对已有副本严格核验。即使是断开的符号链接也不能当作“缺失”处理。
    regular(LINKS)
    require(LINKS.stat().st_mode & 0o077 == 0 and digest(LINKS) == m["sha256"]["nodes.txt"],
            f"{LINKS} 内容或权限异常，未覆盖")


def show_install_links():
    # Python 源码由 Bash here-document 传入，判断终端必须检查 stdout 而不是 stdin。
    path = PRIV / "nodes.txt"
    if not sys.stdout.isatty():
        view = LINKS if exists(LINKS) else path
        log(f"输出未连接到交互终端，已隐藏串码。请在可信终端执行 sudo cat {view}")
        return
    m = metadata()
    regular(path)
    data = path.read_bytes()
    require(path.stat().st_mode & 0o077 == 0 and hashlib.sha256(data).hexdigest() == m["sha256"]["nodes.txt"],
            "内部节点文件校验失败，未显示串码")
    lines = data.decode("ascii").splitlines()
    require(len(lines) == 2 and lines[0].startswith("hysteria2://") and lines[1].startswith("vless://")
            and all(s.isprintable() and " " not in s for s in lines), "节点链接格式异常，未显示串码")
    log("\n节点串码（含完整凭据，请勿公开或截图分享）")
    log("\n[1] Hysteria 2")
    log(lines[0])
    log("\n[2] VLESS + REALITY")
    log(lines[1])


def export_links():
    m = check_install()
    safe_dir(LINKS.parent)
    if exists(LINKS):
        log(f"{LINKS} 已存在且校验通过，未改动")
        return
    data = (PRIV / "nodes.txt").read_bytes()
    require(hashlib.sha256(data).hexdigest() == m["sha256"]["nodes.txt"], "原件校验失败")
    write(LINKS, data)
    verify_export(m)
    log(f"已从原件重建 {LINKS}，凭据未变")


def status():
    m = check_install()
    p = read(PRIV / "profile.json")
    command(BASE / "xray", "run", "-test", "-config", PRIV / "xray.json")
    health(p)
    target_check(p)
    for key, (_, expected) in m["tuning"].items():
        if sysget(key) != expected:
            warn(f"{key} 当前值与安装时不同")
    if "PUBLIC_IP" in os.environ and os.getenv("PUBLIC_IP") != p["ip"]:
        warn("传入的 PUBLIC_IP 与原链接不同。重复运行不会重写节点地址")
    if any(k in os.environ for k in ("HY2_PORT", "REALITY_PORT", "REALITY_SNI", "HY2_MASQ_DOMAIN", "NODE_PREFIX", "TUNE")):
        warn("已安装，本次忽略新端口、域名、名称及网络调优设置")
    log(f"已安装，原凭据保持不变。链接保存的 IPv4 为 {p['ip']}，未验证公网入站可达性")
    if exists(LINKS):
        log(f"节点文件为 {LINKS}")
    else:
        warn(f"导出的 {LINKS} 不存在，内部原件校验通过。可运行 bash install.sh export-links 重建副本")


def install(token=None):
    if token is not None:
        require(re.fullmatch(r"[0-9]{8}-[0-9]{6}-[a-f0-9]{8}", token), "恢复需要有效的备份编号")
    if exists(BASE):
        require(token is None, "恢复前请先备份并卸载当前版本，禁止覆盖式恢复")
        log("检测到已有目录，仅执行完整性及健康检查，不更新版本或重置凭据")
        status()
        return
    require(os.getenv("TUNE", "1") in ("0", "1"), "TUNE 只能为 0 或 1")
    src = source(token) if token is not None else None
    p = read(src / "profile.json") if src else options()
    preflight(p)
    if src:
        require(addr(p["ip"]), "备份的 IPv4 无效")
        log(f"将恢复备份的 IP、端口和原凭据，IP 为 {p['ip']}")
    else:
        p["ip"] = public_ip()
        log(f"用于生成链接的 IPv4 为 {p['ip']}")
    target_check(p)
    with tempfile.TemporaryDirectory(prefix=".dual-", dir=BASE.parent) as tmp:
        stage = Path(tmp) / "app"
        private = stage / "private"
        stage.mkdir(mode=0o700)
        private.mkdir(mode=0o700)
        binaries(stage)
        if src:
            for n in FILES:
                write(private / n, (src / n).read_bytes())
            require(hashes(private) == read(src / "manifest.json")["sha256"], "恢复时备份内容改变")
        else:
            generate(private, stage / "xray", p)
        command("openssl", "x509", "-in", private / "server.crt", "-checkend", "0", "-noout")
        command(stage / "xray", "run", "-test", "-config", private / "xray.json")
        m = {"format": MARK, "sha256": hashes(private), "tuning": {},
             "bin": {n: digest(stage / n) for n in ("xray", "hysteria")}}
        write(private / "state.json", encode(m))
        preflight(p)
        stage.chmod(0o755)
        publish(stage, p, m)
    log(f"安装完成。请核对云安全组及系统防火墙：UDP {p['udp']}，TCP {p['tcp']}。")
    log(f"只在可信终端用 sudo cat {LINKS} 查看节点。请确认客户端强制校验 pinSHA256。")


def publish(stage, p, m):
    # 只操作本次确实创建的文件。旧版安装在 preflight 阶段即退出。
    created = []
    started = False
    stage.rename(BASE)
    try:
        for name in UNITS:
            write(UNITDIR / name, unit(name), 0o644)
            created.append(UNITDIR / name)
        system("daemon-reload")
        started = True
        system("enable", "--now", *UNITS)
        health(p)
        write(LINKS, (PRIV / "nodes.txt").read_bytes())
        created.append(LINKS)
        tune(m["tuning"])
        write(PRIV / "state.json", encode(m), replace=True)
        check_install()
        verify_export(m)
        backup(PRIV)
    except BaseException:
        warn("部署失败，正在撤回本次安装创建的服务和文件")
        if started:
            # systemctl enable --now 即使只启动了其中一个单元也可能整体返回失败。
            for name in UNITS:
                if not system("disable", "--now", name, check=False):
                    warn(f"{name} 未能正常禁用，请检查 systemctl status {name}")
            for name in UNITS:
                if system("is-active", "--quiet", name, check=False):
                    raise Problem(f"{name} 仍在运行，保留相关文件，请人工检查") from None
        untune(m["tuning"])
        for path in reversed(created):
            path.unlink(missing_ok=True)
        BASE.rename(stage)
        if not system("daemon-reload", check=False):
            warn("请手动执行 systemctl daemon-reload")
        raise


def uninstall():
    m = check_install()
    require({p.name for p in BASE.iterdir()} == {"hysteria", "xray", "private"}
            and {p.name for p in PRIV.iterdir()} == set(FILES) | {"state.json"},
            "安装目录中发现额外文件，已停止卸载")
    if m["tuning"] and exists(TUNING):
        regular(TUNING)
        require(TUNING.read_text("utf-8") == tuning_text(m["tuning"]), "网络参数文件已被修改，保留现有安装")
    had_export = exists(LINKS)
    if had_export:
        verify_export(m)
    token = backup(PRIV)
    system("disable", "--now", *UNITS)
    for name in UNITS:
        require(not system("is-active", "--quiet", name, check=False), name + " 仍在运行，未删除文件")
    untune(m["tuning"])
    for name in UNITS:
        (UNITDIR / name).unlink()
    system("daemon-reload")
    if had_export and exists(LINKS):
        verify_export(m)
        LINKS.unlink()
    for n in FILES + ("state.json",):
        (PRIV / n).unlink()
    PRIV.rmdir()
    for n in ("xray", "hysteria"):
        (BASE / n).unlink()
    BASE.rmdir()
    log(f"已卸载本脚本管理的服务和文件，保留配置备份。原机恢复：bash install.sh restore {token}")


def interrupted(signum, frame):
    raise KeyboardInterrupt


def main(args):
    signal.signal(signal.SIGTERM, interrupted)
    signal.signal(signal.SIGHUP, interrupted)
    if args == ["install"]:
        install()
        show_install_links()
    elif args == ["status"]:
        status()
    elif args == ["export-links"]:
        export_links()
    elif args == ["backup"]:
        check_install()
        backup(PRIV)
    elif len(args) == 2 and args[0] == "restore":
        install(args[1])
    elif args == ["uninstall", "--yes"]:
        uninstall()
    else:
        raise Problem("参数错误，请运行 bash install.sh --help")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except KeyboardInterrupt:
        warn("已中断，请核对服务和文件状态")
        sys.exit(130)
    except Exception as error:
        if isinstance(error, Problem):
            reason = str(error)
        elif isinstance(error, OSError):
            reason = f"文件系统或系统调用失败，errno={error.errno}"
        else:
            reason = type(error).__name__ + "，为保护凭据已隐藏原始输出"
        print("[错误] " + reason, file=sys.stderr)
        print("服务日志可在可信终端查看：journalctl -u dual-proxy-hy2 -u dual-proxy-xray -n 50 --no-pager",
              file=sys.stderr)
        sys.exit(1)
DUAL_PY
