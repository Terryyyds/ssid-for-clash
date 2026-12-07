#!/bin/sh
case "${2:-}" in
    sdn|sdn_del|wireless|net_and_phy)
        /jffs/addons/proxy-wifi/control.sh observe
        exit 0 ;;
    proxywifi) ;;
    *) exit 0 ;;
esac
case "${1:-}" in start|restart) ;; *) exit 0 ;; esac
. /usr/sbin/helper.sh
request=$(am_settings_get proxy_wifi_request)
case "$request" in '',*|*,*,*|*','|'') exit 0 ;; esac
key=${request%,*}
request_id=${request##*,}
[ "$key" != "$request_id" ] || exit 0
case "$request_id" in ''|*[!0-9]*) exit 0 ;; esac
[ "${#request_id}" -le 16 ] || exit 0
case "$key" in
    unbind|probe) /jffs/addons/proxy-wifi/control.sh "$key" "$request_id" ;;
    ''|*[!0-9:]*) exit 0 ;;
    *) /jffs/addons/proxy-wifi/control.sh bind "$key" "$request_id" ;;
esac
