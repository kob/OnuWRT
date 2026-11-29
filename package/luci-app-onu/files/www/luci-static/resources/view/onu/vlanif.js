'use strict';
'require view';
'require rpc';
'require view/onu/common as common';

/*
 * PON 业务 VLAN（运行态 + 手工创建）
 *
 *   [2026-11-25 恢复] 现场需要在 LAN 桥/VLAN 绑定前手工建 ponvlan。
 *   底层走 onu-ctl vlan_hot <vid> <pbit> <idx>，统一可见设备名 veip0.<VID>。
 *   运行态仍由 OLT/OMCI 下发 + 手工持久化两部分组成；本页只做展示与创建/删除。
 *
 * ⚠ 取数时序：LuCI2 render() 期间还没挂 DOM，所有 getElementById 必须放在 RPC .then() 内。
 */
var vlanList   = rpc.declare({ object: 'luci.onu', method: 'vlanList' });
var uplinkStatus = rpc.declare({ object: 'luci.onu', method: 'uplinkStatus' });
var vlanHot    = rpc.declare({ object: 'luci.onu', method: 'vlanHot', params: ['vid', 'pbit', 'idx'] });
var vlanDel    = rpc.declare({ object: 'luci.onu', method: 'vlanDel', params: ['vid', 'pbit', 'idx', 'section'] });

function badge(text, state) {
	return E('span', { 'class': 'onu-badge' + (state ? ' onu-' + state : '') }, [text]);
}

function out(node, text, isErr) {
	if (!node) return;
	node.innerHTML = '';
	node.appendChild(E('div', { 'class': isErr ? 'onu-errbox' : 'onu-note' }, [String(text || '')]));
}

return view.extend({
	render: function () {
		var self = this;
		var v = E('div', { 'class': 'onu' }, [
			common.style(),
			E('h2', {}, ['PON 业务 VLAN']),
			common.section('新建 PON VLAN',
				E('div', { 'class': 'onu-note' }, [
					'创建底层 VLAN 设备 ',
					E('b', {}, ['veip0.<VID>']),
					' 并持久化；序号留空自动选择。删除可清理本页创建的设备或初始配置中的 VLAN 声明节。'
				]),
				E('div', { 'style': 'margin:8px 0;display:flex;gap:10px;align-items:center;flex-wrap:wrap' }, [
					E('span', {}, ['VLAN ID：']),
					E('input', { 'id': 'pv-vid', 'class': 'cbi-input-text', 'placeholder': '1-4094', 'style': 'width:100px' }),
					E('span', {}, ['802.1p：']),
					E('input', { 'id': 'pv-pbit', 'class': 'cbi-input-text', 'value': '0', 'style': 'width:70px' }),
					E('span', {}, ['序号：']),
					E('input', { 'id': 'pv-idx', 'class': 'cbi-input-text', 'placeholder': '留空自动', 'style': 'width:90px' }),
					common.button('创建', 'primary', function (ev) { self.create(ev.target); }),
					common.button('刷新', null, function () { self.pvFetch(); })
				]),
				E('div', { 'id': 'pv-op-out', 'style': 'margin-top:8px' }, [])
			),

			/* 上行口就绪状态 */
			E('div', { 'id': 'pv-up' }, []),

			/* 运行态列表 */
			E('div', { 'id': 'pv-body', 'style': 'margin-top:14px' }, [
				common.card('读取中', '正在读取 PON 业务 VLAN …')
			])
		]);
		this.pvUplink();
		this.pvFetch();
		return v;
	},

	create: function (btn) {
		var self = this;
		var vid = (document.getElementById('pv-vid') || {}).value || '';
		var pbit = (document.getElementById('pv-pbit') || {}).value || '0';
		var idx = (document.getElementById('pv-idx') || {}).value || '';
		if (!/^\d+$/.test(vid) || +vid < 1 || +vid > 4094) {
			out(document.getElementById('pv-op-out'), 'VLAN ID 必须是 1-4094', true); return;
		}
		if (!/^\d+$/.test(pbit) || +pbit < 0 || +pbit > 7) {
			out(document.getElementById('pv-op-out'), '802.1p 必须是 0-7', true); return;
		}
		if (idx && (!/^\d+$/.test(idx) || +idx < 1 || +idx > 255)) {
			out(document.getElementById('pv-op-out'), '序号必须是 1-255，或留空', true); return;
		}
		if (btn) btn.disabled = true;
		vlanHot(vid, pbit, idx).then(function (r) {
			out(document.getElementById('pv-op-out'), (r && (r.output || r.error)) || JSON.stringify(r), !!(r && r.error));
			self.pvFetch();
		}).catch(function (e) {
			out(document.getElementById('pv-op-out'), String(e), true);
		}).then(function () { if (btn) btn.disabled = false; });
	},

	remove: function (btn, v) {
		var self = this;
		var pbit = (v.pbit && v.pbit !== '-') ? v.pbit : '0';
		var idx = (v.idx && v.idx !== '-') ? v.idx : '1';
		if (!confirm('删除 PON VLAN ' + v.vid + ' / pbit ' + pbit + ' / idx ' + idx + '？')) return;
		if (btn) btn.disabled = true;
		vlanDel(String(v.vid), String(pbit), String(idx), String(v.section || '')).then(function (r) {
			out(document.getElementById('pv-op-out'), (r && (r.output || r.error)) || JSON.stringify(r), !!(r && r.error));
			self.pvFetch();
		}).catch(function (e) {
			out(document.getElementById('pv-op-out'), String(e), true);
		}).then(function () { if (btn) btn.disabled = false; });
	},

	/* 上行口（veip0）状态：仅信息展示 */
	pvUplink: function () {
		return uplinkStatus().then(function (u) {
			var box = document.getElementById('pv-up');
			if (!box) return;
			box.innerHTML = '';
			var ups = (u && u.uplinks) || [];
			if (!ups.length) {
				box.appendChild(E('div', { 'class': 'onu-note', 'style': 'margin-top:6px' }, [
					'上行口状态读取失败（rpcd 插件可能未同步）。'
				]));
				return;
			}
			for (var i = 0; i < ups.length; i++) {
				var s = ups[i];
				var ready = (s.ready === '1' || s.ready === true);
				box.appendChild(E('div', {
					'class': ready ? 'onu-note' : 'onu-errbox',
					'style': 'margin-top:6px'
				}, [
					'上行口 ' + s.dev + '：' + (ready ? '就绪' : '未就绪') +
					'（' + (s.msg || '') + '）'
				]));
			}
		}).catch(function (e) {
			var box = document.getElementById('pv-up');
			if (!box) return;
			box.innerHTML = '';
			box.appendChild(E('div', { 'class': 'onu-note', 'style': 'margin-top:6px' },
				['上行口状态：' + String(e)]));
		});
	},

	/* 运行态 VLAN 列表 */
	pvFetch: function () {
		var self = this;
		return vlanList().then(function (r) {
			var box = document.getElementById('pv-body');
			if (!box) return;
			box.innerHTML = '';
			if (r && r.error) {
				box.appendChild(E('div', { 'class': 'onu-errbox' }, [
					String(r.error),
					E('div', { 'style': 'margin-top:6px' }, [
						'（若提示方法不存在，说明设备上的 rpcd 插件与 onu-ctl 未同步）'
					])
				]));
				return;
			}
			var list = (r && r.vlans) || [];
			if (!list.length) {
				box.appendChild(common.section('当前业务 VLAN',
					E('div', { 'class': 'onu-note' }, [
						'还没有 PON VLAN。可在上方可手工创建，或等待 OLT 下发业务 VLAN。'
					])));
				return;
			}
			var rows = [];
			for (var i = 0; i < list.length; i++) rows.push(self.pvRow(list[i]));
			box.appendChild(common.section('当前业务 VLAN（' + list.length + ' 条）', E('div', {}, rows)));
		}).catch(function (e) {
			var box2 = document.getElementById('pv-body');
			if (!box2) return;
			box2.innerHTML = '';
			box2.appendChild(E('div', { 'class': 'onu-errbox' }, [String(e)]));
		});
	},

	pvRow: function (v) {
		var self = this;
		var bs = [badge('VID ' + v.vid, 'ok')];
		if (v.pbit && v.pbit !== '-') bs.push(badge('802.1p ' + v.pbit, null));
		if (/^veip0\./.test(v.dev || '')) bs.push(badge('PON 业务口', null));
		if (v.idx && v.idx !== '-') bs.push(badge('手工 VLAN', null));
		bs.push(badge(v.exists ? '设备在位' : '设备缺失', v.exists ? 'ok' : 'warn'));
		bs.push(badge(v.decl ? '初始配置声明' : (v.persist ? '有 uci 记录' : 'OLT 下发'), null));
		return E('div', { 'class': 'onu-card', 'style': 'flex-basis:100%' }, [
			E('div', { 'class': 'onu-label' }, [v.dev]),
			E('div', { 'style': 'margin:4px 0 6px;display:flex;flex-wrap:wrap;align-items:center' }, bs),
			E('div', { 'style': 'margin-top:6px' }, [
				common.button('删除', 'danger', function (ev) { self.remove(ev.target, v); })
			])
		]);
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});

