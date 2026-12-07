#!/usr/bin/env python3
"""Non-privileged fixtures; never use real iptables, ip, or router paths."""
from pathlib import Path
import os, subprocess, tempfile, json, textwrap, shutil, sys
P=Path(__file__).resolve().parents[1]
ash=['busybox','ash'] if shutil.which('busybox') else ['sh']
def run(args,**kw):
    return subprocess.run(args, text=True, capture_output=True, **kw)
def ok(r):
    assert r.returncode==0,(r.args,r.stdout,r.stderr)
for f in [P/'upgrade.sh',*sorted((P/'files').glob('*.sh'))]: ok(run(ash+['-n',str(f)]))
print('PASS shell syntax')
if shutil.which('node'):
    ok(run(['node','--check',str(P/'files/clash-ui-guard.js')]))
    with tempfile.TemporaryDirectory() as td:
        f=Path(td)/'page.js'; f.write_text((P/'files/page.asp').read_text().split('<script>')[-1].split('</script>')[0].replace('<% get_custom_settings(); %>','{}'))
        ok(run(['node','--check',str(f)]))
        f.write_text((P/'files/clash-ui-guard.js').read_text()+'''\nconst assert=require('assert'); const state={version:'2.0',key:'1:52:1:1',gateway:'192.168.52.1',networks:[],timestamp:Date.now()/1000};
const cfg={'tproxy-port':17890,'allow-lan':true,'bind-address':'0.0.0.0',mode:'rule',dns:{enable:true,'enhanced-mode':'redir-host',listen:'192.168.52.1:1053'}};
pw2Validate(cfg,state); assert.throws(()=>pw2Validate({...cfg,dns:{enable:false}},state)); assert.throws(()=>pw2Validate({...cfg,'tproxy-port':0},state));
assert.throws(()=>pw2Validate({...cfg,dns:{...cfg.dns,listen:'127.0.0.1:1053'}},state)); assert.throws(()=>pw2Validate({...cfg,dns:{...cfg.dns,'enhanced-mode':'fake-ip'}},state));
assert.throws(()=>pw2Validate(cfg,{...state,timestamp:Date.now()/1000-300})); assert(pw2Equal({a:1,b:2},{b:2,a:1})); assert(!pw2Equal({a:1},{a:2}));
pw2Validate({...cfg,dns:{...cfg.dns,listen:'0.0.0.0:1053'}},state); pw2Validate({}, {...state,key:''});
''');ok(run(['node',str(f)]))
    print('PASS UI syntax; configuration guard: valid, disabled DNS, wrong TProxy, loopback DNS, fake-IP, stale status, wildcard, unbound, equality')
# Use actual recorded socket layout; check wrong PID, address, and protocol independently.
health=P/'files/health.sh'
cmd=f''' . "{health}"; gateway=192.168.52.1; pids=6833
sockets='tcp 0 0 :::17890 :::* LISTEN 6833/clash
udp 0 0 :::17890 :::* 6833/clash
tcp 0 0 192.168.52.1:1053 0.0.0.0:* LISTEN 6833/clash
udp 0 0 127.0.0.1:1053 0.0.0.0:* 6833/clash
udp 0 0 192.168.52.1:1053 0.0.0.0:* 999/other'
socket_ok tcp "$gateway" 17890 && socket_ok udp "$gateway" 17890 && socket_ok tcp "$gateway" 1053 && ! socket_ok udp "$gateway" 1053
'''
ok(run(ash+['-c',cmd]))
base={'tproxy-port':17890,'allow-lan':True,'bind-address':'0.0.0.0','mode':'rule','dns':{'enable':True,'listen':'192.168.52.1:1053','enhanced-mode':'redir-host'}}
for desc,cfg,valid in [('valid',base,True),('missing DNS',{**base,'dns':{'enable':False}},False),('wrong gateway',{**base,'dns':{**base['dns'],'listen':'127.0.0.1:1053'}},False),('wrong port',{**base,'tproxy-port':0},False),('fake IP',{**base,'dns':{**base['dns'],'enhanced-mode':'fake-ip'}},False)]:
    r=run(ash+['-c',f'. "{health}"; gateway=192.168.52.1; config_compatible'],input=json.dumps(cfg));assert (r.returncode==0)==valid,desc
print('PASS listener matching and config contract fixtures')
# Exercise the real menu registration function against temporary files only.
# Existing installs may still have either historical display name.
with tempfile.TemporaryDirectory() as td:
    tmp=Path(td); addon=tmp/'addon'; state=tmp/'state'; web=tmp/'web'; clash=tmp/'clash'
    for directory in (addon,state,web,clash): directory.mkdir()
    (addon/'page-id').write_text('user7.asp\n'); (addon/'page.asp').write_text('fixture page\n')
    menu=clash/'menuTree.js'
    control=(P/'files/control.sh').read_text()
    register=control.split('register_page() {',1)[1].split('\nclash_page_id() {',1)[0]
    register='register_page() {'+register.replace('/tmp/clash_for_merlin-storage',str(clash))+'\nregister_page\n'
    env={**os.environ,'base':str(addon),'state':str(state),'web':str(web),'menu':str(menu),'clash_menu':str(menu)}
    anchor='{url: "Tools_OtherSettings.asp", tabName: "Other"},\n'
    unrelated='{url: "user8.asp", tabName: "Unrelated addon"},\n'
    current='{url: "user7.asp", tabName: "SSID for Clash (Merlin)"},\n'
    for title in ('Proxy Wi-Fi','SSID for Clash','SSID for Clash (Merlin)'):
        menu.write_text(anchor+'{url: "user7.asp", tabName: "'+title+'"},\n'+unrelated)
        ok(run(ash+['-eu','-c',register],env=env)); assert menu.read_text()==anchor+current+unrelated,title
        ok(run(ash+['-eu','-c',register],env=env)); assert menu.read_text()==anchor+current+unrelated,title
    menu.write_text(anchor+unrelated)
    ok(run(ash+['-eu','-c',register],env=env)); assert menu.read_text()==anchor+current+unrelated
    for invalid in (anchor+current+current+unrelated,anchor+'{url: "user7.asp", tabName: "Foreign addon"},\n'+unrelated):
        menu.write_text(invalid)
        assert run(ash+['-eu','-c',register],env=env).returncode!=0
        assert menu.read_text()==invalid
    # Run the exact owned-entry filters used by uninstall and legacy rollback.
    uninstall=(P/'uninstall.sh').read_text().split("awk -v p=\"$page\" '",1)[1].split("' \"$menu\"",1)[0]
    rollback=(P/'upgrade.sh').read_text().split("awk -v p=\"$proxy_page\" '",1)[1].split("' \"$menu\"",1)[0]
    for title in ('Proxy Wi-Fi','SSID for Clash','SSID for Clash (Merlin)'):
        old='{url: "user7.asp", tabName: "'+title+'"},\n'
        r=run(['awk','-v','p=user7.asp',uninstall],input=anchor+old+unrelated);ok(r);assert r.stdout==anchor+unrelated
        r=run(['awk','-v','p=user7.asp',rollback],input=anchor+old+unrelated);ok(r)
        assert r.stdout==anchor+'{url: "user7.asp", tabName: "Proxy Wi-Fi"},\n'+unrelated
print('PASS menu rename: both legacy titles, fresh registration, idempotence, foreign/duplicate refusal, uninstall and rollback')
if '--quick' in sys.argv:
    print('Quick offline fixtures passed (full firewall mock not run).')
    sys.exit(0)
MOCK=r'''#!/bin/sh
set -eu
root=$PW2_MOCK
cmd=${0##*/}
case "$cmd" in logger|modprobe|brctl) exit 0;; esac
if [ "$cmd" = ip ]; then
    case "$1 $2 $3" in
        '-4 rule show') cat "$root/rules" ;;
        '-4 route show') cat "$root/route" ;;
        '-4 route replace') printf 'local default dev lo scope host\n' >"$root/route" ;;
        '-4 rule add') while [ "$1" != iif ]; do shift; done; printf '19: from all fwmark 0x40000000/0x40000000 iif %s lookup 154\n' "$2" >>"$root/rules" ;;
        '-4 rule del') awk '!/^19:/' "$root/rules" >"$root/rules.new"; mv "$root/rules.new" "$root/rules" ;;
        *) exit 2 ;;
    esac
    exit 0
fi
case "$cmd" in *-restore)
    IFS= read -r header
    tab=${header#\*}; family=${cmd%-restore}; target="$root/$family.$tab"
    [ -f "$target" ] || : >"$target"
    awk '
        FILENAME!="-" {a[++n]=$0;next}
        /^:/ {c=substr($1,2); found=0; for(i=1;i<=n;i++){if(a[i]=="-N " c)found=1; if(index(a[i],"-A " c " ")==1)a[i]=""} if(!found)a[++n]="-N " c;next}
        /^-D / {r="-A " substr($0,4);for(i=1;i<=n;i++)if(a[i]==r){a[i]="";break};next}
        /^-I / {r="-A " $2; for(i=4;i<=NF;i++)r=r " " $i;for(j=1;j<=n;j++)if(index(a[j],"-A " $2 " ")==1)break;for(i=n;i>=j;i--)a[i+1]=a[i];a[j]=r;n++;next}
        /^-A / {a[++n]=$0;next}
        END{for(i=1;i<=n;i++)if(a[i]!="")print a[i]}' "$target" - >"$target.new"
    mv "$target.new" "$target"
    read -r writes <"$root/writes"; printf '%s\n' "$((writes+1))" >"$root/writes"
    exit 0;;
esac
if [ "$1" = -t ] && [ "$3" = -S ]; then
    target="$root/$cmd.$2"
    if [ "$#" = 4 ]; then
        [ -f "$target" ] && grep -Fxq -- "-N $4" "$target" || exit 1
        awk -v c="$4" '$2==c' "$target"
    elif [ -f "$target" ]; then cat "$target"; fi
    exit 0
fi
exit 2
'''
with tempfile.TemporaryDirectory() as td:
    tmp=Path(td); bin=tmp/'bin';bin.mkdir(); st=tmp/'state'; st.mkdir(); mock=bin/'mock';mock.write_text(MOCK);mock.chmod(0o755)
    for name in ['ip','iptables','ip6tables','iptables-restore','ip6tables-restore','logger','modprobe','brctl']:(bin/name).symlink_to(mock)
    state={'rules':['0: from all lookup local','32766: from all lookup main'],'route':'','tables':{'iptables:filter':['-A INPUT -j ACCEPT']},'writes':0}
    script=tmp/'firewall.sh'; script.write_text((P/'files/firewall.sh').read_text().replace('/tmp/proxy-wifi',str(tmp)))
    env={**os.environ,'PATH':str(bin)+':'+os.environ['PATH'],'PW2_MOCK':str(st),'bridge':'br54','subnet':'192.168.52.0/24','main_bridge':'br0','main_subnet':'192.168.50.0/24','management_ip':'192.168.50.1','management_ports':'80,8443,9090','gateway':'192.168.52.1','mark':'0x40000000/0x40000000','table':'154','priority':'19','proxy_port':'17890','dns_port':'1053','vlan':'52'}
    # All network commands above are fake; no host network operations can execute.
    def fw():return run(ash+[str(script)],env=env,timeout=45)
    def get():
        return {'rules':(st/'rules').read_text().splitlines(),'route':(st/'route').read_text().strip(),'writes':int((st/'writes').read_text()),'tables':{f.name.replace('.',':',1):f.read_text().splitlines() for f in st.glob('ip*.*') if not f.name.endswith('.new')}}
    def put(d):
        (st/'rules').write_text('\n'.join(d['rules'])+'\n');(st/'route').write_text(d['route']+'\n');(st/'writes').write_text(str(d['writes'])+'\n')
        for k,v in d['tables'].items():(st/k.replace(':','.',1)).write_text('\n'.join(v)+'\n')
    put(state)
    ok(fw());d=get(); assert d['writes']==4;assert '-A INPUT -j ACCEPT' in d['tables']['iptables:filter'];assert len([r for r in d['tables']['iptables:mangle'] if 'TPROXY' in r])==2
    ok(fw());assert get()['writes']==4
    # Match actual iptables -S presentation: implicit protocol module and host /32.
    d=get();k='iptables:filter';d['tables'][k]=[r.replace('-d 192.168.50.1 ','-d 192.168.50.1/32 ').replace('-p tcp --dport','-p tcp -m tcp --dport').replace('-p udp --dport','-p udp -m udp --dport') for r in d['tables'][k]];put(d);ok(fw());assert get()['writes']==4
    d=get();k='iptables:nat';d['tables'][k]=[r for r in d['tables'][k] if not ('PW54_DNS' in r and '-p tcp' in r)];put(d);ok(fw());assert get()['writes']==5
    d=get();k='iptables:mangle';d['tables'][k].append('-A PREROUTING -j PW54_PRE');put(d);ok(fw());assert get()['writes']==6;assert get()['tables'][k].count('-A PREROUTING -j PW54_PRE')==1
    d=get();d['tables'][k].append('-A FOREIGN -j PW54_PRE');put(d);assert fw().returncode!=0;assert get()['writes']==6
    d=get();d['tables'][k].remove('-A FOREIGN -j PW54_PRE');d['rules']=[r for r in d['rules'] if not r.startswith('19:')]+['19: from all lookup 7'];put(d);assert fw().returncode!=0;assert get()['writes']==6
    print('PASS mocked firewall: install, idempotency, canonical output, TCP DNS rule recovery, duplicate jump recovery, foreign reference and routing collision refusal, unrelated rule preserved')
print('All offline fixtures passed. No actual firewall or router was accessed.')
