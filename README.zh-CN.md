# SSID for Clash (Merlin)

**切换一个 Wi-Fi，就能用上 Clash。**

[English](./README.md) | **简体中文**

![SSID for Clash (Merlin)](./docs/assets/hero-banner.png)

SSID for Clash (Merlin) 让你指定的 Wi-Fi 用上路由器里的 Clash。手机、电脑、Apple TV 或游戏机连接后，就能按已有规则上网，无需逐台安装代理客户端或填写代理地址。需要代理的设备接入这个 Wi-Fi，其他设备继续使用日常网络；绑定、运行状态和健康检测，都可以在梅林后台统一管理。

[快速开始](#快速开始) · [兼容要求](#环境要求与兼容性) · [下载安装包（Latest Release）](https://github.com/Terryyyds/ssid-for-clash/releases/latest)

## 它解决什么问题？

你想让家里的几台设备使用 Clash：电脑和手机容易配置，电视、游戏机或临时接入的设备却未必方便安装客户端。设备一多，逐台设置和维护代理也变得繁琐。

SSID for Clash (Merlin) 把这个选择变成了连接哪个 Wi-Fi。配置好一个专用网络，需要使用时，让设备连上它即可。

| 你的需求 | SSID for Clash (Merlin) 带来的体验 |
| --- | --- |
| 让电视、游戏机或临时设备使用 Clash | 连接专用 Wi-Fi，共享路由器上已有的 Clash 配置。 |
| 统一管理多台手机和电脑 | 在 Clash 中集中管理节点与分流规则，接入设备共同使用。 |
| 保留家人的日常上网习惯 | 其他设备继续连接主 Wi-Fi，沿用原有上网路径和 DNS。 |
| 访问家中设备、使用投屏 | 保留两个网络之间的局域网访问，并通过 Bonjour 支持 AirPlay 等服务发现。 |

## 你能获得什么？

- **一个专门使用 Clash 的 Wi-Fi。** 在梅林后台选择已有的独立 SSID，即可完成绑定、切换和解绑。
- **沿用现有分流规则。** 哪些连接直连、哪些走代理，继续由你在 Clash 中配置的规则决定。
- **看得见的运行状态。** 基础绑定与健康检测分区展示，方便查看当前网络、内核、DNS 和代理组检测结果；主动检测首次失败后自动重试一次。
- **自动维护转发规则。** 启动、防火墙事件与定时检查协同工作，在路由器重启或防火墙重建后恢复绑定所需规则。
- **保存前检查关键配置。** 在兼容的 Clash 管理页面中，检查绑定 Wi-Fi 所需的 DNS 和代理设置。
- **随时调整使用方式。** 后台可解除绑定，安装包提供卸载和受支持旧版的迁移工具。

## 它如何融入你的网络？

主 Wi-Fi 保留日常上网方式，专用 Wi-Fi 按 Clash 规则分流。两个网络通过局域网互通与 Bonjour 服务发现，继续连接家中的设备。

![网络拓扑示意图](./docs/assets/network-topology-zh.svg)

---

## 环境要求与兼容性

适用于具备 **Merlin Addons 与 SDN/VLAN 独立网络功能的 Asuswrt-Merlin 及兼容固件环境**。安装器按固件能力、网络配置结构和 Clash 集成接口进行预检。

| 项目 | 要求 |
| --- | --- |
| 固件能力 | 支持 Merlin Addons、JFFS 自定义脚本及 SDN / Guest Network Pro。 |
| Wi-Fi 网络 | 一个有独立网段并启用 DHCP 的 SSID，在绑定前通过路由器的「网络 / SDN」设置创建。 |
| Clash 环境 | 已安装兼容的 **Clash for Merlin** `storage-manager`，并配置好可用的代理服务与分流规则；插件通过其 `/yml/json` API 和网页菜单集成。 |
| 系统组件 | 支持 IPv4 TCP/UDP TProxy、IPv6 防火墙控制，并具备 `install.sh --check` 所检查的命令行依赖。 |
| 存储与设置 | `/jffs` 剩余空间至少 1 MiB，在「系统管理 → 系统」中开启 **JFFS 自定义脚本和配置**。 |

**已实测组合：** ASUS RT-BE86U · Asuswrt-Merlin `3006.102.9` · Mihomo `v1.19.33`。其他具备上述能力的机型使用相同的安装预检；绑定时还会核对所选网络的实际网桥与路由状态。

---

## 快速开始

### 1. 安装插件

> 请通过**主 Wi-Fi 或有线主 LAN**登录路由器操作，并保持 SSH 会话可用。

打开 [Latest Release](https://github.com/Terryyyds/ssid-for-clash/releases/latest)，从 Assets 下载 `ssid-for-clash-<版本>.tar.gz` 安装包，并保存为 `ssid-for-clash-install.tar.gz`。以下示例使用路由器地址 `192.168.50.1`、用户 `admin` 和 SSH 端口 `2222`，请按实际设置替换。

在电脑终端执行：

```sh
scp -O -P 2222 ssid-for-clash-install.tar.gz admin@192.168.50.1:/tmp/
ssh -p 2222 admin@192.168.50.1
```

登录路由器后执行：

```sh
cd /tmp
mkdir ssid-for-clash-install &&
  tar -xzf ssid-for-clash-install.tar.gz -C ssid-for-clash-install --strip-components=1 &&
  cd ssid-for-clash-install || exit 1

sh install.sh --check
sh install.sh --install
```

安装完成后刷新路由器后台，菜单中会出现 **SSID for Clash (Merlin)**。准备就绪后，再选择并绑定你的 Wi-Fi。

### 2. 核对 Clash / Mihomo 设置

在 Clash UI Management 中确认正在运行的 Mihomo 配置包含以下设置。订阅、代理组和分流规则继续在 Clash 中管理：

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

> **DNS 模式**：使用 `redir-host`。插件的本地地址绕过网段 `198.18.0.0/15` 覆盖了默认 Fake-IP 地址池。

### 3. 绑定 Wi-Fi，连接设备

1. 打开路由器后台 **SSID for Clash (Merlin)** 页面，选择目标独立 SSID，点击 **应用绑定**；
2. 点击 **完整健康检测**，确认 Mihomo 进程、TProxy TCP/UDP、DNS 1053、配置兼容性及主动检测通过；
3. 将设备连接到这个 Wi-Fi，并在本次检查时关闭设备上的代理或 VPN。访问分别命中直连、代理规则的网站，在 MetaCubeXD 查看连接，再试用局域网访问或 AirPlay 发现。同时确认主 Wi-Fi 的日常上网正常。

也可通过 SSH 查看运行状态：

```sh
/jffs/scripts/proxy-wifi
jq '.version,.status,.health' /www/user/proxy-wifi-state.json
netstat -lnptu | grep -E ':1053|:17890|:7890|:9090'
```

---

## 卸载、重装与旧版迁移

### 卸载（全新安装实例）

请先通过主 LAN 在 Web UI 中点击 **解除绑定**，确认规则清理后再执行：

```sh
cd /tmp/ssid-for-clash-install
sh uninstall.sh --check
sh uninstall.sh --uninstall
```

卸载器会核实无绑定与残留 `PW54_*` 规则，恢复原始 `clashUI.asp`、仅移除本插件注册的钩子/菜单/Cron，并将备份保留在 `/jffs/addons/proxy-wifi.removed-<timestamp>-<pid>`，不会改动 Mihomo YAML 或其他插件。

### 已通过全新安装方式部署 2.x 的用户

通过主 LAN 操作，先记录当前绑定的 SSID，并备份路由器设置和 JFFS。在后台解除绑定，再进入当前已安装版本的解包目录，执行 `sh uninstall.sh --check` 和 `sh uninstall.sh --uninstall`。将新版解压到干净目录，按「快速开始」重装并重新绑定。解除绑定后，专用 SSID 可能暂时恢复固件原有的上网路径。`upgrade.sh` 仅适用于匹配指定指纹的 1.x 安装。

### 旧 1.x 原位迁移（可选）

对于受支持的 1.x 安装，先通过 `upgrade.sh --check` 核对现有文件，再执行迁移：

```sh
sh upgrade.sh --check
sh upgrade.sh --install
/jffs/scripts/proxy-wifi
```

如需回滚，请从普通 LAN 执行 `sh upgrade.sh --rollback`。

---

## 技术细节

<details>
<summary>展开流量处理、规则维护与检测说明</summary>

- **原生 SDN / VLAN 自动识别**：读取梅林 3006 的 `sdn_rl` / `vlan_rl` / `subnet_rl` / `apg*_ssid` 等 NVRAM 表并与内核接口/路由状态交叉验证，仅允许绑定启用中且与主 LAN 网段不重叠的独立 Wi-Fi。
- **IPv4 TCP/UDP TProxy + DNS 透明接管**：
  - TCP/UDP 流量经 `xt_TPROXY`（`mark 0x40000000`、`table 154`、`priority 19`）转发至 Mihomo `17890`；
  - TCP/UDP `53` 端口经 `DNAT` 转发至绑定网桥网关的 `1053`（Mihomo `redir-host` DNS）；
  - 自动绕过本地地址、主 LAN 及 RFC 保留网段。
- **默认 Fail-Closed 与 IPv6 阻断**：
  - 先部署 `PW54_FWD` 丢弃规则再开启透明代理，Mihomo 停止或异常时代理 Wi-Fi 不会静默直出 WAN；
  - 通过 `ip6tables`（`PW54_*`）阻断绑定网桥的 IPv6 流量，防止 IPv6 旁路泄露。
- **主 LAN 双向互通 & Bonjour (mDNS) 转发**：
  - 允许代理 Wi-Fi 与主 LAN 子网双向通信、路由器管理端口（`80,8443,9090`）及 mDNS（`224.0.0.251:5353`）访问；
  - 自动托管 `/jffs/configs/avahi-daemon.conf.add` 开启 `enable-reflector=yes`，支持跨网段 AirPlay / Bonjour 服务发现（若检测到管理员自定义配置则拒绝覆盖）。
- **规则核对与恢复**：
  - 独立管理 `PW54_*` 防火墙链（`PW54_IN`、`PW54_FWD`、`PW54_DNS`、`PW54_PRE`、`PW54_OUT`），采用规范化全链对比与 `iptables-restore --noflush` / `ip6tables-restore --noflush` 单表原子更新，遇到外部规则引用或策略路由冲突时拒绝修改；
  - 集成 `services-start`、`firewall-start`、`service-event` 钩子与 60 秒 Cron（`ProxyWifiReconcile`），应对固件防火墙重建与网络重启。
- **原生梅林 Web UI 与双层健康检测**：
  - 在路由器后台提供 **SSID for Clash (Merlin)** 独立页面，支持选择 SSID 绑定/切换/解绑，并提供梅林网络设置、Clash、MetaCubeXD 快捷入口；
  - 后台巡检持续校验 Mihomo 进程、`17890`/`1053` TCP/UDP 监听、`/yml/json` 配置契约与安全检查项（`7890` 监听范围、API 密钥）；
  - 支持按需触发主动探测（使用 `dig` 检测 DNS，或通过 API 检查内部解析，同时对 `MATCH` 代理组测速；首次失败自动重试一次）。
- **Clash UI 保存前检查**：
  - 向兼容的 `clashUI.asp` 注入写前校验与乐观冲突检测，当代理 Wi-Fi 处于绑定状态时，阻止在 Clash 界面中误保存不兼容的配置（如关闭 DNS、启用 `fake-ip`、修改 `tproxy-port` 等）。
- **安装 / 卸载 / 迁移与离线测试**：
  - 提供 `--check` 预检、`SHA256SUMS` 完整性校验与失败自动回滚；
  - 附带离线自动化测试套件（Shell/UI 语法、Clash UI 守卫边界、防火墙 Mock、重试逻辑、安装卸载隔离回归测试）。

</details>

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

## 实现与验证说明

- **兼容性**：预检核对 Merlin Addons 与 SDN 能力、SDN/VLAN/子网字段结构，以及兼容 Clash 插件的配置 API 和菜单接口；绑定时再核对实际网桥与路由。升级固件或 Clash 插件后，请重新预检。
- **配置管理**：Clash 负责内核、订阅、分流规则和 YAML；SSID for Clash (Merlin) 负责 Wi-Fi 绑定与转发策略。保存检查作用于兼容的 Clash 网页，通过 API 或 SSH 直接修改时需另行协调。
- **访问设置**：为 Clash External Controller 设置鉴权密钥，并按网络需求配置 `7890` / `9090` 端口的访问范围。
- **验证情况**：核心脚本、Web UI、定时巡检、分流和主动检测已在 RT-BE86U 实机运行验证；合并后的全新安装与卸载流程已通过隔离环境测试。安装前备份路由器配置与 JFFS。

---

## 目录结构

```text
ssid-for-clash/
├── README.md               # 英文主说明文档
├── README.zh-CN.md         # 简体中文说明文档
├── install.sh              # 预检、校验、安装与失败回滚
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
