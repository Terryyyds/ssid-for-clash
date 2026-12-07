#!/bin/sh
# Fresh installation only. Explicitly unbind in the UI first, on ordinary LAN.
set -eu
umask 077
addon=/jffs/addons/proxy-wifi
meta=$addon/install-meta
scripts=/jffs/scripts
clash=/jffs/addons/clash_for_merlin/storage-manager
clstate=/tmp/clash_for_merlin-storage
pwstate=/tmp/proxy-wifi
web=/www/user
menu=/www/require/modules/menuTree.js
clash_menu=$clstate/menuTree.js
fail() { echo "ERROR: $*" >&2; exit 1; }
regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
replace_file() { cp "$1" "$2.sfc-remove.$$" && chmod "$3" "$2.sfc-remove.$$" && mv -f "$2.sfc-remove.$$" "$2"; }
case "${1:---check}" in --check|--uninstall) ;; *) fail 'Usage: sh uninstall.sh --check | --uninstall' ;; esac
verify() {
    [ "$(cat "$meta/state" 2>/dev/null || :)" = fresh-2.0 ] || fail 'Fresh-install record missing; use the original migration rollback for legacy installations.'
    [ ! -e "$addon/binding" ] && [ ! -e "$addon/needs-rebind" ] || fail 'Unbind from ordinary LAN using the UI first (the SSID may resume direct internet access).'
    page=$(cat "$addon/page-id"); clash_page=$(cat "$meta/clash-page")
    for p in "$page" "$clash_page"; do case "$p" in user[0-9].asp|user[0-9][0-9].asp) ;; *) fail 'Invalid page ID.' ;; esac; done
    [ "$page" != "$clash_page" ] && [ "$clash_page" = "$(sed -n 's/^page=//p' /jffs/addons/clash_for_merlin/storage-install.conf)" ] || fail 'Clash page changed.'
    regular "$clash/clashUI.asp" && cmp -s "$meta/clashUI.new" "$clash/clashUI.asp" && cmp -s "$meta/clashUI.new" "$web/$clash_page" || fail 'Clash UI changed; do not overwrite later changes.'
    regular "$meta/clashUI.orig" && regular "$web/$page" && cmp -s "$web/$page" "$addon/page.asp" || fail 'Page or original backup differs.'
    regular "$scripts/proxy-wifi" && cmp -s "$scripts/proxy-wifi" "$addon/wrapper.sh" || fail 'Wrapper differs.'
    [ "$menu" -ef "$clash_menu" ] || fail 'Clash menu mount unavailable.'
    for f in services-start firewall-start service-event; do
        regular "$scripts/$f" && [ "$(grep -Fc '# ssid-for-clash-v2' "$scripts/$f" || :)" = 1 ] || fail "Hook changed: $f"
        line=$(grep -F '# ssid-for-clash-v2' "$meta/$f.new")
        grep -Fxq "$line" "$scripts/$f" || fail "Hook changed: $f"
    done
    for family in iptables ip6tables; do
        snapshot=$($family-save 2>/dev/null) || fail "Cannot inspect $family rules."
        ! printf '%s\n' "$snapshot" | grep -Eq '(^:PW54_|[[:space:]]PW54_)' || fail 'Residual PW54 rules; inspect unbind before uninstall.'
    done
    ! ip -4 rule show | grep -Eq '^19:|lookup 154$' || fail 'Policy route remains; inspect unbind.'
    [ -z "$(ip -4 route show table 154 2>/dev/null || :)" ] || fail 'Routing table 154 remains.'
    ! grep -Fxq '# proxy-wifi-addon' /jffs/configs/avahi-daemon.conf.add 2>/dev/null || fail 'Avahi configuration remains.'
}
verify
if [ "${1:---check}" = --check ]; then echo 'Uninstall preflight passed. No changes made.'; exit 0; fi
mkdir -p "$pwstate"
exec 9>"$pwstate/lock"; flock -x 9
mkdir "$clstate/control.lock" 2>/dev/null || fail 'Clash manager busy.'
printf '%s\n' "$$" >"$clstate/control.lock/owner"
trap 'rm -f "$clstate/control.lock/owner"; rmdir "$clstate/control.lock" 2>/dev/null || :; flock -u 9 || :' EXIT
trap 'exit 1' HUP INT TERM
verify
# Prepare all edits before stopping scheduler. Preserve unrelated hook/menu changes.
for f in services-start firewall-start service-event; do
    cp -p "$scripts/$f" "$meta/$f.uninstall-orig"
    awk '!/# ssid-for-clash-v2$/' "$scripts/$f" >"$meta/$f.uninstall-new"
done
cp -p "$menu" "$meta/menu.uninstall-orig"
awk -v p="$page" 'index($0,"url: \"" p "\""){if($0 !~ /^[[:space:]]*\{url: "user[0-9]+[.]asp", tabName: "(Proxy Wi-Fi|SSID for Clash( [(]Merlin[)])?)"\},[[:space:]]*$/)exit 1; n++;next} {print} END{if(n!=1)exit 1}' "$menu" >"$meta/menu.uninstall-new" || fail 'Menu entry differs.'
rollback_uninstall() {
    rc=$?; trap - EXIT
    if [ "$rc" -ne 0 ]; then
        for f in services-start firewall-start service-event; do replace_file "$meta/$f.uninstall-orig" "$scripts/$f" 755 || :; done
        replace_file "$meta/clashUI.new" "$clash/clashUI.asp" 600 || :
        replace_file "$meta/clashUI.new" "$web/$clash_page" 644 || :
        cat "$meta/menu.uninstall-orig" >"$clash_menu" || :
        replace_file "$addon/page.asp" "$web/$page" 644 || :
        replace_file "$addon/wrapper.sh" "$scripts/proxy-wifi" 700 || :
        cru a ProxyWifiReconcile '* * * * * /jffs/scripts/proxy-wifi >/dev/null 2>&1' || :
        echo 'Uninstall failed; restoration attempted. Retain install-meta and inspect.' >&2
    fi
    rm -f "$clstate/control.lock/owner"; rmdir "$clstate/control.lock" 2>/dev/null || :; flock -u 9 || :
    exit "$rc"
}
trap rollback_uninstall EXIT
cru d ProxyWifiReconcile
for f in services-start firewall-start service-event; do replace_file "$meta/$f.uninstall-new" "$scripts/$f" 755; done
replace_file "$meta/clashUI.orig" "$clash/clashUI.asp" 600
replace_file "$meta/clashUI.orig" "$web/$clash_page" 644
cat "$meta/menu.uninstall-new" >"$clash_menu"
rm -f "$web/$page" "$scripts/proxy-wifi" "$web/proxy-wifi-state.json"
# Keep a recovery snapshot instead of deleting source/metadata.
archive=$addon.removed-$(date +%s)-$$
[ ! -e "$archive" ] || fail 'Archive path occupied.'
mv "$addon" "$archive"
echo "Uninstalled. Backup retained at $archive; Mihomo YAML unchanged."
