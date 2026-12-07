# SSID for Clash 2.0

[English](./README.md) | **简体中文**

一个面向 **Asuswrt-Merlin 3006**（已实机验证：**ASUS RT-BE86U / 3006.102.9**）的原生 Web UI Addon，用于将路由器中的某一个独立 **SDN / VLAN Wi-Fi（SSID）** 安全绑定到已安装的 **Clash for Merlin（Mihomo 内核）**，实现 **Fail-Closed 透明代理（IPv4 TCP/UDP TProxy + DNS 接管）**，同时保持主 LAN 原生直连，并支持跨网段局域网互通与 Bonjour / AirPlay 发现。

> **设计定位**：本插件专注于“独立 Wi-Fi 到 Mihomo 的流量编排、安全边界与状态守护”，**不包含** Clash/Mihomo 内核、订阅或规则集，也**绝不自动改写你的 Mihomo YAML 或重启内核**。

---

## 为什么做这个 Addon？

在家庭或个人网络中，常见的透明代理方案通常面临两难：
- **主网全局透明代理**：容易影响家人设备、智能家居、国内业务或对稳定性敏感的终端；
- **终端各自运行代理客户端**：Apple TV、游戏机、访客手机或临时设备配置繁琐；
- **手工写 `iptables` 脚本绑访客网**：防火墙重建易失效、Clash 异常时易发生 IPv4/IPv6 流量泄露、主网设备无法 AirPlay 互访，且在 Clash 页面误改配置就会静默断网。

**SSID for Clash 2.0** 的目标是提供一条干净、可观测、可回滚的中间路线：
- **主 Wi-Fi 零侵入**：保持路由器原本的上网路径与 DNS 策略；
- **代理 Wi-Fi 即连即用**：设备连接绑定的独立 SSID 即可享受基于 Mihomo 规则的分流透明代理；
- **跨网段体验完整**：代理 Wi-Fi 与主 LAN 双向互通，自动配置 Avahi mDNS 反射，支持 AirPlay 投屏与局域网设备发现；
- **工程化防呆与安全边界**：Fail-Closed 防泄露、Clash UI 写前配置保护、可视化健康体检、一键解绑与带回滚的安装/卸载器。

---

## 核心特性

- **原生 SDN / VLAN 自动识别**：读取梅林 3006 的 `sdn_rl` / `vlan_rl` / `subnet_rl` / `apg*_ssid` 等 NVRAM 表并与内核接口/路由状态交叉验证，仅允许绑定启用中且与主 LAN 网段不重叠的独立 Wi-Fi。
- **IPv4 全栈 TProxy + DNS 透明接管**：
  - TCP/UDP 流量经 `xt_TPROXY`（`mark 0x40000000`、`table 154`、`priority 19`）转发至 Mihomo `17890`；
  - TCP/UDP `53` 端口经 `DNAT` 转发至绑定网桥网关的 `1053`（Mihomo `redir-host` DNS）；
  - 自动绕过本地地址、主 LAN 及 RFC 保留网段。
- **默认 Fail-Closed 与 IPv6 阻断**：
  - 先部署 `PW54_FWD` 丢弃规则再开启透明代理，Mihomo 停止或异常时代理 Wi-Fi 不会静默直出 WAN；
  - 通过 `ip6tables`（`PW54_*`）阻断绑定网桥的 IPv6 流量，防止 IPv6 旁路泄露。
- **主 LAN 双向互通 & Bonjour (mDNS) 转发**：
  - 允许代理 Wi-Fi 与主 LAN 子网双向通信、路由器管理端口（`80,8443,9090`）及 mDNS（`224.0.0.251:5353`）访问；
  - 自动托管 `/jffs/configs/avahi-daemon.conf.add` 开启 `enable-reflector=yes`，支持跨网段 AirPlay / Bonjour 服务发现（若检测到管理员自定义配置则拒绝覆盖）。
- **原子化规则对账与自愈**：
  - 独立管理 `PW54_*` 防火墙链（`PW54_IN`、`PW54_FWD`、`PW54_DNS`、`PW54_PRE`、`PW54_OUT`），采用规范化全链对比与 `iptables-restore --noflush` / `ip6tables-restore --noflush` 单表原子更新，遇到外部规则引用或策略路由冲突时拒绝修改；
  - 集成 `services-start`、`firewall-start`、`service-event` 钩子与 60 秒 Cron（`ProxyWifiReconcile`），应对固件防火墙重建与网络重启。
- **原生梅林 Web UI 与双层健康检测**：
  - 在路由器后台提供 **SSID for Clash** 独立页面，支持选择 SSID 绑定/切换/解绑，并提供梅林网络设置、Clash、MetaCubeXD 快捷入口；
  - 后台巡检持续校验 Mihomo 进程、`17890`/`1053` TCP/UDP 监听、`/yml/json` 配置契约与安全检查项（`7890` 监听范围、API 密钥）；
  - 支持按需触发主动探测（DNS 端口/解析检测 + `MATCH` 代理组测速，首次失败自动重试一次）。
- **Clash UI 配置守卫（不篡改 YAML）**：
  - 向兼容的 `clashUI.asp` 注入写前校验与乐观冲突检测，当代理 Wi-Fi 处于绑定状态时，阻止在 Clash 界面中误保存不兼容的配置（如关闭 DNS、启用 `fake-ip`、修改 `tproxy-port` 等）。
- **安全安装 / 卸载 / 迁移与离线测试**：
  - 提供 `--check` 预检、`SHA256SUMS` 完整性校验与失败自动回滚；
  - 附带离线自动化测试套件（Shell/UI 语法、Clash UI 守卫边界、防火墙 Mock、重试逻辑、安装卸载隔离回归测试）。

---

## 工作原理概览

```text
[客户端连接绑定的独立 SSID (如 VLAN 52 / br54 / 192.168.52.0/24)]
        │
        ├──► IPv6 流量 ──────────────────────────► ip6tables (PW54_*) DROP（防泄露）
        │
        ├──► 访问主 LAN / mDNS (5353) ───────────► 放行互通 + Avahi Reflector（AirPlay/Bonjour）
        │
        ├──► DNS 请求 (TCP/UDP 53) ──────────────► iptables nat (PW54_DNS) DNAT ──► <网关>:1053 (Mihomo redir-host)
        │
        ├──► 外网流量 (IPv4 TCP/UDP) ────────────► iptables mangle (PW54_PRE) TPROXY (mark 0x40000000)
        │                                              │
        │                                              ▼
        │                                      ip rule pref 19 -> table 154 (local 0.0.0.0/0 dev lo)
        │                                              │
        │                                              ▼
        │                                      Mihomo :17890 (按你的现有 Rules 走代理或 DIRECT)
        │
        └──► 未被接管的直出外网流量 ─────────────► iptables filter (PW54_FWD) DROP（Fail-Closed）

[主 Wi-Fi / 有线 LAN (br0)] ─────────────────────► 完全不受影响，保持原有路由与 DNS 策略
```

---

## 环境要求与兼容性

- **路由器与固件**：ASUS **RT-BE86U**，Asuswrt-Merlin 3006 系列（已实机验证基线：`3006.102.9`）。当前安装器显式校验 `productid == RT-BE86U`，**不是**任意梅林型号的通用安装器。
- **前置插件**：已安装并正常运行兼容的 `clash_for_merlin` `storage-manager`（已验证内核：Mihomo `v1.19.33`，带定制 `/yml/json` API 及挂载菜单机制）。
- **梅林基础设置**：
  - 在「系统管理 → 系统」中开启 **JFFS 自定义脚本和配置**（`/jffs` 剩余空间 ≥ 1 MiB）；
  - 在「网络（SDN）」中创建一个独立的 Wi-Fi / VLAN，启用 DHCP，且子网不与主 LAN 重叠。

---

## 快速开始

### 1. 安装 Addon

> 请通过**主 Wi-Fi 或有线主 LAN**登录路由器操作，并保持 SSH 会话可用。

从 [GitHub Releases](https://github.com/Terryyyds/ssid-for-clash/releases) 页面下载 `ssid-for-clash-2.0.tar.gz`，上传至路由器并执行预检与安装：

```sh
scp -O -P 2222 ssid-for-clash-2.0.tar.gz admin@192.168.50.1:/tmp/
ssh -p 2222 admin@192.168.50.1

cd /tmp
tar -xzf ssid-for-clash-2.0.tar.gz
cd ssid-for-clash-2.0

sh install.sh --check
sh install.sh --install
```

安装完成后刷新路由器后台，在工具/系统菜单中会出现 **SSID for Clash**。首次安装默认保持**未绑定**状态，不会自动接管任何网络。

### 2. 核对 Clash / Mihomo 配置契约

在 Clash UI 中确认你的 Mihomo 配置满足以下最小契约并已成功启动（你的订阅、代理组与分流规则完全保留）：

```yaml
mode: rule
allow-lan: true
bind-address: 0.0.0.0   # 或兼容监听地址
tproxy-port: 17890
dns:
  enable: true
  enhanced-mode: redir-host
  listen: <所选 SSID 网关>:1053   # 如 192.168.52.1:1053；跨网段切换可用通配监听并核查防火墙
```

> **注意**：本版不兼容默认 `fake-ip` 模式（默认 Fake-IP 地址池 `198.18.0.0/15` 位于防火墙绕过网段中）。

### 3. 绑定与验收

1. 打开路由器后台 **SSID for Clash** 页面，选择目标独立 SSID，点击 **应用绑定**；
2. 点击 **完整健康检测**，确认 Mihomo 进程、TProxy TCP/UDP、DNS 1053、配置兼容性及主动检测通过；
3. 使用终端连接该代理 Wi-Fi（关闭本机代理 App），验证国内直连、境外分流、主 LAN 原路直连，以及跨网段 AirPlay / Bonjour 发现。

也可通过 SSH 查看运行状态：

```sh
/jffs/scripts/proxy-wifi
jq '.version,.status,.health' /www/user/proxy-wifi-state.json
netstat -lnptu | grep -E ':1053|:17890|:7890|:9090'
```

---

## 卸载与旧版迁移

### 卸载（全新安装实例）

请先通过主 LAN 在 Web UI 中点击 **解除绑定**，确认规则清理后再执行：

```sh
cd /tmp/ssid-for-clash-2.0
sh uninstall.sh --check
sh uninstall.sh --uninstall
```

卸载器会核实无绑定与残留 `PW54_*` 规则，恢复原始 `clashUI.asp`、仅移除本插件注册的钩子/菜单/Cron，并将备份保留在 `/jffs/addons/proxy-wifi.removed-<timestamp>-<pid>`，不会改动 Mihomo YAML 或其他插件。

### 旧 1.x 原位迁移（可选）

仅适用于与 `upgrade.sh` 内置指纹完全匹配的 1.x 实例：

```sh
sh upgrade.sh --check
sh upgrade.sh --install
/jffs/scripts/proxy-wifi
```

如需回滚，请从普通 LAN 执行 `sh upgrade.sh --rollback`。

---

## 离线测试

在开发机（需 `BusyBox`、`jq`、`Node.js`、`Python 3`）上可运行完整离线测试套件，无需连接真实路由器：

```sh
python3 tests/run-offline.py
python3 tests/test-retry.py
python3 tests/test-install.py
```

测试覆盖：Shell / UI 语法校验、Clash UI 配置守卫边界用例、防火墙幂等与异常恢复（Mock）、DNS / 代理组重试机制，以及全新安装 / 幂等重装 / 失败回滚 / 卸载全流程。

---

## 已知边界与注意事项

- **硬件与插件耦合**：当前版本围绕 RT-BE86U（Merlin 3006 SDN NVRAM 字段格式）及特定 `clash_for_merlin` `storage-manager` 的菜单挂载与 `/yml/json` API 构建；固件升级或其他插件改动页面分配后需重新验证。
- **前端守卫的并发边界**：Clash UI 配置保护属于乐观冲突检测，可防止常规网页误操作，但无法拦截直接通过 SSH 或外部 API 并发写入 YAML。
- **安全核查提示**：建议始终为 Clash External Controller 配置鉴权密钥，并按需检查 `7890` / `9090` 端口的访问范围。
- **验证状态说明**：核心脚本、热修补丁、Web UI、Cron 巡检、分流规则及主动探测已在 RT-BE86U 实机验收；合并后的全新安装/卸载流程已在隔离环境中通过自动化测试，建议在变更前自行备份路由器 CFG 与 JFFS 分区。

---

## 目录结构

```text
ssid-for-clash/
├── README.md               # 英文主说明文档
├── README.zh-CN.md         # 简体中文说明文档
├── install.sh              # 预检、校验、原子安装与失败回滚
├── uninstall.sh            # 安全卸载与快照保留
├── upgrade.sh              # 指定 1.x 指纹的原位迁移与回滚
├── SHA256SUMS              # 发行包文件完整性清单
├── TEST-RESULTS.txt        # 离线测试验证记录
├── files/
│   ├── control.sh          # 主控制器（绑定/解绑/对账/Avahi/页面注册/状态发布）
│   ├── networks.sh         # Merlin 3006 SDN/VLAN/子网动态发现与校验
│   ├── firewall.sh         # 规范化全链对比、原子表同步、TProxy/DNS/Fail-Closed 规则
│   ├── health.sh           # 被动状态检查与按需主动探测（DNS / MATCH 代理组）
│   ├── event.sh            # Merlin service-event 入口与防重放分发
│   ├── hook.sh             # boot / firewall 钩子与 Cron 守护
│   ├── wrapper.sh          # /jffs/scripts/proxy-wifi 包装脚本
│   ├── page.asp            # 梅林原生 Web 管理页面
│   └── clash-ui-guard.js   # Clash UI 写前校验与冲突检测补丁
└── tests/
    ├── run-offline.py      # 语法、UI 守卫、配置契约与 Mock 防火墙测试
    ├── test-retry.py       # 严格模式与主动探测重试测试
    └── test-install.py     # 安装/幂等/卸载/重装/回滚隔离测试
```
