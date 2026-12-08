#!/bin/sh
# SSID for Clash (Merlin) 2.0.1: fresh installation or exact-version verification.
set -eu
umask 077
here=$(CDPATH= cd -P -- "$(dirname -- "$0")" && pwd -P)
addon=/jffs/addons/proxy-wifi
scripts=/jffs/scripts
clash=/jffs/addons/clash_for_merlin/storage-manager
record=/jffs/addons/clash_for_merlin/storage-install.conf
pwstate=/tmp/proxy-wifi
clstate=/tmp/clash_for_merlin-storage
web=/www/user
menu=/www/require/modules/menuTree.js
clash_menu=$clstate/menuTree.js
wrapper=$scripts/proxy-wifi
job=ProxyWifiReconcile
meta=$addon/install-meta
mode=${1:---check}
files='control.sh firewall.sh event.sh health.sh networks.sh page.asp'
hooks='services-start firewall-start service-event'
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
hash() { if type sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'; else openssl dgst -sha256 "$1" | awk '{print $NF}'; fi; }
replace_file() {
    local src="$1" dst="$2" perm="$3" tmp="$2.sfc-new.$$"
    cp "$src" "$tmp" && chmod "$perm" "$tmp" && mv -f "$tmp" "$dst" || { rm -f "$tmp"; return 1; }
}
verify_payload() {
    while read -r digest file; do
        case "$file" in files/*|install.sh|uninstall.sh|upgrade.sh|README.md|README.zh-CN.md|TEST-RESULTS.txt|tests/*|docs/assets/hero-banner.png|docs/assets/network-topology.svg|docs/assets/network-topology-zh.svg) ;; *) fail 'Invalid package manifest.' ;; esac
        regular "$here/$file" && [ "$(hash "$here/$file")" = "$digest" ] || fail "Package integrity: $file"
    done <"$here/SHA256SUMS"
    for f in $files wrapper.sh hook.sh; do
        regular "$here/files/$f" || fail "Missing file: $f"
        case "$f" in *.sh) sh -n "$here/files/$f" || fail "Invalid shell: $f" ;; esac
    done
}
clash_paths() {
    regular "$record" && regular "$clash/clashUI.asp" && regular "$clash/lib.sh" && regular "$clash/service.sh" || fail 'Compatible Clash for Merlin storage-manager must be installed first.'
    clash_page=$(sed -n 's/^page=//p' "$record")
    case "$clash_page" in user[0-9].asp|user[0-9][0-9].asp) ;; *) fail 'Invalid Clash page ID.' ;; esac
    served=$web/$clash_page
    regular "$served" && cmp -s "$served" "$clash/clashUI.asp" || fail 'Clash web UI not ready or differs from persistent source.'
    [ "$menu" -ef "$clash_menu" ] || fail 'Clash-owned menu mount not ready.'
}
sdn_layout() {
    local table records
    # Empty tables are valid before an independent SSID has been created.
    # For populated tables, validate the fields consumed by networks.sh.
    for table in sdn_rl vlan_rl subnet_rl; do
        records=$(nvram get "$table") || fail "Cannot read SDN table: $table"
        printf '%s\n' "$records" | tr '<' '\n' | awk -F'>' -v table="$table" '
            function uint(v) {return v ~ /^[0-9]+$/}
            function bit(v) {return v ~ /^[01]$/}
            function ip(v,a,n,i) {
                n=split(v,a,/[.]/); if(n!=4) return 0
                for(i=1;i<=n;i++) if(!uint(a[i]) || a[i]>255) return 0
                return 1
            }
            /^[[:space:]]*$/ {next}
            table=="sdn_rl" {
                if(NF<7 || !uint($1) || $2=="" || !bit($3) || !uint($4) || !uint($5) || !uint($6) || !uint($7)) bad=1
                next
            }
            table=="vlan_rl" {
                if(NF<2 || !uint($1) || !uint($2)) bad=1
                next
            }
            table=="subnet_rl" {
                if(NF<5 || !uint($1) || $2!~/^br[0-9]+$/ || !ip($3) || !ip($4) || !bit($5)) bad=1
            }
            END {exit bad}
        ' || fail "Unsupported SDN field layout: $table"
    done
}
prerequisites() {
    for cmd in awk sed grep tr jq netstat ip iptables ip6tables iptables-save ip6tables-save iptables-restore ip6tables-restore flock curl cmp cru nvram brctl modprobe service logger pidof; do type "$cmd" >/dev/null 2>&1 || fail "Missing dependency: $cmd"; done
    type sha256sum >/dev/null 2>&1 || type openssl >/dev/null 2>&1 || fail 'No SHA-256 utility.'
    nvram get rc_support | grep -qw am_addons || fail 'Merlin Addons API unavailable.'
    nvram get rc_support | grep -qw mtlancfg || fail 'Guest Network Pro / SDN support (mtlancfg) required.'
    sdn_layout
    [ "$(nvram get jffs2_scripts)" = 1 ] || fail 'Enable JFFS custom scripts in Merlin first.'
    clash_paths
    [ -r /usr/sbin/helper.sh ] || fail 'Merlin helper missing.'
    [ -d /jffs/configs ] && [ -d "$scripts" ] || fail 'JFFS directories not ready.'
    free=$(df -Pk /jffs | awk 'END{print $4}')
    case "$free" in ''|*[!0-9]*) fail 'Cannot verify JFFS space.' ;; esac
    [ "$free" -ge 1024 ] || fail 'At least 1 MiB free JFFS space required.'
}
current_exact() {
    [ -d "$addon" ] && [ ! -L "$addon" ] || return 1
    for f in $files; do regular "$addon/$f" && cmp -s "$addon/$f" "$here/files/$f" || return 1; done
    regular "$wrapper" && cmp -s "$wrapper" "$here/files/wrapper.sh" || return 1
    grep -Fq 'async function pw2BeforeSave(config,nextSettings)' "$clash/clashUI.asp" || return 1
    grep -Fq 'await saveClashConfig(nextConfig, freshSettings);' "$clash/clashUI.asp" || return 1
    return 0
}
choose_page() {
    # Merlin helper sets am_webui_page. Its internals are not nounset-safe.
    page=$(set +u; . /usr/sbin/helper.sh; am_get_webui_page "$here/files/page.asp" >/dev/null; printf '%s' "$am_webui_page") || fail 'Cannot allocate addon page.'
    case "$page" in user[0-9].asp|user[0-9][0-9].asp) ;; *) fail 'No free Merlin addon page.' ;; esac
    [ "$page" != "$clash_page" ] && [ ! -e "$web/$page" ] && [ ! -L "$web/$page" ] || fail 'Allocated page already occupied.'
    ! grep -Fq "url: \"$page\"" "$menu" || fail 'Allocated page is registered elsewhere.'
}
check_fresh() {
    [ ! -e "$addon" ] && [ ! -L "$addon" ] || fail 'Existing addon differs; use the legacy upgrade path or retain current version.'
    [ ! -e "$wrapper" ] && [ ! -L "$wrapper" ] || fail 'Existing proxy-wifi wrapper; manual migration required.'
    for f in $hooks; do
        [ ! -L "$scripts/$f" ] || fail "Symlink hook: $f"
        if [ -e "$scripts/$f" ]; then
            regular "$scripts/$f" || fail "Unexpected hook: $f"
            ! grep -qiE 'proxy-wifi|ProxyWifiReconcile|proxywifi|ssid-for-clash' "$scripts/$f" || fail "Existing addon hook: $f"
        fi
    done
    ! cru l | grep -Fq "#$job#" || fail 'Existing reconcile job.'
    [ ! -e "$web/proxy-wifi-state.json" ] && [ ! -L "$web/proxy-wifi-state.json" ] || fail 'Existing addon state; manual migration required.'
    ! grep -Fq '# proxy-wifi-addon' /jffs/configs/avahi-daemon.conf.add 2>/dev/null || fail 'Existing addon Avahi configuration.'
    for family in iptables ip6tables; do
        snapshot=$($family-save 2>/dev/null) || fail "Cannot inspect $family rules."
        ! printf '%s\n' "$snapshot" | grep -Eq '(^:PW54_|[[:space:]]PW54_)' || fail 'Existing PW54 firewall rules.'
    done
    ! ip -4 rule show | grep -Eq '^19:|lookup 154$' || fail 'Policy priority 19 or table 154 occupied.'
    [ -z "$(ip -4 route show table 154 2>/dev/null || :)" ] || fail 'Routing table 154 occupied.'
    prefix=$(sed -n '1,370p' "$clash/clashUI.asp" | { if type sha256sum >/dev/null 2>&1; then sha256sum | awk '{print $1}'; else openssl dgst -sha256 | awk '{print $NF}'; fi; })
    [ "$prefix" = 0fe132b65d497550a634c3f34c52f7020f8ec537df138e8c3bc137d68b6e3b28 ] || fail 'Unsupported Clash UI prefix; do not patch unknown UI.'
    choose_page
}
lock_all() {
    mkdir -p "$pwstate" "$clstate"
    exec 9>"$pwstate/lock"
    flock -x 9
    mkdir "$clstate/control.lock" 2>/dev/null || fail 'Clash manager busy; retry later.'
    printf '%s\n' "$$" >"$clstate/control.lock/owner"
}
unlock_all() {
    if [ "$(cat "$clstate/control.lock/owner" 2>/dev/null || :)" = "$$" ]; then
        rm -f "$clstate/control.lock/owner"; rmdir "$clstate/control.lock" 2>/dev/null || :
    fi
    flock -u 9 || :
}
hook_line() {
    case "$1" in
        services-start) printf '%s\n' '/jffs/addons/proxy-wifi/hook.sh boot # ssid-for-clash-v2' ;;
        firewall-start) printf '%s\n' '/jffs/addons/proxy-wifi/hook.sh firewall # ssid-for-clash-v2' ;;
        service-event) printf '%s\n' '/jffs/addons/proxy-wifi/event.sh "$@" # ssid-for-clash-v2' ;;
    esac
}
patch_clash() {
    awk -v guard="$here/files/clash-ui-guard.js" '
        /^        async function applySettings\(\) \{/ {while((getline line < guard)>0) print line; close(guard); a++}
        /^                await saveClashConfig\(nextConfig, nextSettings\);$/ {print "                const freshSettings = await pw2BeforeSave(nextConfig, nextSettings);"; print "                await saveClashConfig(nextConfig, freshSettings);"; b++; next}
        /^                    await fetchClashConfig\(\);$/ {print; print "                    if (configLoaded) showStatus(\047配置已提交；API 可用，但未验证新进程。请检查 SSID for Clash (Merlin) 状态。\047);"; c++; next}
        {print} END{if(a!=1||b!=1||c!=1)exit 1}
    ' "$clash/clashUI.asp" >"$meta/clashUI.new"
}
install_hook() {
    local f="$1" src line
    src=$scripts/$f; line=$(hook_line "$f")
    if [ -f "$src" ]; then cp -p "$src" "$meta/$f.orig"; else src=/dev/null; fi
    awk -v line="$line" 'NR==1 {if($0~/^#!/){print;print line;next} print "#!/bin/sh";print line} {print} END{if(NR==0){print "#!/bin/sh";print line}}' "$src" >"$meta/$f.new"
    replace_file "$meta/$f.new" "$scripts/$f" 755
}
restore_fresh() {
    # Only called before binding exists. Restore captured hooks and UI, not YAML.
    local f rc=0
    cru d "$job" >/dev/null 2>&1 || :
    for f in $hooks; do
        [ -f "$meta/$f.new" ] || continue
        if [ -f "$meta/$f.orig" ]; then replace_file "$meta/$f.orig" "$scripts/$f" 755 || rc=1
        elif cmp -s "$meta/$f.new" "$scripts/$f"; then rm -f "$scripts/$f" || rc=1; fi
    done
    if [ -f "$meta/clashUI.orig" ]; then
        replace_file "$meta/clashUI.orig" "$clash/clashUI.asp" 600 || rc=1
        replace_file "$meta/clashUI.orig" "$served" 644 || rc=1
    fi
    if [ -f "$meta/menu.orig" ] && [ "$menu" -ef "$clash_menu" ]; then cat "$meta/menu.orig" >"$clash_menu" || rc=1; fi
    if cmp -s "$here/files/page.asp" "$web/$page"; then rm -f "$web/$page"; fi
    if cmp -s "$here/files/wrapper.sh" "$wrapper"; then rm -f "$wrapper"; fi
    rm -f "$web/proxy-wifi-state.json"
    [ "$rc" = 0 ] && rm -rf "$addon"
}
case "$mode" in --check|--install) ;; *) fail 'Usage: sh install.sh --check | --install ' ;; esac
verify_payload
prerequisites
if current_exact; then
    printf '%s\n' 'SSID for Clash (Merlin) 2.0.1 payload already installed. No changes made.'
    exit 0
fi
check_fresh
if [ "$mode" = --check ]; then printf 'Preflight passed: fresh install, page %s. No changes made.\n' "$page"; exit 0; fi
lock_all
trap 'unlock_all' EXIT
trap 'exit 1' HUP INT TERM
check_fresh
mkdir "$addon"
mkdir "$meta"
failed_install() {
    rc=$?
    trap - EXIT
    if [ "$rc" -ne 0 ]; then restore_fresh || printf 'Automatic rollback incomplete: retain %s\n' "$meta" >&2; fi
    unlock_all
    exit "$rc"
}
trap 'failed_install' EXIT
cp -p "$clash/clashUI.asp" "$meta/clashUI.orig"
cp -p "$menu" "$meta/menu.orig"
patch_clash || fail 'Clash UI patch anchors differ.'
for f in $files hook.sh wrapper.sh; do
    perm=700; [ "$f" != page.asp ] || perm=644
    replace_file "$here/files/$f" "$addon/$f" "$perm"
done
printf '%s\n' "$page" >"$addon/page-id"
printf '%s\n' "$clash_page" >"$meta/clash-page"
replace_file "$here/files/wrapper.sh" "$wrapper" 700
replace_file "$meta/clashUI.new" "$clash/clashUI.asp" 600
replace_file "$meta/clashUI.new" "$served" 644
replace_file "$addon/page.asp" "$web/$page" 644
# Register menu while owning the Clash lock, before exposing hooks.
awk -v p="$page" '{print} index($0,"url: \"Tools_OtherSettings.asp\", tabName:"){print "{url: \"" p "\", tabName: \"SSID for Clash (Merlin)\"},";n++} END{if(n!=1)exit 1}' "$menu" >"$meta/menu.new" || fail 'Menu anchor mismatch.'
[ "$menu" -ef "$clash_menu" ] || fail 'Menu mount changed.'
cat "$meta/menu.new" >"$clash_menu"
# Initial unbound state prevents Clash guard from blocking initial configuration.
options=$(sh "$addon/control.sh" discover) || fail 'Network discovery failed.'
jq -n --arg page "$clash_page" --argjson options "$options" --argjson ts "$(date +%s)" '{version:"2.0",status:"unbound",message:"请选择一个独立 Wi-Fi。",requestId:"",receipt:{},key:"",ssid:"",subnet:"",bridge:"",vlan:"",gateway:"",clashPage:$page,networks:$options,health:{},lastProbe:{},timestamp:$ts}' >"$meta/status.new"
replace_file "$meta/status.new" "$web/proxy-wifi-state.json" 644
for f in $hooks; do install_hook "$f"; done
cru a "$job" '* * * * * /jffs/scripts/proxy-wifi >/dev/null 2>&1'
printf '%s\n' fresh-2.0 >"$meta/state"
trap 'unlock_all' EXIT
printf '%s\n' 'Installed SSID for Clash (Merlin) 2.0.1 (unbound). No YAML changes or Mihomo restart.'
