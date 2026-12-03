'use strict';
'require view';
'require rpc';
'require view/xg040/common as common';

/*
 * 网络安全 —— UPnP（miniupnpd）
 *
 * 本固件原本没有 UPnP 服务；这里引入的是原厂 v120 的 miniupnpd 2.2.1
 * （aarch64 / glibc，包装在 /usr/bin/xg040-upnpd 里用 LD_LIBRARY_PATH 隔离）。
 * 配置真源是 /etc/config/xg040-net 的 upnp 段，不读 /etc/config/upnpd。
 *
 * 链挂载与引擎无关（2026-11-07 起单列到「服务」菜单 admin/services/xg040-upnp）：
 *   XG  引擎：/usr/bin/xg040-fwrules 挂 MINIUPNPD（FORWARD -I 1 抢在 XG_FW DROP 前）；
 *   fw3 引擎：/usr/bin/xg040-upnp-apply 挂，由 /etc/config/firewall 的
 *             config include(reload=1) 在每次 fw3 reload 时重放。
 */

var getUpnp = rpc.declare({ object: 'luci.xg040net', method: 'getUpnp' });
var setUpnp = rpc.declare({ object: 'luci.xg040net', method: 'setUpnp',
	params: ['enabled', 'port', 'download', 'upload', 'secure', 'wan'] });

function td(child, align) {
	return E('td', { 'style': 'padding:6px 8px;border-bottom:1px solid var(--x-border);text-align:' + (align || 'left') }, [child]);
}

function kv(k, v) {
	return E('div', { 'class': 'xg040-field' }, [
		E('span', { 'class': 'xg040-fk' }, [k]),
		E('span', {}, [v])
	]);
}

return view.extend({
	render: function () {
		var v = E('div', { 'class': 'xg040' }, [
			common.style(),
			E('h2', {}, ['UPnP / NAT-PMP']),
			E('div', { 'class': 'xg040-note' }, [
				'允许 LAN 内的设备（下载工具、游戏主机、摄像头）自动申请端口映射。',
				'开启后 miniupnpd 会在 MINIUPNPD 链里自动增删规则，无需手工配端口映射。'
			]),
			E('div', { 'id': 'up-ov' }, [common.card('加载中', '…')]),
			E('div', { 'id': 'up-act' }, []),

			common.section('参数',
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['HTTP 端口']),
					E('input', { 'id': 'up-port', 'type': 'text', 'style': 'width:110px', 'placeholder': '5000' })
				]),
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['下行带宽']),
					E('input', { 'id': 'up-dl', 'type': 'text', 'style': 'width:110px', 'placeholder': '1024' }),
					E('span', { 'class': 'xg040-muted', 'style': 'margin-left:6px' }, ['kbit/s'])
				]),
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['上行带宽']),
					E('input', { 'id': 'up-ul', 'type': 'text', 'style': 'width:110px', 'placeholder': '512' }),
					E('span', { 'class': 'xg040-muted', 'style': 'margin-left:6px' }, ['kbit/s'])
				]),
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['安全模式']),
					E('select', { 'id': 'up-sec' }, [
						E('option', { 'value': '1' }, ['开启（只允许内网 IP）']),
						E('option', { 'value': '0' }, ['关闭（允许任意 IP）'])
					])
				]),
				E('div', { 'style': 'margin-top:10px' }, [
					common.button('保存参数', 'primary', (function (s) { return function () { s.save(); }; })(this))
				]),
				E('div', { 'id': 'up-out' }, [])),

			common.section('当前活动映射',
				E('div', { 'class': 'xg040-note' }, ['由 miniupnpd 动态创建，来源 /var/upnp.leases。']),
				E('div', { 'id': 'up-leases', 'style': 'margin-top:8px' }, []))
		]);
		this.fetch();
		return v;
	},

	fetch: function () {
		var self = this;
		return getUpnp().then(function (r) {
			var box = document.getElementById('up-ov');
			if (!box) return;
			box.innerHTML = '';

			box.appendChild(common.section('当前状态', E('div', {}, [
				kv('服务', r.enabled
					? (r.running ? E('span', { 'class': 'xg040-ok' }, ['运行中'])
					             : E('span', { 'class': 'xg040-warn' }, ['已开启但未运行']))
					: E('span', { 'class': 'xg040-muted' }, ['已关闭'])),
				kv('WAN 出口', r.wan || '-'),
				kv('LAN 接口', r.lan || 'br-lan'),
				kv('HTTP 端口', r.port || '5000')
			])));

			var act = document.getElementById('up-act');
			if (act) {
				act.innerHTML = '';
				act.appendChild(common.section('开关',
					E('div', { 'style': 'display:flex;gap:8px' }, [
						r.enabled
							? common.button('关闭 UPnP', 'danger', function () { self.toggle('0'); })
							: common.button('开启 UPnP', 'primary', function () { self.toggle('1'); })
					])));
			}

			document.getElementById('up-port').value = r.port || '';
			document.getElementById('up-dl').value = r.download || '';
			document.getElementById('up-ul').value = r.upload || '';
			document.getElementById('up-sec').value = r.secure ? '1' : '0';

			var lb = document.getElementById('up-leases');
			if (!lb) return;
			lb.innerHTML = '';
			var ls = r.leases || [];
			if (!ls.length) {
				lb.appendChild(E('div', { 'class': 'xg040-note' }, ['暂无活动映射。']));
				return;
			}
			var rows = [E('tr', { 'style': 'background:var(--x-card2)' }, [
				td(E('b', {}, ['协议'])), td(E('b', {}, ['外部端口'])),
				td(E('b', {}, ['内部地址'])), td(E('b', {}, ['描述']))
			])];
			ls.forEach(function (l) {
				rows.push(E('tr', {}, [
					td((l.proto || '').toUpperCase()),
					td(l.ext_port),
					td((l.int_ip || '') + ':' + (l.int_port || '')),
					td(l.desc || '-')
				]));
			});
			lb.appendChild(E('table', { 'style': 'width:100%;border-collapse:collapse;font-size:12.5px' }, rows));
		}).catch(function (e) { console.error('[xg040-net]', e); });
	},

	toggle: function (v) {
		var self = this;
		var out = document.getElementById('up-out');
		if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-note' }, ['切换中…'])); }
		return setUpnp(v, null, null, null, null, null).then(function (r) {
			if (out) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': r && r.error ? 'xg040-errbox' : 'xg040-note' },
					[r && r.error ? String(r.error) : (r && r.running ? '已开启并运行' : '已关闭')]));
			}
			self.fetch();
		}).catch(function (e) {
			if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)])); }
		});
	},

	save: function () {
		var self = this;
		var out = document.getElementById('up-out');
		var port = document.getElementById('up-port').value.trim();
		var dl = document.getElementById('up-dl').value.trim();
		var ul = document.getElementById('up-ul').value.trim();
		var sec = document.getElementById('up-sec').value;

		if (!/^[0-9]+$/.test(port)) return this.say(out, 'HTTP 端口必须是数字', true);
		if (!/^[0-9]+$/.test(dl) || !/^[0-9]+$/.test(ul)) return this.say(out, '带宽必须是数字', true);

		this.say(out, '提交中…', false);
		return setUpnp(null, port, dl, ul, sec, null).then(function (r) {
			if (r && r.error) { self.say(out, String(r.error), true); return; }
			self.say(out, '已保存', false);
			self.fetch();
		}).catch(function (e) { self.say(out, String(e), true); });
	},

	say: function (out, msg, isErr) {
		if (!out) return;
		out.innerHTML = '';
		out.appendChild(E('div', { 'class': isErr ? 'xg040-errbox' : 'xg040-note' }, [msg]));
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
