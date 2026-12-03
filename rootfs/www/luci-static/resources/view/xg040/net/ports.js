'use strict';
'require view';
'require rpc';
'require view/xg040/common as common';

/*
 * 网络安全 —— 端口开关（LAN1~LAN4 物理口）
 *
 * 口径与 /usr/bin/xg040-ctl 的 lan1..lan4 一致：
 *   lan1 = eth0（2.5G HSGMII 独立 PHY）
 *   lan2 = eth1（GSW Port2）、lan3 = eth2（Port3）、lan4 = eth3（Port4）
 *
 * 关闭 = `ip link set <dev> down`：只让该 netdev 链路失效，不删 br-lan 成员，
 *   恢复时 up 即可，不用重配桥。持久化在 /etc/config/xg040-net 的 port 段，
 *   由 /etc/init.d/xg040-portctl (S22) + hotplug 40-xg040-port 兜底重放。
 */

var getPorts = rpc.declare({ object: 'luci.xg040net', method: 'getPorts' });
var setPort  = rpc.declare({ object: 'luci.xg040net', method: 'setPort', params: ['section', 'enabled'] });

function td(child, align) {
	return E('td', { 'style': 'padding:7px 8px;border-bottom:1px solid var(--x-border);text-align:' + (align || 'left') }, [child]);
}

function stateTag(p) {
	if (!p.enabled) return E('span', { 'class': 'xg040-warn' }, ['已关闭']);
	if (p.state === 'up') return E('span', { 'class': 'xg040-ok' }, ['已连接']);
	if (p.state === 'down') return E('span', { 'class': 'xg040-muted' }, ['未连接']);
	return E('span', { 'class': 'xg040-muted' }, [p.state || '-']);
}

return view.extend({
	render: function () {
		var v = E('div', { 'class': 'xg040' }, [
			common.style(),
			E('h2', {}, ['端口开关']),
			E('div', { 'class': 'xg040-note' }, [
				'关闭某个 LAN 口后，该口的链路直接失效（等价于拔线）。',
				'状态列区分两件事：',
				E('b', {}, ['已关闭']), ' 是配置层面禁用；',
				E('b', {}, ['未连接']), ' 是配置启用但没插网线。'
			]),
			E('div', { 'id': 'pt-list' }, [common.card('加载中', '…')]),
			E('div', { 'id': 'pt-out' }, []),
			common.section('注意',
				E('div', { 'class': 'xg040-errbox' }, [
					'如果某个口是当前唯一的管理入口，关掉它会立刻失去 LuCI / SSH 访问。',
					'关之前先确认能从另一个口或串口进来。'
				]))
		]);
		this.fetch();
		return v;
	},

	fetch: function () {
		var self = this;
		return getPorts().then(function (r) {
			var box = document.getElementById('pt-list');
			if (!box) return;
			box.innerHTML = '';
			var items = (r && r.items) || [];
			if (!items.length) {
				box.appendChild(E('div', { 'class': 'xg040-note' }, ['没有可用的端口配置。']));
				return;
			}

			var rows = [E('tr', { 'style': 'background:var(--x-card2)' }, [
				td(E('b', {}, ['端口'])), td(E('b', {}, ['设备'])),
				td(E('b', {}, ['状态'])), td(E('b', {}, ['速率'])),
				td(E('b', {}, ['操作']))
			])];

			items.forEach(function (p) {
				rows.push(E('tr', {}, [
					td(p.section),
					td(p.device),
					td(stateTag(p)),
					td(p.speed && p.speed !== '' ? p.speed + ' Mb/s' : '-'),
					td(common.button(p.enabled ? '关闭' : '启用', p.enabled ? 'danger' : 'primary',
						function () { self.toggle(p); }))
				]));
			});

			box.appendChild(E('table', { 'style': 'width:100%;border-collapse:collapse;font-size:12.5px' }, rows));
		}).catch(function (e) { console.error('[xg040-net]', e); });
	},

	toggle: function (p) {
		var self = this;
		var out = document.getElementById('pt-out');
		if (p.enabled && !window.confirm('关闭 ' + p.section + '（' + p.device + '）？该口将立即断链。')) return;
		if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-note' }, ['提交中…'])); }
		return setPort(p.section, p.enabled ? '0' : '1').then(function (r) {
			if (out) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': r && r.error ? 'xg040-errbox' : 'xg040-note' },
					[r && r.error ? String(r.error) : '已应用']));
			}
			self.fetch();
		}).catch(function (e) {
			if (out) { out.innerHTML = ''; out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)])); }
		});
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
