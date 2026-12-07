#!/bin/sh
# SSID for Clash (Merlin) 2.0: compare complete owned chains (ordered rules), not samples.
# Called under control.sh flock. Table updates are individually atomic, not a cross-table transaction.
set -eu

# iptables -S may reorder option groups and add implicit protocol modules or /32.
# Compare complete rules, preserving the order of rules and associating each flag with its value.
canonical_rules() {
    awk '$1=="-A" {
        n=0; neg=""; bad=0
        for(i=3;i<=NF;i++) {
            if($i=="!"){neg="!"; continue}
            k=$i; if(k!~/^-/ || i==NF){bad=1;break}
            v=$(++i)
            if(k=="-m" && (v=="tcp" || v=="udp") && neg=="") continue
            if(k=="-s" || k=="-d") sub(/\/32$/, "", v)
            a[++n]=neg k "=" v; neg=""
        }
        if(bad || neg!="") {print "UNSUPPORTED:" $0; next}
        for(i=2;i<=n;i++){x=a[i]; j=i-1; while(j>=1 && a[j]>x){a[j+1]=a[j];j--}; a[j+1]=x}
        printf "%s",$2; for(i=1;i<=n;i++) printf " %s",a[i]; print ""
        for(i in a) delete a[i]
    }'
}

sync_table() {
    local tool="$1" table_name="$2" expected="$3" actual pair parent chain count first want have repair=0
    shift 3
    actual=$("$tool" -t "$table_name" -S) || return 1
    for pair; do
        parent=${pair%:*}; chain=${pair#*:}
        # Only manage exact unconditional jumps from our expected parent; refuse unknown references.
        if ! printf '%s\n' "$actual" | awk -v p="$parent" -v c="$chain" '
            $1=="-A" {for(i=3;i<NF;i++) if(($i=="-j"||$i=="-g") && $(i+1)==c && $0!="-A " p " -j " c) exit 1}' ; then
            logger -t proxy-wifi "Unexpected reference to $chain; refusing to replace"; return 1
        fi
        count=$(printf '%s\n' "$actual" | awk -v j="-A $parent -j $chain" '$0==j{n++} END{print n+0}')
        first=$(printf '%s\n' "$actual" | awk -v p="$parent" '$1=="-A" && $2==p {print;exit}')
        want=$(printf '%s\n' "$expected" | awk -v c="$chain" '$2==c' | canonical_rules)
        have=$(printf '%s\n' "$actual" | awk -v c="$chain" '$1=="-A" && $2==c' | canonical_rules)
        [ "$count" = 1 ] && [ "$first" = "-A $parent -j $chain" ] && [ "$want" = "$have" ] || repair=1
    done
    [ "$repair" = 1 ] || return 0
    {
        printf '*%s\n' "$table_name"
        for pair; do printf ':%s - [0:0]\n' "${pair#*:}"; done
        for pair; do
            parent=${pair%:*}; chain=${pair#*:}
            count=$(printf '%s\n' "$actual" | awk -v j="-A $parent -j $chain" '$0==j{n++} END{print n+0}')
            while [ "$count" -gt 0 ]; do
                printf -- '-D %s -j %s\n' "$parent" "$chain"; count=$((count-1))
            done
            printf -- '-I %s 1 -j %s\n' "$parent" "$chain"
        done
        printf '%s\n' "$expected" COMMIT
    } | "${tool}-restore" --noflush || return 1
    # Verify the committed snapshot; never claim success after a partial/foreign update.
    actual=$("$tool" -t "$table_name" -S) || return 1
    for pair; do
        parent=${pair%:*}; chain=${pair#*:}
        count=$(printf '%s\n' "$actual" | awk -v j="-A $parent -j $chain" '$0==j{n++} END{print n+0}')
        first=$(printf '%s\n' "$actual" | awk -v p="$parent" '$1=="-A" && $2==p{print;exit}')
        want=$(printf '%s\n' "$expected" | awk -v c="$chain" '$2==c' | canonical_rules)
        have=$(printf '%s\n' "$actual" | awk -v c="$chain" '$1=="-A" && $2==c' | canonical_rules)
        [ "$count" = 1 ] && [ "$first" = "-A $parent -j $chain" ] && [ "$want" = "$have" ] || return 1
    done
}

# Refuse collisions BEFORE changing firewall or bridge membership. Do not flush other routes.
route_snapshot=$(ip -4 rule show)
old_interface=$(printf '%s\n' "$route_snapshot" | awk -v pref="$priority:" -v fwmark="$mark" -v id="$table" '
    $1==pref || $NF==id {
        if($1!=pref || $NF!=id || !index($0,"fwmark " fwmark " ")) {bad=1;next}
        found=0; for(i=2;i<NF;i++) if($i=="iif" && $(i+1)~/^br[0-9]+$/){dev=$(i+1); n++; found=1}
        if(!found || $0 !~ /from all/ || $0 ~ /to |not |uidrange|suppress|oif /) bad=1
    } END{if(bad||n>1) exit 1; if(n==1)print dev}' ) || { logger -t proxy-wifi 'Policy routing collision'; exit 1; }
existing_routes=$(ip -4 route show table "$table" 2>/dev/null || :)
if [ -n "$existing_routes" ] && ! printf '%s\n' "$existing_routes" | awk 'NR==1 && /^local default dev lo( scope host)?[[:space:]]*$/ {ok=1} END{exit !(NR==1&&ok)}'; then
    logger -t proxy-wifi 'Routing table contains foreign routes'; exit 1
fi

# Validate the expected references across all tables before doing any writes.
check_refs() {
    local tool="$1" tab="$2" snap pair parent chain
    shift 2
    snap=$("$tool" -t "$tab" -S) || return 1
    for pair; do
        parent=${pair%:*}; chain=${pair#*:}
        printf '%s\n' "$snap" | awk -v p="$parent" -v c="$chain" '
            $1=="-A" {for(i=3;i<NF;i++) if(($i=="-j"||$i=="-g") && $(i+1)==c && $0!="-A " p " -j " c) exit 1}' || return 1
    done
}
check_refs iptables filter INPUT:PW54_IN FORWARD:PW54_FWD
check_refs ip6tables filter INPUT:PW54_IN FORWARD:PW54_FWD OUTPUT:PW54_OUT
check_refs iptables nat PREROUTING:PW54_DNS
check_refs iptables mangle PREROUTING:PW54_PRE
: > /tmp/proxy-wifi/attempted

# Install forwarding restrictions before interception. LAN interop is intentional.
v4_filter=$(cat <<RULES
-A PW54_FWD -i $bridge -o $main_bridge -s $subnet -d $main_subnet -j ACCEPT
-A PW54_FWD -i $main_bridge -o $bridge -s $main_subnet -d $subnet -j ACCEPT
-A PW54_FWD -i $bridge -j DROP
-A PW54_FWD -o $bridge -j DROP
-A PW54_IN -i $bridge -p udp --sport 68 --dport 67 -j ACCEPT
-A PW54_IN -i $bridge -s $subnet -m mark --mark $mark -j ACCEPT
-A PW54_IN -i $bridge -s $subnet -d $management_ip -p tcp -m multiport --dports $management_ports -j ACCEPT
-A PW54_IN -i $bridge -s $subnet -d 224.0.0.251/32 -p udp --dport 5353 -j ACCEPT
RULES
for protocol in tcp udp; do
    printf '%s\n' "-A PW54_IN -i $bridge -s $subnet -d $gateway -p $protocol --dport $dns_port -j ACCEPT" "-A PW54_IN ! -i lo -p $protocol --dport $dns_port -j DROP" "-A PW54_IN ! -i lo -p $protocol --dport $proxy_port -j DROP"
done
printf '%s\n' "-A PW54_IN -i $bridge -j DROP")
sync_table iptables filter "$v4_filter" INPUT:PW54_IN FORWARD:PW54_FWD
v6_filter=$(cat <<RULES
-A PW54_IN -i $bridge -j DROP
-A PW54_FWD -i $bridge -j DROP
-A PW54_FWD -o $bridge -j DROP
-A PW54_OUT -o $bridge -j DROP
-A PW54_IN ! -i lo -p udp --dport $dns_port -j DROP
-A PW54_IN ! -i lo -p tcp --dport $dns_port -j DROP
-A PW54_IN ! -i lo -p udp --dport $proxy_port -j DROP
-A PW54_IN ! -i lo -p tcp --dport $proxy_port -j DROP
RULES
)
sync_table ip6tables filter "$v6_filter" INPUT:PW54_IN FORWARD:PW54_FWD OUTPUT:PW54_OUT

# Preserve physical LAN ports; detach only this SDN's tagged Ethernet members.
for member in /sys/class/net/"$bridge"/brif/eth*."$vlan"; do
    [ -e "$member" ] || continue
    port=${member##*/}; old_members="/tmp/proxy-wifi/wired-$bridge"
    if ! grep -Fxq "$port" "$old_members" 2>/dev/null; then printf '%s\n' "$port" >>"$old_members"; fi
    brctl delif "$bridge" "$port"
done
[ -n "$existing_routes" ] || ip -4 route replace table "$table" local 0.0.0.0/0 dev lo
if [ "$old_interface" != "$bridge" ]; then
    [ -z "$old_interface" ] || ip -4 rule del pref "$priority" iif "$old_interface" fwmark "$mark" lookup "$table"
    ip -4 rule add pref "$priority" iif "$bridge" fwmark "$mark" lookup "$table"
fi

v4_dns=$(printf '%s\n' "-A PW54_DNS -i $bridge -d $main_subnet -m addrtype ! --dst-type LOCAL -j RETURN"
for protocol in udp tcp; do
    printf '%s\n' "-A PW54_DNS -i $bridge -s $subnet -p $protocol --dport 53 -j DNAT --to-destination $gateway:$dns_port"
done)
sync_table iptables nat "$v4_dns" PREROUTING:PW54_DNS
v4_pre=$(printf '%s\n' "-A PW54_PRE ! -i $bridge -j RETURN" "-A PW54_PRE ! -s $subnet -j RETURN" "-A PW54_PRE -p tcp --dport 53 -j RETURN" "-A PW54_PRE -p udp --dport 53 -j RETURN" "-A PW54_PRE -p udp --dport 67 -j RETURN" "-A PW54_PRE -m addrtype --dst-type LOCAL -j RETURN" "-A PW54_PRE -d $main_subnet -j RETURN"
for reserved in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 198.18.0.0/15 224.0.0.0/3; do
    printf '%s\n' "-A PW54_PRE -d $reserved -j RETURN"
done
for protocol in tcp udp; do
    printf '%s\n' "-A PW54_PRE -p $protocol -j TPROXY --on-ip $gateway --on-port $proxy_port --tproxy-mark $mark"
done)
# Avoid repeated module load on an already active installation.
iptables -t mangle -S PW54_PRE >/dev/null 2>&1 || modprobe xt_TPROXY
sync_table iptables mangle "$v4_pre" PREROUTING:PW54_PRE
