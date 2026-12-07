# Network discovery uses the Merlin SDN field layout checked during installation.
profile_rows() {
    nvram get sdn_rl | tr '<' '\n'
}

profile_identity() {
    local key="$1" id vid apg sub index
    case "$key" in ''|*[!0-9:]*) return 1 ;; esac
    IFS=: read -r id vid apg sub <<EOF
$key
EOF
    [ "$key" = "$id:$vid:$apg:$sub" ] || return 1
    index=$(profile_rows | awk -F'>' -v id="$id" -v apg="$apg" -v sn="$sub" '
        $1==id && $2!="DEFAULT" && $2!="LEGACY" && $2!="MAINBH" && $2!="MAINFH" && $4>0 && $5==sn && $5>0 && $6==apg && $6>0 {print $4; n++}
        END {if(n!=1) exit 1}') || return 1
    [ "$(nvram get vlan_rl | tr '<' '\n' | awk -F'>' -v i="$index" '$1==i {print $2}')" = "$vid" ]
}

active_network() {
    local key="$1" id vid apg sub row gateway_mask main_mask
    profile_identity "$key" || return 1
    IFS=: read -r id vid apg sub <<EOF
$key
EOF
    profile_rows | awk -F'>' -v id="$id" '$1==id && $3==1 && $7==0 {valid=1} END {exit !valid}' || return 1
    [ "$(nvram get "apg${apg}_enable")" = 1 ] || return 1

    row=$(nvram get subnet_rl | tr '<' '\n' | awk -F'>' -v i="$sub" '
        $1==i && $5==1 {print $2, $3, $4; n++} END {if(n!=1) exit 1}') || return 1
    read -r bridge gateway gateway_mask <<EOF
$row
EOF
    main_bridge=$(nvram get lan_ifname)
    management_ip=$(nvram get lan_ipaddr)
    main_mask=$(nvram get lan_netmask)
    printf '%s\n' "$bridge" "$main_bridge" | awk '/^br[0-9]+$/ {n++} END {exit n!=2}' || return 1
    [ "$bridge" != "$main_bridge" ] || return 1
    [ -d "/sys/class/net/$bridge/bridge" ] && [ -d "/sys/class/net/$main_bridge/bridge" ] || return 1
    subnet=$(connected_subnet "$bridge" "$gateway" "$gateway_mask") || return 1
    main_subnet=$(connected_subnet "$main_bridge" "$management_ip" "$main_mask") || return 1
    awk -v a="$subnet" -v b="$main_subnet" '
        function start(c,p,x) {split(c,p,/[.\/]/); x=((p[1]*256+p[2])*256+p[3])*256+p[4]; return x}
        function size(c,p) {split(c,p,"/"); return 2^(32-p[2])}
        BEGIN {x=start(a); y=start(b); exit !(x+size(a)<=y || y+size(b)<=x)}' || return 1
    vlan=$vid
    ssid=$(nvram get "apg${apg}_ssid")
    [ -n "$ssid" ]
}

connected_subnet() {
    local dev="$1" addr="$2" mask="$3" cidr
    cidr=$(awk -v ip="$addr" -v mask="$mask" '
        function ipnum(str, a,i,n) {
            if(split(str,a,".")!=4) exit 1
            for(i=1;i<=4;i++){if(a[i]!~/^[0-9]+$/ || a[i]>255) exit 1; n=n*256+a[i]} return n
        }
        BEGIN {
            addr=ipnum(ip); m=ipnum(mask); block=4294967296-m
            for (prefix=0;prefix<=32 && 2^(32-prefix)!=block;prefix++) {}
            if (prefix<8 || prefix>30) exit 1
            net=int(addr/block)*block
            if(addr==net || addr==net+block-1) exit 1
            printf "%d.%d.%d.%d/%d\n", int(net/16777216)%256, int(net/65536)%256,
                int(net/256)%256, net%256, prefix
        }') || return 1
    ip -4 addr show dev "$dev" | awk -v spec="$addr/${cidr#*/}" '$1=="inet" && $2==spec {found=1} END{exit !found}' || return 1
    ip -4 route show dev "$dev" | awk -v prefix="$cidr" '$1==prefix {found=1} END{exit !found}' || return 1
    printf '%s\n' "$cidr"
}

network_choices() {
    local query="$1" profile vid apg sub vlan_idx key
    [ "$query" = all ] || return 1
    profile_rows | awk -F'>' '$1~/^[0-9]+$/ && $4>0 && $5>0 && $6>0 {print $1,$4,$5,$6}' |
    while read -r profile vlan_idx sub apg; do
        vid=$(nvram get vlan_rl | tr '<' '\n' | awk -F'>' -v i="$vlan_idx" '$1==i {print $2}')
        key="$profile:$vid:$apg:$sub"
        if active_network "$key"; then
            jq -cn --arg key "$key" --arg ssid "$ssid" --arg bridge "$bridge" --arg subnet "$subnet" --arg vlan "$vlan" \
                '{key:$key,ssid:$ssid,bridge:$bridge,subnet:$subnet,vlan:$vlan}'
        fi
    done | jq -cs '.'
}
