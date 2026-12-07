#!/usr/bin/env python3
"""Exercise real health.sh with mocked API outcomes and socket snapshot."""
from pathlib import Path
import tempfile, subprocess, json, os
P=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as td:
 t=Path(td); lib=t/'lib.sh'; lib.write_text('CONTROL_DIR="${MERLIN_ROOT}/fake"\nload_connection(){ SECRET=fixture; }\n')
 health=t/'health.sh'; health.write_text((P/'files/health.sh').read_text().replace('/jffs/addons/clash_for_merlin/storage-manager/lib.sh',str(lib)))
 cfg={'tproxy-port':17890,'allow-lan':True,'bind-address':'0.0.0.0','mode':'rule','dns':{'enable':True,'enhanced-mode':'redir-host','listen':'192.168.52.1:1053'},'rules':['MATCH,fixture'],'proxy-groups':[{'name':'fixture'}]}
 (t/'config').write_text(json.dumps(cfg))
 shell=r'''set -eu
unset MERLIN_ROOT
export MERLIN_ROOT="${MERLIN_ROOT:-}"
. "$FIX/health.sh"
gateway=192.168.52.1
pidof(){ printf '123\n'; }
netstat(){ printf '%s\n' 'tcp 0 0 :::17890 :::* LISTEN 123/clash' 'udp 0 0 :::17890 :::* 123/clash' 'tcp 0 0 192.168.52.1:1053 0.0.0.0:* LISTEN 123/clash' 'udp 0 0 192.168.52.1:1053 0.0.0.0:* 123/clash'; }
type(){ if [ "$1" = dig ]; then return 1; fi; builtin type "$@"; }
clash_api(){
 case "$1" in
 yml/json) cat "$FIX/config"; return 0;;
 dns/query*baidu*) key=domestic;;
 dns/query*google*) key=foreign;;
 proxies/*) key=proxy; case "$1" in *timeout=1500*) ;; *) return 3;; esac;;
 *) return 1;;
 esac
 n=$(cat "$FIX/$key" 2>/dev/null || printf 0); n=$((n+1)); echo "$n" >"$FIX/$key"
 case "$MODE:$key:$n" in retry:domestic:1|retry:proxy:1|fail:domestic:*|fail:proxy:*) return 1;; esac
 if [ "$key" = proxy ]; then printf '{"delay":467}\n'; else printf '{"Answer":[{"type":1}]}\n'; fi
}
check_health "$ACTION"
printf '%s\n%s\n' "$health_status" "$health_json"
'''
 for mode,action,expected,counts in [('ok','probe','ready',(1,1,1)),('retry','probe','ready',(2,1,2)),('fail','probe','probe_error',(2,0,2)),('ok','reconcile','ready',(0,0,0))]:
  for k in ['domestic','foreign','proxy']:(t/k).unlink(missing_ok=True)
  r=subprocess.run(['busybox','ash','-c',shell],env={**os.environ,'FIX':str(t),'MODE':mode,'ACTION':action},text=True,capture_output=True); assert r.returncode==0,r.stderr
  status,health_json=r.stdout.splitlines(); h=json.loads(health_json); assert status==expected,(mode,h); assert tuple(int((t/k).read_text()) if (t/k).exists() else 0 for k in ['domestic','foreign','proxy'])==counts,(mode,counts)
  if mode in ['ok','retry'] and action=='probe':assert h['dnsProbe']=='resolver_ok' and h['proxyProbe']=='group_ok'
 print('PASS strict-mode integration, independent DNS/ proxy retry, first-success exit, two-attempt cap, no active probes on reconcile (mock API)')
