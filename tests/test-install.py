#!/usr/bin/env python3
"""Isolated filesystem lifecycle fixtures. No real router or netfilter operations."""
import tempfile, pathlib, shutil, subprocess, os, re, hashlib
P=pathlib.Path(__file__).resolve().parents[1]
H=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
with tempfile.TemporaryDirectory() as td:
 root=pathlib.Path(td); pkg=root/'package'; shutil.copytree(P,pkg,ignore=shutil.ignore_patterns('.git','.gitignore','.DS_Store','__pycache__')); mock=root/'bin';mock.mkdir()
 # Substitute absolute router paths in a test copy only.
 mapping={x:str(root)+x for x in ['/jffs','/www','/tmp/proxy-wifi','/tmp/clash_for_merlin-storage','/usr/sbin/helper.sh']}
 def rewrite(s):
  return re.sub('|'.join(re.escape(x) for x in sorted(mapping,key=len,reverse=True)),lambda m:mapping[m.group()],s).replace('PATH=/sbin:/bin:/usr/sbin:/usr/bin','PATH='+str(mock)+':/sbin:/bin:/usr/sbin:/usr/bin')
 for f in [pkg/'install.sh',pkg/'uninstall.sh',*list((pkg/'files').glob('*.sh'))]:f.write_text(rewrite(f.read_text()))
 jffs=root/'jffs'; web=root/'www/user'; cl=jffs/'addons/clash_for_merlin/storage-manager'; cs=root/'tmp/clash_for_merlin-storage'; sc=jffs/'scripts'; menu=root/'www/require/modules/menuTree.js'; helper=root/'usr/sbin/helper.sh'
 for d in [web,cl,cs,sc,menu.parent,helper.parent,jffs/'configs']:d.mkdir(parents=True,exist_ok=True)
 (cl/'lib.sh').write_text('# fixture\n'); (cl/'service.sh').write_text('# fixture\n'); (cl.parent/'storage-install.conf').write_text('page=user1.asp\n'); (cl.parent/'config').mkdir(); yaml=cl.parent/'config/config.yaml'; yaml.write_text('dns:\n  enable: false\n# sentinel\n'); orig_yaml=yaml.read_bytes()
 lines=['// fixture']*370; lines[20]='        async function applySettings() {'; lines[25]='                await saveClashConfig(nextConfig, nextSettings);'; lines[30]='                    await fetchClashConfig();'; ui='\n'.join(lines)+'\n// untouched tail\n'; (cl/'clashUI.asp').write_text(ui); (web/'user1.asp').write_text(ui)
 h=hashlib.sha256(('\n'.join(lines)+'\n').encode()).hexdigest(); f=pkg/'install.sh'; f.write_text(f.read_text().replace('0fe132b65d497550a634c3f34c52f7020f8ec537df138e8c3bc137d68b6e3b28',h))
 menu_data='{url: "Tools_OtherSettings.asp", tabName: "Tools"},\n{url: "user1.asp", tabName: "Clash"},\n'; (cs/'menuTree.js').write_text(menu_data); os.link(cs/'menuTree.js',menu)
 helper.write_text('am_get_webui_page() { am_webui_page=user2.asp; }\n')
 for name in ['services-start','firewall-start','service-event']:(sc/name).write_text('#!/bin/sh\n# unrelated hook\nexit 0\n')
 code='''#!/bin/sh
case "${0##*/}" in
nvram)
 [ "${MOCK_NVRAM_READ_FAIL-}" != "$2" ] || exit 1
 case "$2" in
 productid) printf '%s\\n' "${MOCK_PRODUCT_ID-RT-BE86U}";;
 rc_support) printf '%s\\n' "${MOCK_RC_SUPPORT-am_addons mtlancfg}";;
 jffs2_scripts) echo 1;;
 sdn_rl) printf '%s\\n' "${MOCK_SDN_RL-}";;
 vlan_rl) printf '%s\\n' "${MOCK_VLAN_RL-}";;
 subnet_rl) printf '%s\\n' "${MOCK_SUBNET_RL-}";;
 esac;;
cru) case "$1" in l) cat "$MOCK_CRON" 2>/dev/null || :;; a) printf '%s #%s#\\n' "$3" "$2" >"$MOCK_CRON";; d) rm -f "$MOCK_CRON";; esac;;
*) exit 0;;
esac
'''; m=mock/'mock'; m.write_text(code);m.chmod(0o755)
 for name in ['nvram','cru','iptables','ip6tables','iptables-save','ip6tables-save','iptables-restore','ip6tables-restore','ip','brctl','modprobe','service','logger','netstat','pidof']:(mock/name).symlink_to(m)
 env={**os.environ,'PATH':str(mock)+':'+os.environ['PATH'],'MOCK_CRON':str(root/'cron')}
 def manifest():
  (pkg/'SHA256SUMS').write_text(''.join(f'{H(f)}  {f.relative_to(pkg)}\n' for f in sorted(pkg.rglob('*')) if f.is_file() and f.name!='SHA256SUMS'))
 manifest()
 def run(script,mode,ok=True):
  r=subprocess.run(['busybox','ash',str(pkg/script),mode],env=env,text=True,capture_output=True); assert (r.returncode==0)==ok,(r.stdout,r.stderr);print(r.stdout.strip() or r.stderr.strip());return r
 # Capability checks accept a different model and empty (not-yet-configured) SDN tables.
 def preflight(changes,ok=True,message=None):
  previous=env.copy();env.update(changes)
  try:
   r=run('install.sh','--check',ok)
   if message: assert message in r.stderr,(r.stdout,r.stderr)
   assert not (jffs/'addons/proxy-wifi').exists()
   assert menu.read_text()==menu_data and yaml.read_bytes()==orig_yaml
  finally:
   env.clear();env.update(previous)
 asset=pkg/'docs/assets/network-topology.svg'
 asset_bytes=asset.read_bytes()
 asset.write_bytes(asset_bytes+b'corrupted')
 preflight({},False,'Package integrity: docs/assets/network-topology.svg')
 asset.write_bytes(asset_bytes)
 preflight({'MOCK_PRODUCT_ID':'COMPATIBLE-TEST-MODEL'})
 preflight({'MOCK_RC_SUPPORT':'mtlancfg'},False,'Merlin Addons API unavailable')
 preflight({'MOCK_RC_SUPPORT':'am_addons'},False,'Guest Network Pro / SDN support')
 tables={'MOCK_SDN_RL':'<0>DEFAULT>1>0>0>0>0<3>Proxy>1>2>1>2>0',
         'MOCK_VLAN_RL':'<0>1<2>52',
         'MOCK_SUBNET_RL':'<0>br0>192.168.50.1>255.255.255.0>1<1>br54>192.168.52.1>255.255.255.0>1'}
 preflight({'MOCK_PRODUCT_ID':'COMPATIBLE-TEST-MODEL',**tables})
 # Other SDN profiles may reference a VPN client index above 1.
 # Only the selected binding must use vpnc_idx=0; installation preserves other profiles.
 for vpnc in (2,3):
  preflight({**tables,'MOCK_SDN_RL':tables['MOCK_SDN_RL']+f'<4>VPN>1>3>2>3>{vpnc}',
             'MOCK_VLAN_RL':tables['MOCK_VLAN_RL']+'<3>53',
             'MOCK_SUBNET_RL':tables['MOCK_SUBNET_RL']+'<2>br55>192.168.53.1>255.255.255.0>1'})
 for key,bad,table in [('MOCK_SDN_RL','<3>Proxy>1>changed>1>2>0','sdn_rl'),
                       ('MOCK_VLAN_RL','<2>changed','vlan_rl'),
                       ('MOCK_SUBNET_RL','<1>changed>192.168.52.1>255.255.255.0>1','subnet_rl')]:
  preflight({**tables,key:bad},False,'Unsupported SDN field layout: '+table)
 preflight({'MOCK_NVRAM_READ_FAIL':'sdn_rl'},False,'Cannot read SDN table: sdn_rl')
 print('PASS capability-based model-independent preflight, empty tables, valid SDN fields, unsupported features/layout/read refusal')
 # A bad UI version must not mutate filesystem.
 (cl/'clashUI.asp').write_text(ui+'x');(web/'user1.asp').write_text(ui+'x'); # tail changes allowed; prefix change is rejected
 (cl/'clashUI.asp').write_text('x'+ui);(web/'user1.asp').write_text('x'+ui)
 run('install.sh','--check',False); assert not (jffs/'addons/proxy-wifi').exists()
 (cl/'clashUI.asp').write_text(ui);(web/'user1.asp').write_text(ui)
 run('install.sh','--check'); assert not (jffs/'addons/proxy-wifi').exists()
 run('install.sh','--install'); addon=jffs/'addons/proxy-wifi';assert not (addon/'binding').exists();assert 'SSID for Clash (Merlin)' in menu.read_text();assert 'pw2BeforeSave' in (cl/'clashUI.asp').read_text();assert (cl/'clashUI.asp').read_text().endswith('// untouched tail\n');assert yaml.read_bytes()==orig_yaml
 assert all('# unrelated hook' in (sc/f).read_text() for f in ['services-start','firewall-start','service-event'])
 run('install.sh','--install'); assert menu.read_text().count('SSID for Clash (Merlin)')==1
 # Uninstall refuses active binding, and retains unrelated hook edits.
 (addon/'binding').write_text('3:52:2:1\n');run('uninstall.sh','--check',False);(addon/'binding').unlink()
 with (sc/'services-start').open('a') as f:f.write('# added after install\n')
 run('uninstall.sh','--check');run('uninstall.sh','--uninstall'); assert not addon.exists();assert not (web/'user2.asp').exists(); assert (cl/'clashUI.asp').read_text()==ui;assert menu.read_text()==menu_data;assert '# added after install' in (sc/'services-start').read_text();assert yaml.read_bytes()==orig_yaml
 # Fresh install can be repeated after removal.
 run('install.sh','--check');run('install.sh','--install');run('uninstall.sh','--uninstall')
 # A simulated failure at cron registration must restore originals.
 original=m.read_text();m.write_text(original.replace('a) printf','a) exit 1; printf'))
 run('install.sh','--install',False);assert not addon.exists();assert (cl/'clashUI.asp').read_text()==ui;assert menu.read_text()==menu_data;assert yaml.read_bytes()==orig_yaml
 print('PASS isolated fresh check/install/idempotence/uninstall/reinstall/failed-install rollback, binding refusal, hook preservation, no YAML writes')
