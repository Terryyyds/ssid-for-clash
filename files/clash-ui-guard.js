        // SSID for Clash (Merlin) 2.0 integration: no YAML writer other than the existing Clash UI.
        function pw2Canonical(value) {
            if (Array.isArray(value)) return value.map(pw2Canonical);
            if (value && typeof value === 'object') {
                return Object.fromEntries(Object.keys(value).sort().map(k=>[k,pw2Canonical(value[k])]));
            }
            return value;
        }
        function pw2Equal(a,b) {return JSON.stringify(pw2Canonical(a))===JSON.stringify(pw2Canonical(b));}
        function pw2Validate(config,state) {
            if (!state || state.version!=='2.0' || !Array.isArray(state.networks)) throw new Error('SSID for Clash (Merlin) 2.0 状态不可用，请先刷新/检查 Addon。');
            if (!state.timestamp || Math.abs(Date.now()/1000-state.timestamp)>180) throw new Error('SSID for Clash (Merlin) 状态已过期，请先检查巡检任务。');
            if (!state.key) return;
            if (!state.gateway) throw new Error('已绑定网络的网关未确认，请在 SSID for Clash (Merlin) 页面检查网络状态。');
            const g=state.gateway, dns=config.dns || {};
            if (config['tproxy-port']!==17890 || config['allow-lan']!==true || !['*','0.0.0.0','::','[::]',g].includes(config['bind-address'])) throw new Error('SSID for Clash (Merlin) 要求 TProxy 17890、Allow LAN 和可达的 Bind Address。');
            if (String(config.mode).toLowerCase()!=='rule') throw new Error('当前 SSID for Clash (Merlin) 配置要求 Rule 模式。');
            if (dns.enable!==true || dns['enhanced-mode']!=='redir-host' || ![g+':1053','0.0.0.0:1053','[::]:1053',':1053'].includes(dns.listen)) throw new Error('SSID for Clash (Merlin) 要求启用 DNS、redir-host，并监听 '+g+':1053 或兼容通配地址。');
        }
        async function pw2BeforeSave(config,nextSettings) {
            // Optimistic conflict detection: no CAS exists in the known API; a narrow race still remains.
            const fresh=await apiRequest('/yml/json');
            if (!pw2Equal(fresh,clash_settings)) throw new Error('配置已被其他操作修改。请刷新页面后重新编辑（未保存）。');
            const stateResponse=await fetch('/user/proxy-wifi-state.json',{cache:'no-store'});
            if (!stateResponse.ok) throw new Error('无法读取 SSID for Clash (Merlin) 状态；未保存。');
            pw2Validate(config,await stateResponse.json());
            const settingsResponse=await fetch(location.pathname,{cache:'no-store'});
            if (!settingsResponse.ok) throw new Error('无法读取最新共享设置；未保存。');
            const match=(await settingsResponse.text()).match(/^\s*var custom_settings = (.*);\s*$/m);
            if (!match) throw new Error('共享配置无法刷新；未保存。');
            const shared=JSON5.parse(match[1]);
            if (!shared || typeof shared!=='object' || Array.isArray(shared)) throw new Error('共享配置格式异常；未保存。');
            for (const key of ['clash_external_controller','clash_secret']) {
                if (!pw2Equal(shared[key],custom_settings[key])) throw new Error('Clash 管理连接已被其他操作修改；请刷新后重试。');
                shared[key]=nextSettings[key];
            }
            return shared;
        }
