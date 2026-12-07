#!/bin/sh
case "${1:-}" in
    boot|firewall)
        [ -x /jffs/scripts/proxy-wifi ] || exit 0
        if ! cru l | grep -Fq '#ProxyWifiReconcile#'; then
            cru a ProxyWifiReconcile '* * * * * /jffs/scripts/proxy-wifi >/dev/null 2>&1' || exit 1
        fi
        /jffs/scripts/proxy-wifi || logger -t proxy-wifi 'Reconcile failed; scheduled retry.'
        ;;
    *) exit 2 ;;
esac
