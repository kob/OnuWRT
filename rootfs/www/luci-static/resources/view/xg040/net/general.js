'use strict';
'require view';
'require rpc';
'require view/xg040/common as common';

/*
 * 防火墙 —— 常规设置（引擎切换 + 防火墙总开关 + 概览 + 规则查看）
 *
 * 当前机制（z85 口径）：
 *   - 本页是 XG 引擎（xg040-fwrules）的配置面：XG_IN / XG_FW / XG_DNAT 规则集 +
 *     防火墙总开关 + 引擎切换，配置写在 /etc/config/xg040-net。
 *   - /etc/firewall.user 是官方纯注释，只归 OpenWrt fw3 / 原生页「自定义规则」。
 *   - UPnP 引擎无关：XG 引擎由 xg040-fwrules 挂 MINIUPNPD 跳转，fw3 由
 *     /etc/config/firewall 的 include（xg040-upnp-apply，reload 1）维护。
 *   - 页面顶部提示条随引擎模式切换：引擎=fw3 时引导去「网络 → 防火墙」原生页。
 */

var getOverview = rpc.declare({ object: 'luci.xg040net', method: 'getOverview' });
var getRules    = rpc.declare({ object: 'luci.xg040net', method: 'getRules' });
var setFw       = rpc.declare({ object: 'luci.xg040net', method: 'setFw', params: ['enabled'] });
var applyRules  = rpc.declare({ object: 'luci.xg040net', method: 'apply' });
var setEngine   = rpc.declare({ object: 'luci.xg040net', method: 'setEngine', params: ['engine'] });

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
			E('h2', {}, ['防火墙']),
			E('div', { 'class': 'xg040-note', 'id': 'ns-engine-note' },
				['正在获取防火墙引擎状态…']),
			E('div', { 'id': 'ns-ov' }, [common.card('加载中', '…')]),
			E('div', { 'id': 'ns-act' }, []),
			common.section('规则查看',
				E('div', { 'class': 'xg040-note' }, [
					'当前 iptables 的 filter / nat / mangle、二层 ebtables 的 filter / nat / broute 实际内容（含包计数），',
					'以及厂商 cfgmgr 下发的 INPUT_APP_PORT / INPUT_FIREWALL_LEVEL 链。'
				]),
				E('div', { 'style': 'margin-top:8px' }, [
					common.button('刷新规则', null, (function (s) {
						return function () { s.loadRules(); };
					})(this))
				]),
				E('div', { 'id': 'ns-rules' }, [])),
			common.section('行为说明',
				E('div', { 'class': 'xg040-note' }, [
					'· 开启：filter 表挂 XG_IN / XG_FW，链尾 DROP；LAN 侧全通，WAN 侧只放行已建立连接、',
					'ICMP echo 与端口映射。',
					E('br'),
					'· 关闭：filter 表清空且不挂载（与 v120 同形态），转发最快。',
					E('br'),
					'· 无论开关如何，NAT MASQUERADE 与 MSS 钳制始终生效 —— 关掉会直接断网。',
					E('br'),
					'· policy 始终是 ACCEPT，拦截靠链尾 DROP：「挂上=生效，没挂=全通」，不会锁死设备。',
					E('br'),
					'· 引擎为 fw3 时本页开关与端口映射不生效，请到「网络 → 防火墙」页配置。'
				])),
			common.section('厂商规则与二层过滤',
				E('div', { 'class': 'xg040-note' }, [
					'· 厂商 cfgmgr 会另行下发一组基础规则（应用端口 INPUT_APP_PORT、防火墙等级 INPUT_FIREWALL_LEVEL、',
					'端口映射、家长控制等），与本页的 XG_IN / XG_FW 两套并存、互不影响；本页开关只管 XG 那套。',
					E('br'),
					'· 二层桥过滤由 ebtables 承担（filter / nat / broute 三张表），规则同样来自 cfgmgr，',
					'可在「规则查看」里看到实际内容。',
					E('br'),
					'· 厂商门户劫持（80/443 → 本机 8080）已在固件侧中和：thttpd 不启动、urlfilterd 不运行，',
					'活的劫持规则会把网页打到无监听的 8080，活的 urlfilter QUEUE 还会把 SYN 丢弃。',
					'上方「门户劫持」应为「已中和」，若显示告警请重新应用规则或重启设备。'
				]))
		]);
		this.fetch();
		return v;
	},

	fetch: function () {
		var self = this;
		return getOverview().then(function (r) {
			var box = document.getElementById('ns-ov');
			if (!box) return;
			box.innerHTML = '';

			var note = document.getElementById('ns-engine-note');
			if (note) {
				if (r.fw_engine === 'fw3') {
					note.className = 'xg040-errbox';
					note.innerHTML = '';
					note.appendChild(E('div', {}, [
						E('strong', {}, ['当前防火墙引擎为 OpenWrt 原生 fw3 —— 本页的 XG 开关与端口映射不生效。']),
						E('br'),
						'防火墙规则请到 ',
						E('a', { 'href': L.url('admin/network/firewall') }, ['网络 → 防火墙']),
						' 配置；UPnP 挂载由 fw3 的 include 自动维护。如需切换回 XG 引擎，用下方「防火墙引擎」按钮。'
					]));
				} else {
					note.className = 'xg040-ok';
					note.innerHTML = '';
					note.appendChild(E('div', {}, [
						E('strong', {}, ['当前防火墙引擎为 XG 自研链 —— 本页即生效的防火墙配置面。']),
						E('br'),
						'规则由 xg040-fwrules 生成（XG_IN / XG_FW / XG_DNAT），UPnP 挂载同走 XG 引擎；',
						'原生 fw3 的「网络 → 防火墙」页规则此时不生效。'
					]));
				}
			}

			var fwTxt = r.fw_enabled
				? E('span', { 'class': 'xg040-ok' }, ['已开启'])
				: E('span', { 'class': 'xg040-warn' }, ['已关闭（不过滤）']);

			box.appendChild(common.section('当前状态', E('div', {}, [
				kv('WAN 出口', r.wan || '-'),
				kv('防火墙引擎', r.fw_engine === 'fw3'
					? E('span', { 'class': 'xg040-warn' }, ['OpenWrt fw3（本页 XG 规则不生效）'])
					: E('span', { 'class': 'xg040-ok' }, ['XG 自研链'])),
				kv('防火墙', fwTxt),
				kv('FORWARD 规则', String(r.fw_forward) + ' 条'),
				kv('INPUT 规则', String(r.fw_input) + ' 条'),
				kv('端口映射', String(r.pm_count) + ' 条（DNAT ' + r.nat_count + ' 条）'),
				kv('UPnP', r.upnp_enabled
					? (r.upnp_running ? '已开启（运行中）' : '已开启（未运行）')
					: '已关闭'),
				kv('二层过滤', r.ebt_ready
					? ('已就绪（filter ' + r.ebt_filter + ' · nat ' + r.ebt_nat +
					   ' · broute ' + r.ebt_broute + ' 条）')
					: E('span', { 'class': 'xg040-warn' }, ['未就绪（ebtables 模块未加载）'])),
				kv('厂商规则', (function () {
					var vs = r.vendor || [];
					if (!vs.length) return '-';
					var a = [];
					for (var i = 0; i < vs.length; i++)
						a.push(vs[i].label + ' ' + vs[i].count + ' 条');
					return a.join(' · ');
				})()),
				kv('门户劫持', r.portal_hijack
					? E('span', { 'class': 'xg040-warn' },
						['⚠ ' + r.portal_hijack + ' 条生效中（80/443 会被打到无监听的 8080）'])
					: E('span', { 'class': 'xg040-ok' }, ['已中和（无 8080 劫持规则）']))
			])));

			var act = document.getElementById('ns-act');
			if (!act) return;
			act.innerHTML = '';
			act.appendChild(common.section('防火墙引擎',
				E('div', { 'class': 'xg040-note' }, [
					'默认 XG 自研链（XG_IN / XG_FW / XG_DNAT）。切到 OpenWrt fw3 会先摘除 XG 链、',
					'再由 /etc/config/firewall 生成规则；切回时会清掉 fw3 规则并取消其开机自启。',
					E('br'),
					'切换会短暂中断转发，请勿在远程链路中间操作。'
				]),
				E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap;margin-top:8px' }, [
					common.button('XG 自研链', r.fw_engine === 'fw3' ? null : 'primary',
						function () { self.switchEngine('xg'); }),
					common.button('OpenWrt fw3', r.fw_engine === 'fw3' ? 'primary' : null,
						function () { self.switchEngine('fw3'); })
				])));
			act.appendChild(common.section('操作',
				E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap' }, [
					r.fw_enabled
						? common.button('关闭防火墙', 'danger', function () { self.toggle('0'); })
						: common.button('开启防火墙', 'primary', function () { self.toggle('1'); }),
					common.button('重新应用规则', null, function () { self.reapply(); })
				]),
				E('div', { 'id': 'ns-out' }, [])
			));
		}).catch(function (e) { console.error('[xg040-net]', e); });
	},

	toggle: function (v) {
		var self = this;
		var out = document.getElementById('ns-out');
		if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-note' }, ['提交中…'])); }
		return setFw(v).then(function (r) {
			if (out) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': r && r.error ? 'xg040-errbox' : 'xg040-note' },
					[r && r.error ? String(r.error) : (r && r.note ? String(r.note) : '已应用')]));
			}
			self.fetch();
		}).catch(function (e) {
			if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)])); }
		});
	},

	reapply: function () {
		var self = this;
		var out = document.getElementById('ns-out');
		if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-note' }, ['应用中…'])); }
		return applyRules().then(function (r) {
			if (out) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': r && r.error ? 'xg040-errbox' : 'xg040-note' },
					[r && r.error ? String(r.error) : (r && r.note ? String(r.note) : '已重新应用')]));
			}
			self.fetch();
		}).catch(function (e) {
			if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)])); }
		});
	},

	loadRules: function () {
		var box = document.getElementById('ns-rules');
		if (!box) return;
		box.innerHTML = '';
		box.appendChild(E('div', { 'class': 'xg040-note' }, ['读取中…']));
		return getRules().then(function (r) {
			box.innerHTML = '';
			box.appendChild(common.dump((r && r.text) || ''));
		}).catch(function (e) {
			box.innerHTML = '';
			box.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	switchEngine: function (v) {
		var self = this;
		var out = document.getElementById('ns-out');
		if (!window.confirm('切换防火墙引擎会短暂中断转发，确认继续？')) return;
		if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-note' }, ['切换中…'])); }
		return setEngine(v).then(function (r) {
			if (out) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': r && r.error ? 'xg040-errbox' : 'xg040-note' },
					[r && r.error ? String(r.error)
						: ('已切换到 ' + (r.engine === 'fw3' ? 'OpenWrt fw3' : 'XG 自研链'))]));
			}
			self.fetch();
		}).catch(function (e) {
			if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)])); }
		});
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
