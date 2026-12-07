<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>SSID for Clash (Merlin)</title>
<link rel="stylesheet" href="/index_style.css">
<link rel="stylesheet" href="/form_style.css">
<script src="/jquery.js"></script>
<script src="/state.js"></script>
<script src="/general.js"></script>
<style>
#proxy-shell{width:min(680px,calc(100vw - 42px));padding:24px;color:#f2f5f6}
#proxy-shell h1{margin:0 0 17px;font-size:24px}
#proxy-shell label{display:block;margin:0 0 8px;font-size:14px}
#proxy-shell select{background:#182127;color:#fff;border:1px solid #6c818d;padding:9px;max-width:100%;width:380px}
#proxy-shell button{padding:9px 16px;margin:8px 8px 0 0}
#proxy-shell section{margin:19px 0;padding:16px;background:#263238;border:1px solid #42545e}
#proxy-shell p{line-height:1.6;margin:6px 0}
#proxy-shell a{color:#a8dfff}
#proxy-shell h2{margin:0 0 12px;font-size:18px}
#proxy-shell .section-info{margin-top:12px;padding-top:10px;border-top:1px solid #42545e}
#proxy-shell .muted{color:#c4d0d5;font-size:13px}
#proxy-shell a[aria-disabled="true"]{color:#a0adb3;cursor:default}
#proxy-status{min-height:24px}
</style>
</head>
<body class="bg">
<div id="TopBanner"></div>
<div id="Loading" class="popup_bg"></div>
<table class="content" align="center" cellpadding="0" cellspacing="0"><tr>
<td valign="top" width="202"><div id="mainMenu"></div><div id="subMenu"></div></td>
<td valign="top">
<div id="tabMenu" class="submenuBlock"></div>
<main id="proxy-shell">
<h1>SSID for Clash (Merlin)</h1>
<p>将独立 Wi-Fi 绑定至 Clash，统一管理代理转发与运行状态。</p>
<form id="binding-form" action="/start_apply.htm" method="post" target="proxy-apply">
<input type="hidden" name="action_mode" value="apply">
<input type="hidden" name="action_script" value="restart_proxywifi">
<input type="hidden" name="action_wait" value="3">
<input type="hidden" name="current_page">
<input type="hidden" name="next_page">
<input type="hidden" name="amng_custom">
<section aria-label="基础绑定">
<h2>基础绑定</h2>
<label for="network">代理 Wi-Fi</label>
<select id="network" required></select>
<div><button type="submit" id="apply" disabled>应用绑定</button>
<button type="button" id="refresh">刷新状态</button>
<button type="button" id="unbind" disabled>解除绑定</button></div>
<div class="section-info">
<p id="current-binding">当前绑定：读取中…</p>
<p id="proxy-status" role="status">当前状态：读取中…</p>
<p id="last-result">最近操作：暂无</p>
<p class="muted">切换网段前，请核对 DNS 1053 监听地址。</p>
</div>
</section>
</form>
<section aria-label="健康检测">
<h2>健康检测</h2>
<div><button type="button" id="probe" disabled>完整健康检测</button></div>
<p id="probe-status" role="status"></p>
<p id="last-probe">最近检测：暂无</p>
<table id="health-details" class="FormTable" style="width:100%"></table>
<p class="muted">检测范围：Mihomo 进程、端口、配置、DNS 解析及代理组连通性。主动检测按需执行。</p>
<p class="muted">安全检查：7890 / 9090 访问控制。</p>
</section>
<p><a href="/SDN.asp">梅林网络设置</a>　<a id="clash-link" aria-disabled="true">Clash</a>　<a id="dashboard" href="http://192.168.50.1:9090/ui/">MetaCubeXD</a></p>
</main>
</td></tr></table>
<div id="footer"></div>
<iframe title="应用设置" name="proxy-apply" hidden></iframe>
<script>
let addonSettings = <% get_custom_settings(); %>;
const byId = (name) => document.getElementById(name);
const form = byId('binding-form');
const selector = byId('network');
const statusLabel = byId('proxy-status');
const bound = byId('current-binding');
const page = location.pathname.split('/').pop();
let pending = '';
let currentKey = '';
const healthLabels = {
    core:'Mihomo 进程', tproxyTCP:'TProxy TCP 17890', tproxyUDP:'TProxy UDP 17890',
    dnsTCP:'DNS TCP 1053', dnsUDP:'DNS UDP 1053', config:'配置兼容性',
    dnsProbe:'DNS 主动检测', proxyProbe:'MATCH 代理组检测', mixedScope:'Mixed Port 7890 监听范围', apiAuth:'管理 API 密钥设置'
};
const labels = {true:'就绪',false:'未就绪',ok:'匹配',mismatch:'不匹配',unknown:'未确认',
    untested:'未检测',socket_ok:'DNS 端口检测通过（UDP/TCP）',
    resolver_ok:'内部 DNS 解析通过',failed:'失败',unsupported_or_failed:'DNS 检测失败',
    wildcard:'通配监听；核查访问控制',loopback:'回环监听',configured:'已设置',empty:'未设置；建议配置密钥',
    group_ok:'代理组测速通过',failed_or_timeout:'失败或超时',not_applicable:'无 MATCH 代理组'};
const stateLabels = {ready:'已就绪',applied:'规则已应用',stopped:'TProxy 未就绪',dns_error:'DNS 未就绪',
    config_error:'配置待核对',probe_error:'主动检测异常',unbound:'未绑定',waiting:'等待网络启动',
    rebind:'待重新绑定',invalid:'应用失败',rollback_error:'恢复异常'};
function statusText(state) { return stateLabels[state.status] || state.message || '未确认'; }
function receiptText(receipt) {
    if (!receipt || !receipt.id) return '暂无';
    if (receipt.action==='probe') return '健康检测 · '+(receipt.status==='ready'?'完成':(stateLabels[receipt.status]||'异常'));
    if (receipt.action==='bind' && receipt.status==='ready') return '应用绑定 · 完成';
    if (receipt.action==='unbind' && receipt.status==='unbound') return '解除绑定 · 完成';
    const message=receipt.message || '';
    const concise={
        '规则及本地依赖已就绪；实际客户端联网仍需验证。':'已就绪',
        '本地依赖已就绪，但主动检测失败或超时。':'主动检测失败或超时',
        '已解除代理绑定；该网络恢复由梅林原有网络策略管理，可能直接出网。':'已解除绑定；恢复梅林网络策略',
        '所选网络不可用。已有绑定未更改。':'所选网络不可用；保留原绑定',
        '新绑定未执行：请先在 Clash 配置 TProxy 17890 和与所选网关匹配的 DNS 1053。跨网段切换可使用受防火墙保护的通配监听。':'绑定失败：核对 TProxy 17890、DNS 1053 及网关',
        '应用失败，已尝试恢复原网络配置；请验证。':'应用失败；原网络恢复操作已执行',
        '应用及回滚失败。请保持普通 Wi-Fi 连接并检查路由器日志。':'应用及回滚失败；检查路由器日志',
        '绑定保存失败；已尝试恢复旧配置。':'绑定保存失败；检查原绑定',
        '解除绑定未完成，已尝试恢复原绑定；请检查日志。':'解除绑定失败；检查原绑定及日志',
        '解除绑定的持久化操作失败；已尝试恢复。':'解除绑定保存失败；检查原绑定'
    };
    return concise[message] || message || stateLabels[receipt.status] || '未确认';
}
function setClashLink(state) {
    const link=byId('clash-link');
    if (typeof state.clashPage==='string' && /^user[0-9]{1,2}\.asp$/.test(state.clashPage) && state.clashPage!==page) {
        link.href=location.pathname.slice(0,location.pathname.lastIndexOf('/')+1)+state.clashPage;
        link.removeAttribute('aria-disabled');
    } else {link.removeAttribute('href');link.setAttribute('aria-disabled','true');}
}
function renderHealth(health) {
    const table = byId('health-details');
    table.replaceChildren();
    for (const [name,label] of Object.entries(healthLabels)) {
        const row=table.insertRow();
        row.insertCell().textContent=label;
        const value=health && health[name];
        row.insertCell().textContent=value==null?'未确认':(labels[String(value)] || String(value));
    }
}
function updateButtons() {
    byId('apply').disabled = !selector.value || Boolean(pending);
    byId('probe').disabled = !currentKey || Boolean(pending);
    byId('unbind').disabled = !currentKey || Boolean(pending);
}
// Re-read the shared settings immediately before posting. Never evaluate returned JavaScript.
async function freshAddonSettings() {
    const response=await fetch(location.pathname,{cache:'no-store'});
    if (!response.ok) throw new Error('无法刷新共享配置，请重新打开页面。');
    const match=(await response.text()).match(/^\s*let addonSettings = (.*);\s*$/m);
    if (!match) throw new Error('无法读取最新共享配置，请重新打开页面。');
    const data=JSON.parse(match[1]);
    if (!data || typeof data!=='object' || Array.isArray(data)) throw new Error('共享配置格式异常');
    return data;
}

async function refreshStatus(showOptions) {
    const response = await fetch('/user/proxy-wifi-state.json', {cache:'no-store'});
    if (!response.ok) throw new Error('无法读取路由器的绑定状态。');
    const state = await response.json();
    if (showOptions) {
        const chosen = selector.value;
        selector.replaceChildren(new Option('请选择独立 Wi-Fi', ''));
        for (const network of state.networks) {
            selector.add(new Option(network.ssid + '  ·  VLAN ' + network.vlan + '  ·  ' + network.subnet, network.key));
        }
        selector.value = [...selector.options].some(option => option.value === chosen && chosen)
            ? chosen : state.key;
    }
    currentKey = state.key || '';
    updateButtons();
    setClashLink(state);
    const lp=state.lastProbe;
    const health={...state.health};
    if(lp && lp.health) for(const k of ['dnsProbe','proxyProbe']) if(!health[k] || health[k]==='untested') health[k]=lp.health[k];
    renderHealth(health);
    byId('last-probe').textContent=lp && lp.timestamp && lp.health
        ? '最近检测：'+new Date(lp.timestamp*1000).toLocaleString('zh-CN',{hour12:false})
        : '最近检测：暂无';
    byId('last-result').textContent='最近操作：'+receiptText(state.receipt);
    bound.textContent = state.ssid ? '当前绑定：' + state.ssid + ' · ' + state.bridge + ' · ' + state.subnet
        : '当前绑定：' + (state.key ? '正在等待网络验证' : '无');
    if (!pending || state.requestId === pending) statusLabel.textContent = '当前状态：'+statusText(state);
    if (state.timestamp && Date.now()/1000-state.timestamp>180) statusLabel.textContent+=' · 状态已过期';
    return state;
}

selector.addEventListener('change', updateButtons);
byId('refresh').addEventListener('click', () => refreshStatus(true).catch(error => {statusLabel.textContent=error.message;}));
async function submitAction(key) {
    if (!key || pending) return;
    pending=String(Date.now());
    const requestId=pending;
    const target=key==='probe'?byId('probe-status'):statusLabel;
    updateButtons();
    try {
        addonSettings=await freshAddonSettings();
        form.elements.current_page.value=page;
        form.elements.next_page.value=page;
        form.elements.amng_custom.value=JSON.stringify({...addonSettings, proxy_wifi_request:key+','+requestId});
        target.textContent=key==='probe'?'检测中…':'正在处理…';
        form.submit();
        for(let attempt=0;attempt<40;attempt++) {
            await new Promise(resolve=>setTimeout(resolve,700));
            const state=await refreshStatus(false);
            if(state.requestId===requestId) {
                if(key==='probe') target.textContent=state.receipt.status==='ready'?'检测完成':statusText(state.receipt);
                else statusLabel.textContent='当前状态：'+statusText(state);
                return;
            }
        }
        target.textContent='操作结果待刷新';
    } catch(error) {target.textContent=error.message;}
    finally {pending='';updateButtons();}
}
form.addEventListener('submit',event=>{
    event.preventDefault();
    if (currentKey && currentKey!==selector.value && !confirm('切换绑定后，原 Wi-Fi 恢复梅林网络策略，可能直接出网。继续？')) return;
    submitAction(selector.value);
});
byId('probe').addEventListener('click',()=>submitAction('probe'));
byId('unbind').addEventListener('click',()=>{
    if(confirm('解除绑定后，Wi-Fi 恢复梅林网络策略，可能直接出网。继续？')) submitAction('unbind');
});

try { if (typeof show_menu === 'function') show_menu(); } catch (error) { /* Standalone page fallback. */ }
const host = addonSettings && addonSettings.clash_external_controller;
const dashboard = new URL('http://' + location.hostname + ':9090/ui/');
if (host && /^\d{1,3}(\.\d{1,3}){3}:\d+$/.test(host)) dashboard.port = host.split(':').pop();
byId('dashboard').href = dashboard.href;
refreshStatus(true).catch(error => { statusLabel.textContent = error.message; });
</script>
</body></html>
