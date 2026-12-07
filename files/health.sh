#!/bin/sh
# Sourced by control.sh. No YAML writes; credentials remain in the local subshell.
clash_api() (
    [ -r /jffs/addons/clash_for_merlin/storage-manager/lib.sh ] || exit 1
    . /jffs/addons/clash_for_merlin/storage-manager/lib.sh || exit 1
    load_connection || exit 1
    probe_api "$1" 2>/dev/null
)

# Snapshot check for TCP/UDP sockets owned by the running Clash/Mihomo PID.
# Wildcard IPv6 listener is accepted as a possible dual-stack listener (actual IPv4 is probed separately).
socket_ok() {
    printf '%s\n' "$sockets" | awk -v proto="$1" -v addr="$2" -v port="$3" -v pids="$pids" '
        BEGIN {n=split(pids,a," ");for(i=1;i<=n;i++)known[a[i]]=1}
        $1~("^" proto "6?$") && ($4==addr ":" port || $4=="0.0.0.0:" port || $4==":::" port || $4=="[::]:" port || $4=="*:" port) {
            if(proto=="tcp" && $6!="LISTEN") next
            split($NF,p,"/"); if(known[p[1]]) ok=1
        } END{exit !ok}'
}

# Config contract: this is independent of whether the API process is currently healthy.
config_compatible() {
    jq -e --arg gateway "$gateway" '
       .["tproxy-port"] == 17890 and .["allow-lan"] == true and
       ((.["bind-address"] // "*") as $b | $b=="*" or $b=="0.0.0.0" or $b==$gateway or $b=="::" or $b=="[::]") and
       ((.mode // "rule") | ascii_downcase)=="rule" and
       .dns.enable==true and .dns["enhanced-mode"]=="redir-host" and
       (.dns.listen as $l | $l==($gateway+":1053") or $l=="0.0.0.0:1053" or $l=="[::]:1053" or $l==":1053")
    ' >/dev/null 2>&1
}

bool_json() { if "$@"; then printf true; else printf false; fi; }
# Only called after a successful rule reconciliation or as an explicit check.
check_health() {
    local active_config config_ok t_tcp t_udp d_tcp d_udp core_ok dns_probe=untested proxy_probe=untested group encoded result mixed_scope=unknown auth_state=unknown
    local attempt
    pids=$(pidof clash 2>/dev/null || :)
    [ -n "$pids" ] || pids=$(pidof mihomo 2>/dev/null || :)
    sockets=$(netstat -lnptu 2>/dev/null || :)
    core_ok=false; [ -z "$pids" ] || core_ok=true
    t_tcp=$(bool_json socket_ok tcp "$gateway" 17890)
    t_udp=$(bool_json socket_ok udp "$gateway" 17890)
    d_tcp=$(bool_json socket_ok tcp "$gateway" 1053)
    d_udp=$(bool_json socket_ok udp "$gateway" 1053)
    if printf '%s\n' "$sockets" | awk '$4=="0.0.0.0:7890" || $4==":::7890" || $4=="[::]:7890" || $4=="*:7890" {found=1} END{exit !found}'; then mixed_scope=wildcard; fi
    if [ "$mixed_scope" = unknown ] && printf '%s\n' "$sockets" | awk '$4=="127.0.0.1:7890"{f=1}END{exit !f}'; then mixed_scope=loopback; fi
    auth_state=$(
        [ -r /jffs/addons/clash_for_merlin/storage-manager/lib.sh ] || { printf unknown; exit; }
        . /jffs/addons/clash_for_merlin/storage-manager/lib.sh 2>/dev/null && load_connection 2>/dev/null || { printf unknown; exit; }
        if [ -n "$SECRET" ]; then printf configured; else printf empty; fi
    )
    active_config=$(clash_api yml/json || :)
    config_ok=unknown
    if [ -n "$active_config" ]; then
        if printf '%s' "$active_config" | config_compatible; then config_ok=ok; else config_ok=mismatch; fi
    fi
    # Explicit user-requested probes only. dig tests the real IPv4 socket; API fallback is marked as resolver-only.
    if [ "${1:-}" = probe ] && [ "$d_tcp" = true ] && [ "$d_udp" = true ]; then
        for attempt in 1 2; do
            if type dig >/dev/null 2>&1; then
                if dig +time=3 +tries=1 +short "@$gateway" -p 1053 www.baidu.com A | grep -Eq '^[0-9]+(\.[0-9]+){3}$' &&
                   dig +time=3 +tries=1 +short "@$gateway" -p 1053 www.google.com A | grep -Eq '^[0-9]+(\.[0-9]+){3}$' &&
                   dig +tcp +time=3 +tries=1 +short "@$gateway" -p 1053 www.google.com A | grep -Eq '^[0-9]+(\.[0-9]+){3}$'; then dns_probe=socket_ok; else dns_probe=failed; fi
            else
                # This tests the internal resolver, NOT a client DNS packet or port 1053.
                if result=$(clash_api 'dns/query?name=www.baidu.com&type=A') && printf '%s' "$result" | jq -e '(.Answer // []) | any(.type==1)' >/dev/null 2>&1 &&
                   result=$(clash_api 'dns/query?name=www.google.com&type=A') && printf '%s' "$result" | jq -e '(.Answer // []) | any(.type==1)' >/dev/null 2>&1; then dns_probe=resolver_ok; else dns_probe=unsupported_or_failed; fi
            fi
            case "$dns_probe" in socket_ok|resolver_ok) break ;; esac
        done
    fi
    if [ "${1:-}" = probe ] && [ "$config_ok" = ok ]; then
        # Probe the final MATCH group, only if it names a configured group; not a transparent-client test.
        group=$(printf '%s' "$active_config" | jq -r '([.rules[]? | select(type=="string" and startswith("MATCH,")) | split(",")[1]] | last) as $g | if any(.["proxy-groups"][]?; .name==$g) then $g else empty end' 2>/dev/null || :)
        if [ -n "$group" ]; then
            encoded=$(printf '%s' "$group" | jq -sRr @uri)
            for attempt in 1 2; do
                if result=$(clash_api "proxies/$encoded/delay?timeout=1500&url=https%3A%2F%2Fwww.google.com%2Fgenerate_204") && printf '%s' "$result" | jq -e '.delay | type=="number" and .>=0' >/dev/null 2>&1; then proxy_probe=group_ok; else proxy_probe=failed_or_timeout; fi
                [ "$proxy_probe" != group_ok ] || break
            done
        else proxy_probe=not_applicable; fi
    fi
    health_json=$(jq -cn --argjson core "$core_ok" --argjson tt "$t_tcp" --argjson tu "$t_udp" --argjson dt "$d_tcp" --argjson du "$d_udp" --arg cfg "$config_ok" --arg dns "$dns_probe" --arg proxy "$proxy_probe" --arg mixed "$mixed_scope" --arg auth "$auth_state" '{core:$core,tproxyTCP:$tt,tproxyUDP:$tu,dnsTCP:$dt,dnsUDP:$du,config:$cfg,dnsProbe:$dns,proxyProbe:$proxy,mixedScope:$mixed,apiAuth:$auth}')
    if [ "$core_ok" != true ] || [ "$t_tcp" != true ] || [ "$t_udp" != true ]; then
        health_status=stopped; health_message='规则已应用；Mihomo TProxy TCP/UDP 未就绪。'
    elif [ "$d_tcp" != true ] || [ "$d_udp" != true ]; then
        health_status=dns_error; health_message='规则已应用；DNS 1053 TCP/UDP 未就绪。'
    elif [ "$config_ok" != ok ]; then
        health_status=config_error; health_message='规则已应用；Mihomo 配置不匹配或无法读取。'
    elif [ "$dns_probe" = failed ] || [ "$proxy_probe" = failed_or_timeout ]; then
        health_status=probe_error; health_message='本地依赖已就绪，但主动检测失败或超时。'
    else
        health_status=ready; health_message='规则及本地依赖已就绪；实际客户端联网仍需验证。'
    fi
}
