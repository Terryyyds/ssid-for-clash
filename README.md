# SSID for Clash (Merlin)

**Switch Wi-Fi. Connect with Clash.**

**English** | [简体中文](./README.zh-CN.md)

![SSID for Clash (Merlin)](./docs/assets/hero-banner.png)

SSID for Clash (Merlin) brings your router's Clash setup to a Wi-Fi network of your choice. Connect a phone, laptop, Apple TV, or game console, and its traffic follows your existing Clash rules—without installing a proxy client or entering proxy settings on each device. Keep the devices that need Clash on this dedicated Wi-Fi, while the rest of your household uses its everyday network. Manage the binding, view its status, and run health checks from the Merlin dashboard.

[Quick start](#quick-start) · [Compatibility](#requirements--compatibility) · [Latest Release](https://github.com/Terryyyds/ssid-for-clash/releases/latest)

## Why use it?

You want Clash on a few devices at home. Some are easy to configure; others, such as a TV or game console, make running a proxy client less practical. As more devices join, maintaining separate settings becomes a chore.

SSID for Clash (Merlin) makes that choice part of joining Wi-Fi. Configure the dedicated network once, then connect the devices you want to use it.

| What you want | How SSID for Clash (Merlin) helps |
| --- | --- |
| Use Clash on a TV, console, or temporary device | Join the dedicated Wi-Fi and use the router's existing Clash setup. |
| Manage several phones and computers | Keep proxy selection and routing rules together in Clash, with client devices sharing that setup. |
| Keep everyday household networking familiar | Leave other devices on the main Wi-Fi with their usual internet routing and DNS. |
| Reach local devices and use casting | Preserve access between the two networks, with Bonjour discovery for services such as AirPlay. |

## What you get

- **A dedicated Wi-Fi for Clash.** Choose an existing independent SSID in the Merlin dashboard. Bind, switch, or unbind it from one page.
- **Your existing routing rules.** Direct and proxied connections follow the rules you already manage in Clash.
- **Status you can see.** Separate binding and health sections show the current network, core status, DNS, and proxy-group checks. Active checks retry once after an initial failure.
- **Automatic rule maintenance.** Startup and firewall hooks, backed by a periodic check, restore the binding's rules after router restarts or firewall rebuilds.
- **Configuration checks before saving.** The compatible Clash UI checks DNS and proxy settings needed by the bound Wi-Fi before accepting changes.
- **A clear path back.** Unbind through the dashboard, or use the included uninstall and supported legacy migration tools.

## How it fits your network

The main Wi-Fi keeps its usual internet path. Devices on the dedicated Wi-Fi follow Clash's routing rules, while local access and Bonjour discovery connect the two networks.

![Network Topology](./docs/assets/network-topology.svg)

---

## Requirements & Compatibility

Designed for **Asuswrt-Merlin and compatible firmware environments** with Merlin Addons and SDN/VLAN networking. The installer checks the firmware's capabilities, network configuration structure, and Clash integration.

| Component | Requirement |
| --- | --- |
| Firmware | Merlin Addons support, JFFS custom scripts, and SDN / Guest Network Pro capability. |
| Wi-Fi network | An independent SSID with its own subnet and DHCP. Create it in the router's Network / SDN settings before binding. |
| Clash | A working compatible **Clash for Merlin** `storage-manager` installation, with proxy service and routing rules configured. Integration uses its `/yml/json` API and web menu. |
| Router tools | IPv4 TCP/UDP TProxy, IPv6 firewall controls, and the command-line dependencies checked by `install.sh --check`. |
| Storage | At least 1 MiB free on `/jffs`; enable **JFFS custom scripts and configs** in *Administration → System*. |

**Tested setup:** ASUS RT-BE86U · Asuswrt-Merlin `3006.102.9` · Mihomo `v1.19.33`. Other models with the required capabilities use the same preflight checks; the selected network is also validated against live bridge and routing state when bound.

---

## Quick Start

### 1. Install the addon

> Operate from **Main Wi-Fi or wired Main LAN** and keep an SSH session open.

In the [Latest Release](https://github.com/Terryyyds/ssid-for-clash/releases/latest) Assets, download the `ssid-for-clash-<version>.tar.gz` installation package and save it as `ssid-for-clash-install.tar.gz`. The example below uses router address `192.168.50.1`, user `admin`, and SSH port `2222`; substitute your own settings.

Run on your computer:

```sh
scp -O -P 2222 ssid-for-clash-install.tar.gz admin@192.168.50.1:/tmp/
ssh -p 2222 admin@192.168.50.1
```

Then run on the router:

```sh
cd /tmp
mkdir ssid-for-clash-install &&
  tar -xzf ssid-for-clash-install.tar.gz -C ssid-for-clash-install --strip-components=1 &&
  cd ssid-for-clash-install || exit 1

sh install.sh --check
sh install.sh --install
```

Refresh the Merlin dashboard after installation; **SSID for Clash (Merlin)** will appear in the menu. Select and bind your Wi-Fi when you are ready.

### 2. Check the Clash / Mihomo settings

In Clash UI Management, check that the running Mihomo configuration includes these settings. Continue managing subscriptions, proxy groups, and routing rules in Clash:

```yaml
mode: rule
allow-lan: true
bind-address: 0.0.0.0   # or compatible bind address
tproxy-port: 17890
dns:
  enable: true
  enhanced-mode: redir-host
  listen: <selected SSID gateway>:1053   # e.g. 192.168.52.1:1053; wildcard listen is allowed with firewall protection
```

> **DNS mode:** Use `redir-host`. The addon's local-address bypass range, `198.18.0.0/15`, covers the default Fake-IP pool.

### 3. Bind your Wi-Fi and try it

1. Open **SSID for Clash (Merlin)** in the Merlin Web UI, select your isolated SSID, and click **应用绑定** (Apply Binding).
2. Click **完整健康检测** (Full Health Check) and confirm Mihomo process, TProxy TCP/UDP, DNS 1053, config compatibility, and active probes pass.
3. Connect a device to the bound Wi-Fi and turn off its on-device proxy or VPN for this check. Open sites covered by your `DIRECT` and proxy rules, inspect the connections in MetaCubeXD, and try local access or AirPlay discovery. Check normal internet access on the main Wi-Fi as well.

SSH verification commands:

```sh
/jffs/scripts/proxy-wifi
jq '.version,.status,.health' /www/user/proxy-wifi-state.json
netstat -lnptu | grep -E ':1053|:17890|:7890|:9090'
```

---

## Uninstall, Reinstall & Legacy 1.x Migration

### Uninstall (Fresh Installations)

First unbind in the Web UI from Main LAN so the SSID cleanly reverts to Merlin's native policy, then run:

```sh
cd /tmp/ssid-for-clash-install
sh uninstall.sh --check
sh uninstall.sh --uninstall
```

The uninstaller verifies no active binding or residual `PW54_*` rules exist, restores the backed-up `clashUI.asp`, removes only addon-registered hooks/menu/cron entries, and archives `/jffs/addons/proxy-wifi` to `/jffs/addons/proxy-wifi.removed-<timestamp>-<pid>` without modifying Mihomo YAML or other addons.

### Reinstall over a previous fresh 2.x installation

From Main LAN, record the current SSID binding and back up your router settings and JFFS. Unbind the SSID in the Web UI, then run `sh uninstall.sh --check` and `sh uninstall.sh --uninstall` from the currently installed version’s package. Extract the new package into a clean directory, follow Quick Start, and bind the SSID again. An unbound SSID can resume Merlin’s native forwarding during the change. The 1.x migration script is only for the supported 1.x fingerprints.

### In-Place Upgrade from Legacy 1.x (Optional)

For supported 1.x installations, `upgrade.sh --check` verifies the existing files before migration:

```sh
sh upgrade.sh --check
sh upgrade.sh --install
/jffs/scripts/proxy-wifi
```

To roll back from ordinary LAN: `sh upgrade.sh --rollback`.

---

## Technical details

<details>
<summary>Traffic handling, rule maintenance, and diagnostics</summary>

- **Native SDN / VLAN Discovery**: Reads Asuswrt-Merlin 3006 NVRAM tables (`sdn_rl`, `vlan_rl`, `subnet_rl`, `apg*_ssid`) and cross-checks live kernel interfaces/routes, allowing binding only to active isolated Wi-Fi bridges whose subnets do not overlap the main LAN.
- **IPv4 TProxy + DNS Transparent Interception**:
  - Redirects TCP/UDP traffic via `xt_TPROXY` (`mark 0x40000000`, routing `table 154`, rule `priority 19`) to Mihomo port `17890`;
  - Intercepts TCP/UDP port `53` via `DNAT` to `<bound gateway>:1053` (Mihomo `redir-host` DNS);
  - Automatically bypasses local addresses, main LAN subnet, and RFC reserved ranges.
- **Fail-Closed Ordering & IPv6 Leak Prevention**:
  - Deploys `PW54_FWD` `DROP` rules before enabling `TPROXY` interception, preventing proxy-Wi-Fi traffic from falling back directly to WAN if Mihomo stops;
  - Drops IPv6 traffic on the bound bridge via `ip6tables` (`PW54_*`) to prevent IPv6 bypass leaks.
- **Main-LAN Interop & Bonjour (mDNS) Reflector**:
  - Explicitly allows bidirectional forwarding between the bound subnet and the main LAN subnet, as well as router management ports (`80,8443,9090`) and mDNS (`224.0.0.251:5353`);
  - Safely manages `/jffs/configs/avahi-daemon.conf.add` (`enable-reflector=yes`) for cross-subnet AirPlay / Bonjour discovery (refuses to overwrite if custom non-addon Avahi directives are detected).
- **Rule Reconciliation & Recovery**:
  - Isolates all netfilter rules inside dedicated `PW54_*` chains (`PW54_IN`, `PW54_FWD`, `PW54_DNS`, `PW54_PRE`, `PW54_OUT`), performs canonical ordered chain comparison, and updates each table atomically via `iptables-restore --noflush` / `ip6tables-restore --noflush`;
  - Refuses writes on foreign chain references or policy routing collisions;
  - Integrates `services-start`, `firewall-start`, `service-event` hooks and a 60-second Cron reconciler (`ProxyWifiReconcile`) to survive firewall rebuilds and network restarts.
- **Native Merlin Web UI & Two-Tier Health Diagnostics**:
  - Registers a native **SSID for Clash (Merlin)** page in the Merlin UI for binding, switching, unbinding, and quick links to Merlin SDN settings, Clash, and MetaCubeXD;
  - Background reconciliation checks Mihomo process status, `17890`/`1053` TCP/UDP sockets, `/yml/json` config contract compatibility, and security hygiene (`7890` mixed-port scope, API secret status);
  - Supports on-demand active probing (DNS resolution test via `dig` or API fallback + `MATCH` proxy-group latency check, each retrying once on initial failure).
- **Clash UI Save Checks**:
  - Patches the compatible `clashUI.asp` with optimistic concurrency detection and pre-save contract validation, blocking accidental saves (such as disabling DNS, switching to `fake-ip`, or changing `tproxy-port`) while a proxy SSID is bound.
- **Installation / Uninstallation / Migration & Offline Tests**:
  - Includes `--check` preflight validation, `SHA256SUMS` verification, automatic rollback on failure, and exact-fingerprint migration from supported 1.x setups;
  - Ships an offline test suite covering shell/UI syntax, Clash UI guard edge cases, mocked firewall idempotency/recovery, probe retries, and isolated install/uninstall lifecycles.

</details>

---

## Offline Test Suite

Run the offline validation suite on a workstation (requires `BusyBox`, `jq`, `Node.js`, and `Python 3`; no router required):

```sh
python3 tests/run-offline.py
python3 tests/test-retry.py
python3 tests/test-install.py
```

Fixtures cover shell/UI syntax, Clash UI configuration guard edge cases, mocked firewall rule canonicalization/idempotency/recovery/collision refusal, DNS & proxy-group probe retries, and isolated fresh-install/uninstall/rollback lifecycles.

---

## Implementation & verification notes

- **Compatibility**: Preflight checks Merlin Addons and SDN capabilities, the expected SDN/VLAN/subnet field layout, and the compatible Clash configuration API and menu integration. Binding also checks the selected network against live interfaces and routes. Recheck after firmware or Clash addon updates.
- **Configuration ownership**: Clash manages the core, subscriptions, rules, and YAML. SSID for Clash (Merlin) manages the Wi-Fi binding and forwarding policy. Save checks apply to the compatible Clash web page; coordinate direct API or SSH edits separately.
- **Access settings**: Set a Clash External Controller secret and configure access to ports `7890` and `9090` for your network.
- **Validation**: Core scripts, the UI, periodic reconciliation, routing, and active probes have been exercised on RT-BE86U hardware. The combined fresh install/uninstall workflow has passed isolated offline tests. Back up router settings and JFFS before installation.

---

## Directory Structure

```text
ssid-for-clash/
├── README.md               # English documentation (primary)
├── README.zh-CN.md         # Simplified Chinese documentation
├── install.sh              # Preflight checks, SHA-256 verification, install & rollback
├── uninstall.sh            # Safe uninstaller with snapshot archival
├── upgrade.sh              # Exact-fingerprint legacy 1.x upgrade & rollback
├── SHA256SUMS              # Package file integrity manifest
├── TEST-RESULTS.txt        # Offline validation output log
├── files/
│   ├── control.sh          # Main orchestrator (bind/unbind/reconcile/Avahi/page/state JSON)
│   ├── networks.sh         # Merlin 3006 SDN/VLAN/subnet discovery & validation
│   ├── firewall.sh         # Canonical chain diffing, atomic sync, TProxy/DNS/Fail-Closed rules
│   ├── health.sh           # Passive status inspection & on-demand active probes
│   ├── event.sh            # Merlin service-event handler with anti-replay request IDs
│   ├── hook.sh             # Boot / firewall hook & Cron registration guard
│   ├── wrapper.sh          # /jffs/scripts/proxy-wifi wrapper entrypoint
│   ├── page.asp            # Native Merlin Web UI page
│   └── clash-ui-guard.js   # Pre-save contract & conflict guard injected into clashUI.asp
└── tests/
    ├── run-offline.py      # Syntax, UI guard, contract & mocked firewall fixtures
    ├── test-retry.py       # Strict-mode & probe retry fixtures
    └── test-install.py     # Isolated fresh install/idempotence/uninstall/rollback fixtures
```
