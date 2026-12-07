# SSID for Clash 2.0

**English** | [简体中文](./README.zh-CN.md)

A native Web UI Addon for **Asuswrt-Merlin 3006** (hardware-verified baseline: **ASUS RT-BE86U / 3006.102.9**) that binds an isolated **SDN / VLAN Wi-Fi (SSID)** to an existing **Clash for Merlin (Mihomo core)** installation for **Fail-Closed transparent proxying (IPv4 TCP/UDP TProxy + DNS interception)**—while keeping your main LAN completely untouched and preserving cross-subnet LAN interop and Bonjour / AirPlay discovery.

> **Scope & Design Contract**: This addon focuses solely on traffic orchestration, safety boundaries, and lifecycle supervision between an isolated Wi-Fi network and Mihomo. It **does not** bundle Clash/Mihomo binaries, subscriptions, or rule sets, and **never writes to your Mihomo YAML or restarts the core automatically**.

---

## Why This Addon Exists

Router-level transparent proxying usually forces an awkward trade-off:
- **Global transparent proxy on the main LAN**: risks breaking family devices, smart-home / IoT hardware, domestic services, or latency-sensitive traffic;
- **Per-device proxy clients**: impractical or impossible for Apple TV, gaming consoles, guest phones, or temporary devices;
- **Ad-hoc `iptables` scripts on a guest SSID**: fragile across firewall rebuilds, prone to IPv4/IPv6 traffic leaks when Clash stops, breaks AirPlay / LAN discovery across VLANs, and silently breaks when someone edits Clash settings in the UI.

**SSID for Clash 2.0** provides a clean, observable, and reversible middle ground:
- **Zero intrusion on Main Wi-Fi**: the primary LAN keeps its original WAN routing and DNS path;
- **Connect-and-proxy dedicated SSID**: any device joining the bound isolated SSID gets rule-based Mihomo transparent proxying with zero client setup;
- **Seamless cross-subnet LAN & AirPlay**: bidirectional main-LAN <-> proxy-LAN access is preserved, with managed Avahi mDNS reflection for Bonjour / AirPlay discovery;
- **Engineered safeguards**: Fail-Closed firewall ordering, IPv6 blocking on the bound bridge, Clash UI pre-save guard, health diagnostics, clean unbind, and rollback-capable install/uninstall scripts.

---

## Key Features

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
- **Atomic Rule Reconciliation & Self-Healing**:
  - Isolates all netfilter rules inside dedicated `PW54_*` chains (`PW54_IN`, `PW54_FWD`, `PW54_DNS`, `PW54_PRE`, `PW54_OUT`), performs canonical ordered chain comparison, and updates each table atomically via `iptables-restore --noflush` / `ip6tables-restore --noflush`;
  - Refuses writes on foreign chain references or policy routing collisions;
  - Integrates `services-start`, `firewall-start`, `service-event` hooks and a 60-second Cron reconciler (`ProxyWifiReconcile`) to survive firewall rebuilds and network restarts.
- **Native Merlin Web UI & Two-Tier Health Diagnostics**:
  - Registers a native **SSID for Clash** page in the Merlin UI for binding, switching, unbinding, and quick links to Merlin SDN settings, Clash, and MetaCubeXD;
  - Background reconciliation checks Mihomo process status, `17890`/`1053` TCP/UDP sockets, `/yml/json` config contract compatibility, and security hygiene (`7890` mixed-port scope, API secret status);
  - Supports on-demand active probing (DNS resolution test via `dig` or API fallback + `MATCH` proxy-group latency check, each retrying once on initial failure).
- **Clash UI Save Guard (No YAML Writes)**:
  - Patches the compatible `clashUI.asp` with optimistic concurrency detection and pre-save contract validation, blocking accidental saves (such as disabling DNS, switching to `fake-ip`, or changing `tproxy-port`) while a proxy SSID is bound.
- **Verified Install / Uninstall / Migration & Offline Tests**:
  - Includes `--check` preflight validation, `SHA256SUMS` verification, automatic rollback on failure, and exact-fingerprint migration from supported 1.x setups;
  - Ships an offline test suite covering shell/UI syntax, Clash UI guard edge cases, mocked firewall idempotency/recovery, probe retries, and isolated install/uninstall lifecycles.

---

## Architecture Overview

```text
[Client on Bound Isolated SSID (e.g., VLAN 52 / br54 / 192.168.52.0/24)]
        │
        ├──► IPv6 Traffic ───────────────────────► ip6tables (PW54_*) DROP (leak prevention)
        │
        ├──► Main LAN / mDNS (5353) ─────────────► Allowed interop + Avahi Reflector (AirPlay/Bonjour)
        │
        ├──► DNS Queries (TCP/UDP 53) ───────────► iptables nat (PW54_DNS) DNAT ──► <gateway>:1053 (Mihomo redir-host)
        │
        ├──► Internet Traffic (IPv4 TCP/UDP) ────► iptables mangle (PW54_PRE) TPROXY (mark 0x40000000)
        │                                              │
        │                                              ▼
        │                                      ip rule pref 19 -> table 154 (local 0.0.0.0/0 dev lo)
        │                                              │
        │                                              ▼
        │                                      Mihomo :17890 (routes via your existing Rules: Proxy / DIRECT)
        │
        └──► Unintercepted WAN Forward ──────────► iptables filter (PW54_FWD) DROP (Fail-Closed)

[Main Wi-Fi / Wired LAN (br0)] ──────────────────► Completely untouched; original routing & DNS path
```

---

## Requirements & Compatibility

- **Router & Firmware**: ASUS **RT-BE86U**, Asuswrt-Merlin 3006 series (verified runtime baseline: `3006.102.9`). `install.sh` explicitly enforces `productid == RT-BE86U`; this is **not** a universal installer for arbitrary Merlin models.
- **Prerequisite Addon**: A working compatible `clash_for_merlin` `storage-manager` installation (verified core: Mihomo `v1.19.33`, exposing `/yml/json` API and mounted `menuTree.js`).
- **Merlin Settings**:
  - Enable **JFFS custom scripts and configs** under *Administration → System* (at least 1 MiB free space on `/jffs`);
  - Create an isolated Wi-Fi / SDN network under *Network (SDN)* with DHCP enabled and a subnet that does not overlap your main LAN.

---

## Quick Start

### 1. Install the Addon

> Operate from **Main Wi-Fi or wired Main LAN** and keep an SSH session open.

Download `ssid-for-clash-2.0.tar.gz` from the [GitHub Releases](https://github.com/Terryyyds/ssid-for-clash/releases) page, upload it to the router, and run preflight + installation:

```sh
scp -O -P 2222 ssid-for-clash-2.0.tar.gz admin@192.168.50.1:/tmp/
ssh -p 2222 admin@192.168.50.1

cd /tmp
tar -xzf ssid-for-clash-2.0.tar.gz
cd ssid-for-clash-2.0

sh install.sh --check
sh install.sh --install
```

Refresh the Merlin Web UI after installation; **SSID for Clash** will appear in the menu. Fresh installations start **unbound** and never take over any network automatically.

### 2. Verify Clash / Mihomo Config Contract

In the Clash UI, verify your running Mihomo config satisfies this contract (your existing subscriptions, proxy groups, and rules remain untouched):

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

> **Note**: Default `fake-ip` mode is incompatible because the default Fake-IP CIDR (`198.18.0.0/15`) overlaps the firewall's reserved-range bypass list.

### 3. Bind & Verify

1. Open **SSID for Clash** in the Merlin Web UI, select your isolated SSID, and click **应用绑定** (Apply Binding).
2. Click **完整健康检测** (Full Health Check) and confirm Mihomo process, TProxy TCP/UDP, DNS 1053, config compatibility, and active probes pass.
3. Connect a client device to the bound SSID (with any on-device Clash/VPN turned off) and verify domestic `DIRECT` traffic, proxied traffic in MetaCubeXD, unaffected Main LAN internet access, and cross-subnet AirPlay / Bonjour discovery.

SSH verification commands:

```sh
/jffs/scripts/proxy-wifi
jq '.version,.status,.health' /www/user/proxy-wifi-state.json
netstat -lnptu | grep -E ':1053|:17890|:7890|:9090'
```

---

## Uninstall & Legacy 1.x Migration

### Uninstall (Fresh 2.0 Installations)

First unbind in the Web UI from Main LAN so the SSID cleanly reverts to Merlin's native policy, then run:

```sh
cd /tmp/ssid-for-clash-2.0
sh uninstall.sh --check
sh uninstall.sh --uninstall
```

The uninstaller verifies no active binding or residual `PW54_*` rules exist, restores the backed-up `clashUI.asp`, removes only addon-registered hooks/menu/cron entries, and archives `/jffs/addons/proxy-wifi` to `/jffs/addons/proxy-wifi.removed-<timestamp>-<pid>` without modifying Mihomo YAML or other addons.

### In-Place Upgrade from Legacy 1.x (Optional)

Intended **only** for installations matching the exact legacy 1.x SHA-256 fingerprints verified inside `upgrade.sh`:

```sh
sh upgrade.sh --check
sh upgrade.sh --install
/jffs/scripts/proxy-wifi
```

To roll back from ordinary LAN: `sh upgrade.sh --rollback`.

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

## Known Scope & Limitations

- **Hardware & Addon Coupling**: Tightly coupled to RT-BE86U (Merlin 3006 SDN NVRAM layout) and `clash_for_merlin` `storage-manager`'s menu mount and `/yml/json` API; future firmware or Clash addon updates that alter page allocation or UI layout should be re-verified.
- **UI Guard Concurrency**: `clash-ui-guard.js` provides optimistic conflict detection in the browser UI; it cannot prevent concurrent direct API or SSH writes to YAML.
- **Security Hygiene**: Always set an External Controller secret for Clash and review access scope on ports `7890` and `9090`.
- **Verification Scope**: Core scripts, hotfixes, UI, Cron reconciliation, split routing, and active probes have been verified on RT-BE86U hardware; the combined fresh installer/uninstaller workflow was verified in isolated offline fixtures (back up your router CFG and JFFS partition before modifying a live router).

---

## Directory Structure

```text
ssid-for-clash/
├── README.md               # English documentation (primary)
├── README.zh-CN.md         # Simplified Chinese documentation
├── install.sh              # Preflight checks, SHA-256 verification, atomic install & rollback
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
