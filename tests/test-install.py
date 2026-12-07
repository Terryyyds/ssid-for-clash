#!/usr/bin/env python3
"""Isolated filesystem lifecycle fixtures. No real router or netfilter operations."""
import tempfile, pathlib, shutil, subprocess, os, re, hashlib
P=pathlib.Path(__file__).resolve().parents[1]
H=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
with tempfile.TemporaryDirectory() as td:
 root=pathlib.Path(td); pkg=root/'package'; shutil.copytree(P,pkg,ignore=shutil.ignore_patterns('.git','.gitignore','.DS_Store','__pycache__','docs')); mock=root/'bin';mock.mkdir()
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
nvram) case "$2" in productid) echo RT-BE86U;; rc_support) echo am_addons;; jffs2_scripts) echo 1;; esac;;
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
 # A bad UI version must not mutate filesystem.
 (cl/'clashUI.asp').write_text(ui+'x');(web/'user1.asp').write_text(ui+'x'); # tail changes allowed; prefix change is rejected
 (cl/'clashUI.asp').write_text('x'+ui);(web/'user1.asp').write_text('x'+ui)
 run('install.sh','--check',False); assert not (jffs/'addons/proxy-wifi').exists()
 (cl/'clashUI.asp').write_text(ui);(web/'user1.asp').write_text(ui)
 run('install.sh','--check'); assert not (jffs/'addons/proxy-wifi').exists()
 run('install.sh','--install'); addon=jffs/'addons/proxy-wifi';assert not (addon/'binding').exists();assert 'SSID for Clash' in menu.read_text();assert 'pw2BeforeSave' in (cl/'clashUI.asp').read_text();assert (cl/'clashUI.asp').read_text().endswith('// untouched tail\n');assert yaml.read_bytes()==orig_yaml
 assert all('# unrelated hook' in (sc/f).read_text() for f in ['services-start','firewall-start','service-event'])
 run('install.sh','--install'); assert menu.read_text().count('SSID for Clash')==1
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
