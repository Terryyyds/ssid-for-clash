#!/bin/sh
set -eu
export MERLIN_ROOT="${MERLIN_ROOT:-}"
PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH
umask 077

base=/jffs/addons/proxy-wifi
state=/tmp/proxy-wifi
config=$base/binding
web=/www/user
menu=/www/require/modules/menuTree.js
clash_menu=/tmp/clash_for_merlin-storage/menuTree.js
. "$base/networks.sh"
. "$base/health.sh"
health_json='{}'

command=${1:-reconcile}
if [ "$command" = discover ]; then network_choices all; exit; fi
mkdir -p "$state" "$web"
exec 9>"$state/lock"
flock -x 9
trap 'rm -f "$state"/status.new "$state"/menu.new "$state"/avahi.new "$config.next"' EXIT

register_page() {
    local page
    [ -f "$base/page-id" ] || return 1
    page=$(cat "$base/page-id")
    case "$page" in user[0-9].asp|user[0-9][0-9].asp) ;; *) return 1 ;; esac
    if ! cmp -s "$base/page.asp" "$web/$page"; then
        cp "$base/page.asp" "$web/$page" && chmod 644 "$web/$page" || return 1
    fi
    [ "$menu" -ef "$clash_menu" ] || return 0
    if [ "$(grep -Fc "url: \"$page\"" "$menu" || :)" = 1 ] &&
       grep -Fq "url: \"$page\", tabName: \"SSID for Clash (Merlin)\"" "$menu"; then return 0; fi
    # Migrate either legacy title in place; register only when the entry is absent.
    # Share the existing Clash manager lock while editing its mounted menu.
    (
        lockdir=/tmp/clash_for_merlin-storage/control.lock
        mkdir "$lockdir" 2>/dev/null || exit 1
        trap 'rm -f "$lockdir/owner"; rmdir "$lockdir" 2>/dev/null || :' EXIT
        trap 'exit 1' HUP INT TERM
        printf '%s\n' "$$" >"$lockdir/owner" || exit 1
        [ "$menu" -ef "$clash_menu" ] || exit 1
        awk -v page="$page" '
            { lines[NR]=$0 }
            index($0, "url: \"" page "\"") { n++; hit=NR }
            index($0, "url: \"Tools_OtherSettings.asp\", tabName:") { anchor=NR; anchors++ }
            END {
                if(n>1 || (n==0 && anchors!=1)) exit 1
                if(n==1 && lines[hit] !~ /^[[:space:]]*\{url: "user[0-9]+[.]asp", tabName: "(Proxy Wi-Fi|SSID for Clash( [(]Merlin[)])?)"\},[[:space:]]*$/) exit 1
                for(i=1;i<=NR;i++) {
                    if(i==hit) sub(/tabName: "(Proxy Wi-Fi|SSID for Clash( [(]Merlin[)])?)"/, "tabName: \"SSID for Clash (Merlin)\"", lines[i])
                    print lines[i]
                    if(n==0 && i==anchor) print "{url: \"" page "\", tabName: \"SSID for Clash (Merlin)\"},"
                }
            }' "$menu" >"$state/menu.new" || exit 1
        grep -Fq "url: \"$page\", tabName: \"SSID for Clash (Merlin)\"" "$state/menu.new" || exit 1
        [ "$menu" -ef "$clash_menu" ] || exit 1
        if ! cmp -s "$state/menu.new" "$menu"; then
            cat "$state/menu.new" >"$clash_menu" || exit 1
        fi
    )
}

clash_page_id() {
    local p own
    p=$(sed -n 's/^page=//p' /jffs/addons/clash_for_merlin/storage-install.conf 2>/dev/null) || return 0
    own=$(cat "$base/page-id" 2>/dev/null) || return 0
    case "$p" in user[0-9].asp|user[0-9][0-9].asp) ;; *) return 0 ;; esac
    [ "$p" != "$own" ] && [ -f "$web/$p" ] || return 0
    printf '%s' "$p"
}

publish() {
    local health="$1" message="$2" options receipt='{}' last_probe='{}'
    # Always describe the saved binding, even if a proposed switch was refused.
    if [ -n "${selected:-}" ] && [ -z "${shown_gateway:-}" ] && active_network "$selected"; then
        shown_name=$ssid shown_bridge=$bridge shown_subnet=$subnet shown_vlan=$vlan shown_gateway=$gateway
    fi
    options=$(network_choices all) || options='[]' 
    if [ -n "${request_id:-}" ]; then
        jq -cn --arg id "$request_id" --arg message "$message" --arg status "$health" --arg action "$command" \
            '{id:$id,message:$message,status:$status,action:$action}' >"$state/receipt.new" || return 1
        mv -f "$state/receipt.new" "$state/receipt" || return 1
    fi
    if [ -r "$state/receipt" ]; then receipt=$(cat "$state/receipt"); fi
    if [ "$command" = probe ] && [ "$health_json" != '{}' ] && [ -n "$selected" ]; then
        jq -cn --arg key "$selected" --argjson timestamp "$(date +%s)" --argjson health "$health_json" '{key:$key,timestamp:$timestamp,health:$health}' >"$state/probe.new" && mv -f "$state/probe.new" "$state/probe" || return 1
    fi
    if [ -r "$state/probe" ]; then last_probe=$(jq -c --arg key "$selected" 'if .key==$key then . else {} end' "$state/probe") || last_probe='{}'; fi
    jq -n --arg status "$health" --arg message "$message" \
        --arg key "${selected:-}" --arg ssid "${shown_name:-}" \
        --arg subnet "${shown_subnet:-}" --arg bridge "${shown_bridge:-}" --arg vlan "${shown_vlan:-}" \
        --arg gateway "${shown_gateway:-}" --arg clashPage "$(clash_page_id)" --argjson options "$options" --argjson details "$health_json" \
        --argjson receipt "$receipt" --argjson last_probe "$last_probe" --argjson timestamp "$(date +%s)" \
        '{version:"2.0",status:$status,message:$message,requestId:($receipt.id // ""),receipt:$receipt,key:$key,ssid:$ssid,subnet:$subnet,bridge:$bridge,vlan:$vlan,gateway:$gateway,clashPage:$clashPage,networks:$options,health:$details,lastProbe:$last_probe,timestamp:$timestamp}' \
        >"$state/status.new" || return 1
    chmod 644 "$state/status.new" && mv -f "$state/status.new" "$web/proxy-wifi-state.json"
}

current_binding() {
    if [ -r "$config" ]; then cat "$config"; fi
}

observe_identity() {
    # NVRAM survives wireless restarts. A missing profile row in an otherwise
    # populated table means the administrator must approve a binding again.
    if [ -n "$selected" ] && [ ! -e "$base/needs-rebind" ] &&
        profile_rows | grep -q '^0>DEFAULT>' && ! profile_identity "$selected"; then
        printf '%s\n' "$selected" >"$base/needs-rebind"
    fi
}

apply_rules() {
    local previous_bridge profile
    rm -f "$state/attempted" || return 1
    active_network "$1" || return 1
    management_ports=80,8443,9090
    mark=0x40000000/0x40000000
    table=154
    priority=19
    proxy_port=17890
    dns_port=1053
    profile=/jffs/configs/avahi-daemon.conf.add
    if [ -f "$profile" ] && { ! grep -Fxq '# proxy-wifi-addon' "$profile" || ! awk '
        /^[[:space:]]*$/ || /^# proxy-wifi-addon$/ || /^\[server\]$/ || /^\[reflector\]$/ || /^allow-interfaces=br[0-9]+,br[0-9]+$/ || /^enable-reflector=yes$/ || /^reflect-ipv=no$/ {next}
        {exit 1}' "$profile"; }; then
        logger -t proxy-wifi 'Avahi already has a separate custom configuration'
        return 1
    fi
    export bridge subnet main_bridge main_subnet management_ip management_ports gateway mark table priority proxy_port dns_port vlan
    sh -e "$base/firewall.sh" || return 1
    printf '\n# proxy-wifi-addon\n[server]\nallow-interfaces=%s,%s\n\n[reflector]\nenable-reflector=yes\nreflect-ipv=no\n' \
        "$main_bridge" "$bridge" >"$state/avahi.new" || return 1
    if ! cmp -s "$profile" "$state/avahi.new"; then
        chmod 644 "$state/avahi.new" || return 1
        : >"$state/avahi-pending" || return 1
        mv "$state/avahi.new" "$profile" || return 1
    fi
    if [ -e "$state/avahi-pending" ]; then
        service restart_mdns >/dev/null || return 1
        rm -f "$state/avahi-pending" || return 1
    fi
    if [ -f "$state/active" ]; then
        read -r previous_bridge <"$state/active"
        if [ "$previous_bridge" != "$bridge" ] && [ -d "/sys/class/net/$previous_bridge/bridge" ]; then
            restore_wired "$previous_bridge" || return 1
        fi
    fi
    printf '%s\n' "$bridge" >"$state/active" || return 1
    shown_name=$ssid shown_bridge=$bridge shown_subnet=$subnet shown_vlan=$vlan shown_gateway=$gateway
}

restore_wired() {
    local old="$1" member failed=0
    [ -r "$state/wired-$old" ] || return 0
    while IFS= read -r member; do
        case "$member" in eth*.[0-9]*) ;; *) failed=1; continue ;; esac
        [ -e "/sys/class/net/$member" ] || continue
        [ ! -e "/sys/class/net/$old/brif/$member" ] || continue
        if [ -e "/sys/class/net/$member/master" ]; then
            logger -t proxy-wifi "Not moving $member from another bridge"; failed=1; continue
        fi
        brctl addif "$old" "$member" || failed=1
    done <"$state/wired-$old"
    [ "$failed" = 0 ] || return 1
    rm -f "$state/wired-$old"
}

detach_chain() {
    local tool="$1" table_name="$2" parent="$3" chain="$4" snapshot count
    snapshot=$("$tool" -t "$table_name" -S) || return 1
    # Refuse to remove any chain referenced by an unrelated rule.
    printf '%s\n' "$snapshot" | awk -v p="$parent" -v c="$chain" '
       $1=="-A" {for(i=3;i<NF;i++) if(($i=="-j"||$i=="-g") && $(i+1)==c && $0!="-A " p " -j " c) exit 1}' || return 1
    count=$(printf '%s\n' "$snapshot" | awk -v j="-A $parent -j $chain" '$0==j{n++} END{print n+0}')
    while [ "$count" -gt 0 ]; do
        "$tool" -t "$table_name" -D "$parent" -j "$chain" || return 1
        count=$((count-1))
    done
    if printf '%s\n' "$snapshot" | grep -Fxq -- "-N $chain"; then
        "$tool" -t "$table_name" -F "$chain" && "$tool" -t "$table_name" -X "$chain" || return 1
    fi
}

clear_stale_binding() {
    local old routes rules file
    # Remove only the known owned references and chains. Keep forwarding block until interception is gone.
    detach_chain iptables mangle PREROUTING PW54_PRE || return 1
    detach_chain iptables nat PREROUTING PW54_DNS || return 1
    rules=$(ip -4 rule show) || return 1
    old=$(printf '%s\n' "$rules" | awk '$1=="19:" && /fwmark 0x40000000\/0x40000000/ && $NF=="154" {
        for(i=2;i<NF;i++) if($i=="iif" && $(i+1) ~ /^br[0-9]+$/) {print $(i+1); n++}
    } END{if(n>1)exit 1}') || return 1
    if [ -n "$old" ]; then
        ip -4 rule del pref 19 iif "$old" fwmark 0x40000000/0x40000000 lookup 154 || return 1
    fi
    rules=$(ip -4 rule show) || return 1
    routes=$(ip -4 route show table 154 2>/dev/null || :)
    if ! printf '%s\n' "$rules" | awk '$NF==154{f=1}END{exit !f}' &&
       printf '%s\n' "$routes" | awk 'NR==1 && /^local default dev lo( scope host)?[[:space:]]*$/ {ok=1}END{exit !(NR==1&&ok)}'; then
        ip -4 route del table 154 local 0.0.0.0/0 dev lo || return 1
    fi
    detach_chain iptables filter INPUT PW54_IN || return 1
    detach_chain ip6tables filter INPUT PW54_IN || return 1
    detach_chain ip6tables filter OUTPUT PW54_OUT || return 1
    detach_chain ip6tables filter FORWARD PW54_FWD || return 1
    detach_chain iptables filter FORWARD PW54_FWD || return 1
    if grep -Fxq '# proxy-wifi-addon' /jffs/configs/avahi-daemon.conf.add 2>/dev/null; then
        # Do not delete administrator-added content, even if it contains our marker.
        awk '/^[[:space:]]*$/ || /^# proxy-wifi-addon$/ || /^\[server\]$/ || /^\[reflector\]$/ || /^allow-interfaces=br[0-9]+,br[0-9]+$/ || /^enable-reflector=yes$/ || /^reflect-ipv=no$/ {next} {exit 1}' /jffs/configs/avahi-daemon.conf.add || return 1
        : >"$state/avahi-pending" || return 1
        rm -f /jffs/configs/avahi-daemon.conf.add || return 1
    fi
    if [ -e "$state/avahi-pending" ]; then
        service restart_mdns >/dev/null || return 1
        rm -f "$state/avahi-pending" || return 1
    fi
    for file in "$state"/wired-br*; do
        [ -r "$file" ] || continue
        old=${file##*/wired-}
        case "$old" in br[0-9]*) ;; *) return 1 ;; esac
        if [ -d "/sys/class/net/$old/bridge" ]; then restore_wired "$old" || return 1; fi
    done
    rm -f "$state/active"
}

# Do not overwrite a working binding with an incompatible new network.
rollback_binding() {
    local attempted="$1"
    if [ -n "$selected" ]; then
        apply_rules "$selected" || return 1
        if [ "$attempted" != "$bridge" ] && [ -d "/sys/class/net/$attempted/bridge" ]; then
            restore_wired "$attempted" || return 1
        fi
    elif [ -e "$state/attempted" ]; then
        clear_stale_binding || return 1
    fi
}

register_page || logger -t proxy-wifi 'SSID for Clash (Merlin) page registration will retry on the next refresh'
selected=$(current_binding)
requested=
request_id=
case "$command" in
    bind) requested=${2:-}; request_id=${3:-} ;;
    unbind|probe) request_id=${2:-} ;;
esac
# A replayed firmware event must not reapply a previously handled command.
if [ -n "$request_id" ]; then
    case "$request_id" in *[!0-9]*) exit 2 ;; esac
    [ "${#request_id}" -le 16 ] || exit 2
    if [ -r "$state/receipt" ] && [ "$(jq -r '.id // ""' "$state/receipt")" = "$request_id" ]; then exit 0; fi
fi
case "$command" in
    observe)
        observe_identity
        exit 0
        ;;
    bind)
        if ! active_network "$requested"; then
            publish invalid '所选网络不可用。已有绑定未更改。'
            exit 1
        fi
        target_bridge=$bridge
        if [ "$selected" != "$requested" ]; then
            check_health
            if [ "$health_status" != ready ]; then
                health_json='{}'
                publish config_error '新绑定未执行：请先在 Clash 配置 TProxy 17890 和与所选网关匹配的 DNS 1053。跨网段切换可使用受防火墙保护的通配监听。'
                exit 1
            fi
        fi
        if ! apply_rules "$requested"; then
            if rollback_binding "$target_bridge"; then
                publish invalid '应用失败，已尝试恢复原网络配置；请验证。'
            else
                publish rollback_error '应用及回滚失败。请保持普通 Wi-Fi 连接并检查路由器日志。'
            fi
            exit 1
        fi
        if ! { printf '%s\n' "$requested" >"$config.next" && mv -f "$config.next" "$config"; }; then
            rollback_binding "$target_bridge" || :
            publish rollback_error '绑定保存失败；已尝试恢复旧配置。'
            exit 1
        fi
        rm -f "$base/needs-rebind"
        selected=$requested
        ;;
    unbind)
        if ! clear_stale_binding; then
            if [ -n "$selected" ]; then apply_rules "$selected" || :; fi
            publish rollback_error '解除绑定未完成，已尝试恢复原绑定；请检查日志。'
            exit 1
        fi
        if ! rm -f "$config" "$base/needs-rebind"; then
            if [ -n "$selected" ]; then apply_rules "$selected" || :; fi
            publish rollback_error '解除绑定的持久化操作失败；已尝试恢复。'
            exit 1
        fi
        selected=
        rm -f "$state/probe"
        publish unbound '已解除代理绑定；该网络恢复由梅林原有网络策略管理，可能直接出网。'
        exit 0
        ;;
    reconcile|probe)
        if [ -z "$selected" ]; then
            publish unbound '请选择一个独立 Wi-Fi。'
            exit 0
        fi
        observe_identity
        if [ -e "$base/needs-rebind" ]; then
            if clear_stale_binding; then publish rebind '网络配置已删除或 VLAN 已更改，请重新选择。'; else publish rollback_error '旧绑定清理失败，请检查日志。'; fi
            exit 0
        fi
        if ! active_network "$selected"; then
            publish waiting '已绑定网络暂不可用，等待网络启动。'
            exit 0
        fi
        if ! apply_rules "$selected"; then
            publish invalid '转发规则未能完整应用，请检查路由器日志。'
            exit 1
        fi
        ;;
    *) exit 2 ;;
esac
check_health "$command"
publish "$health_status" "$health_message"
