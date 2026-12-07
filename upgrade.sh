#!/bin/sh
# SSID for Clash 2.0, legacy 1.x version-matched upgrade. No restart or YAML writes.
set -eu
umask 077
here=$(CDPATH= cd -P -- "$(dirname -- "$0")" && pwd -P)
addon=/jffs/addons/proxy-wifi
clash=/jffs/addons/clash_for_merlin/storage-manager
backup=/jffs/addons/proxy-wifi-v2-backup
pwstate=/tmp/proxy-wifi
clstate=/tmp/clash_for_merlin-storage
files='control.sh firewall.sh event.sh page.asp'
mode=${1:---check}
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
hash() {
    if type sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
    else openssl dgst -sha256 "$1" | awk '{print $NF}'; fi
}
expected() {
    case "$1" in
        control.sh) printf %s 80c9f64ee7ea802eaf2dedf7e62e699de78a64788105287b08a26060a158d0b7 ;;
        firewall.sh) printf %s 1c85477f4c340f20d0e51b837582b5f8f4d8b5068343d5371266d02dad34da11 ;;
        event.sh) printf %s 64d8fc6097690ad0923c0b43d95347100215472ad0ebd97d43035de1b2092b25 ;;
        page.asp) printf %s 7021f88f97fe5d4e1e3623922104abec6f407e904b9098e7178dcb24aef3dad6 ;;
        networks.sh) printf %s 902a955a4f680d7af610b4059f11bd2544c09d80a3777e52d13bd6d27ea85081 ;;
    esac
}
regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
page_path() {
    page=$(sed -n 's/^page=//p' /jffs/addons/clash_for_merlin/storage-install.conf)
    case "$page" in user[0-9].asp|user[0-9][0-9].asp) ;; *) fail 'Invalid Clash page id.' ;; esac
    served=/www/user/$page
}
# The transcript contains the complete Proxy Wi-Fi scripts, but only the first 370 lines of Clash UI.
# Refuse mismatches; patch ONLY the known prefix on-device, retaining the full unknown tail.
validate() {
    [ -d "$addon" ] && [ ! -L "$addon" ] && [ -d "$clash" ] && [ ! -L "$clash" ] || fail 'Unexpected installation paths.'
    for f in $files networks.sh; do
        regular "$addon/$f" && [ "$(hash "$addon/$f")" = "$(expected "$f")" ] || fail "Version mismatch: $f. No changes made."
    done
    [ ! -e "$addon/health.sh" ] && [ ! -e "$backup" ] || fail 'Existing upgrade or backup; do not overwrite.'
    regular "$clash/clashUI.asp" || fail 'Clash UI source unavailable.'
    prefix_hash=$(sed -n '1,370p' "$clash/clashUI.asp" | {
        if type sha256sum >/dev/null 2>&1; then sha256sum | awk '{print $1}'; else openssl dgst -sha256 | awk '{print $NF}'; fi
    })
    [ "$prefix_hash" = 0fe132b65d497550a634c3f34c52f7020f8ec537df138e8c3bc137d68b6e3b28 ] || fail 'Clash UI prefix mismatch; do not patch.'
    page_path
    regular "$served" && cmp -s "$served" "$clash/clashUI.asp" || fail 'Served Clash UI differs from source; refresh/resolve first.'
    for cmd in flock awk jq netstat ip iptables ip6tables iptables-restore ip6tables-restore curl cmp; do
        type "$cmd" >/dev/null 2>&1 || fail "Missing dependency: $cmd"
    done
    for f in control.sh firewall.sh event.sh health.sh; do
        regular "$here/files/$f" && sh -n "$here/files/$f" || fail "Invalid upgrade file $f"
    done
    regular "$here/files/page.asp" && regular "$here/files/clash-ui-guard.js" || fail 'Missing upgrade UI files.'
    available=$(df -Pk /jffs | awk 'END{print $4}')
    case "$available" in ''|*[!0-9]*) fail 'Cannot verify free JFFS space.' ;; esac
    [ "$available" -ge 1024 ] || fail 'Need at least 1 MiB free JFFS space.'
    printf '%s\n' 'Preflight passed: matching original version and dependencies.'
}
lock_all() {
    mkdir -p "$pwstate" "$clstate"
    exec 9>"$pwstate/lock"
    flock -x 9
    mkdir "$clstate/control.lock" 2>/dev/null || fail 'Clash manager is busy or has a stale lock; retry after checking.'
    printf '%s\n' "$$" >"$clstate/control.lock/owner"
}
unlock_all() {
    if [ "$(cat "$clstate/control.lock/owner" 2>/dev/null || :)" = "$$" ]; then
        rm -f "$clstate/control.lock/owner"
        rmdir "$clstate/control.lock" 2>/dev/null || :
    fi
}
replace_file() {
    local src="$1" dst="$2" perm="$3" temp="$2.pw2-new.$$"
    cp "$src" "$temp" && chmod "$perm" "$temp" && mv -f "$temp" "$dst" || { rm -f "$temp"; return 1; }
}
restore_originals() {
    local ok=0 f
    for f in $files; do
        regular "$backup/$f" || return 1
        [ "$(hash "$backup/$f")" = "$(expected "$f")" ] || return 1
    done
    regular "$backup/clashUI.asp" || return 1
    [ "$(hash "$backup/clashUI.asp")" = "$(cat "$backup/clash-original.sha")" ] || return 1
    for f in control.sh firewall.sh event.sh; do replace_file "$backup/$f" "$addon/$f" 700 || ok=1; done
    replace_file "$backup/page.asp" "$addon/page.asp" 644 || ok=1
    replace_file "$backup/clashUI.asp" "$clash/clashUI.asp" 600 || ok=1
    replace_file "$backup/clashUI.asp" "$served" 644 || ok=1
    # Also refresh the served Proxy Wi-Fi page if still present; source backup remains authoritative.
    proxy_page=$(cat "$addon/page-id" 2>/dev/null || :)
    case "$proxy_page" in user[0-9].asp|user[0-9][0-9].asp)
        if [ "$proxy_page" != "$page" ] && regular "/www/user/$proxy_page"; then replace_file "$backup/page.asp" "/www/user/$proxy_page" 644 || ok=1; fi ;;
    esac
    [ "$ok" = 0 ] || return 1
    rm -f "$addon/health.sh" || return 1
    # Restore the old tab name if this release already registered it.
    menu=/www/require/modules/menuTree.js
    owned_menu=$clstate/menuTree.js
    if [ "$menu" -ef "$owned_menu" ] && [ -n "${proxy_page:-}" ]; then
        awk -v p="$proxy_page" '{if(index($0,"url: \"" p "\"") && index($0,"tabName: \"SSID for Clash\"")) sub(/tabName: "SSID for Clash"/,"tabName: \"Proxy Wi-Fi\""); print}' "$menu" >"$backup/menu.rollback" || return 1
        if ! cmp -s "$backup/menu.rollback" "$menu"; then cat "$backup/menu.rollback" >"$owned_menu" || return 1; fi
    fi
    printf '%s\n' rolled-back >"$backup/state"
}
patch_clash() {
    awk -v guard="$here/files/clash-ui-guard.js" '
       /^        async function applySettings\(\) \{/ {
           while((getline line < guard)>0) print line
           close(guard); guard_count++
       }
       /^                await saveClashConfig\(nextConfig, nextSettings\);$/ {
           print "                const freshSettings = await pw2BeforeSave(nextConfig, nextSettings);"
           print "                await saveClashConfig(nextConfig, freshSettings);"
           apply_count++; next
       }
       /^                    await fetchClashConfig\(\);$/ {
           print; print "                    if (configLoaded) showStatus(\047配置已提交；API 可用，但未验证新进程。请检查 Proxy Wi-Fi 状态。\047);"
           restart_count++; next
       }
       {print}
       END{if(guard_count!=1 || apply_count!=1 || restart_count!=1)exit 1}
    ' "$clash/clashUI.asp" >"$backup/clashUI.new" || fail 'Clash UI patch anchor mismatch.'
}
case "$mode" in
    --check) validate; exit 0 ;;
    --install|--rollback) ;;
    *) fail 'Usage: sh upgrade.sh --check | --install | --rollback' ;;
esac
# No lock is taken until the user explicitly chooses installation or rollback.
page_path
lock_all
trap 'unlock_all' EXIT
trap 'exit 1' HUP INT TERM
if [ "$mode" = --install ]; then
    validate
    mkdir "$backup"
    for f in $files; do cp -p "$addon/$f" "$backup/$f"; done
    cp -p "$clash/clashUI.asp" "$backup/clashUI.asp"
    hash "$backup/clashUI.asp" >"$backup/clash-original.sha"
    printf '%s\n' "$page" >"$backup/page-id"
    patch_clash
    printf '%s\n' installing >"$backup/state"
    failed_install() {
        rc=$?
        trap - EXIT
        if [ "$rc" -ne 0 ]; then
            printf '%s\n' 'Upgrade interrupted/failed; attempting to restore original scripts.' >&2
            restore_originals || printf '%s\n' "Automatic rollback incomplete; use $backup and --rollback." >&2
        fi
        unlock_all
        exit "$rc"
    }
    trap 'failed_install' EXIT
    # Health file first, then other scripts; the old wrapper/network discovery remain unchanged.
    replace_file "$here/files/health.sh" "$addon/health.sh" 700
    for f in firewall.sh event.sh control.sh; do replace_file "$here/files/$f" "$addon/$f" 700; done
    replace_file "$here/files/page.asp" "$addon/page.asp" 644
    replace_file "$backup/clashUI.new" "$clash/clashUI.asp" 600
    replace_file "$backup/clashUI.new" "$served" 644
    for f in control.sh firewall.sh event.sh health.sh page.asp; do printf '%s %s\n' "$(hash "$addon/$f")" "$f"; done >"$backup/installed.sha"
    printf '%s %s\n' "$(hash "$clash/clashUI.asp")" clashUI.asp >>"$backup/installed.sha"
    printf '%s\n' installed >"$backup/state"
    printf '%s\n' 'Installed. No YAML changes, no explicit Mihomo restart. Run reconcile from ordinary Wi-Fi, then refresh both pages.'
    printf 'Backup: %s\n' "$backup"
else
    [ -r "$backup/state" ] && [ -r "$backup/page-id" ] && [ "$(cat "$backup/page-id")" = "$page" ] || fail 'Backup unavailable or Clash page changed.'
    case "$(cat "$backup/state")" in
        installed)
            while read -r checksum f; do
                case "$f" in control.sh|firewall.sh|event.sh|health.sh|page.asp) target="$addon/$f" ;; clashUI.asp) target="$clash/$f" ;; *) fail 'Unknown manifest entry.' ;; esac
                regular "$target" && [ "$(hash "$target")" = "$checksum" ] || fail "File changed since upgrade: $f. Manual recovery required."
            done <"$backup/installed.sha"
            ;;
        installing) printf '%s\n' 'Interrupted install detected; restoring the saved original files.' ;;
        *) fail 'No installed upgrade to roll back.' ;;
    esac
    restore_originals || fail 'Rollback incomplete; backup retained.'
    printf '%s\n' 'Rollback complete. Current binding and Mihomo YAML preserved. Refresh both web pages; reconcile from ordinary Wi-Fi.'
fi
