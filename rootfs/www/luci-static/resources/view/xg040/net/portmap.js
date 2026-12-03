'use strict';
'require view';
'require rpc';
'require ui';
'require view/xg040/common as common';

/*
 * 端口映射（DNAT）
 *
 * 规则写 /etc/config/xg040-net 的 config portmap，应用时由 xg040-fwrules
 * 生成 `-t nat -A XG_DNAT ... -j DNAT`（XG 引擎）。
 *
 * 引擎相关性：
 *   - XG 引擎（默认）：本页规则生效，改完点「重新应用规则」立即生效。
 *   - fw3 引擎：XG_DNAT 链被摘除，本页规则不生效 —— 请到
 *     「网络 → 防火墙 → 端口转发」配置 config redirect。
 */

var getPortmap  = rpc.declare({ object: 'luci.xg040net', method: 'getPortmap' });
var addPortmap  = rpc.declare({ object: 'luci.xg040net', method: 'addPortmap',
	params: ['name', 'proto', 'ext_port', 'int_ip', 'int_port', 'enabled'] });
var setPortmap  = rpc.declare({ object: 'luci.xg040net', method: 'setPortmap',
	params: ['section', 'name', 'proto', 'ext_port', 'int_ip', 'int_port', 'enabled'] });
var delPortmap  = rpc.declare({ object: 'luci.xg040net', method: 'delPortmap', params: ['section'] });

var editing = null;   /* 正在编辑的 section；null = 新增模式 */

function inp(id, val, ph, w) {
	return E('input', {
		'id': id, 'type': 'text', 'value': val || '',
		'placeholder': ph || '', 'style': 'width:' + (w || '110px')
	});
}

function td(child, align) {
	return E('td', { 'style': 'padding:6px 8px;border-bottom:1px solid var(--x-border);text-align:' + (align || 'left') }, [child]);
}

return view.extend({
	render: function () {
		var v = E('div', { 'class': 'xg040' }, [
			common.style(),
			E('h2', {}, ['端口映射']),
			E('div', { 'class': 'xg040-note' }, [
				'把 WAN 侧的某个端口转发到 LAN 内某台主机。规则写在 /etc/config/xg040-net 的 portmap 段，',
				'由 XG 引擎生成 XG_DNAT（fw3 引擎下本页不生效，请用原生防火墙的端口转发）。'
			]),

			common.section('现有映射',
				E('div', { 'id': 'pm-list' }, [common.card('加载中', '…')])),

			common.section('新增 / 编辑',
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['名称']), inp('pm-name', '', '可留空')
				]),
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['协议']),
					E('select', { 'id': 'pm-proto' }, [
						E('option', { 'value': 'tcp' }, ['TCP']),
						E('option', { 'value': 'udp' }, ['UDP']),
						E('option', { 'value': 'tcp udp' }, ['TCP+UDP'])
					])
				]),
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['外部端口']), inp('pm-ext', '', '8080')
				]),
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['内部 IP']), inp('pm-ip', '', '192.168.1.100', '150px')
				]),
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['内部端口']), inp('pm-ipt', '', '80')
				]),
				E('div', { 'style': 'margin-top:10px;display:flex;gap:8px' }, [
					common.button('保存', 'primary', (function (s) { return function () { s.save(); }; })(this)),
					common.button('清空表单', null, (function (s) { return function () { s.reset(); }; })(this))
				]),
				E('div', { 'id': 'pm-out' }, []))
		]);
		this.fetch();
		return v;
	},

	fetch: function () {
		var self = this;
		return getPortmap().then(function (r) {
			var box = document.getElementById('pm-list');
			if (!box) return;
			box.innerHTML = '';
			var items = (r && r.items) || [];
			if (!items.length) {
				box.appendChild(E('div', { 'class': 'xg040-note' }, ['暂无端口映射。']));
				return;
			}

			var rows = [E('tr', { 'style': 'background:var(--x-card2)' }, [
				td(E('b', {}, ['名称'])), td(E('b', {}, ['协议'])), td(E('b', {}, ['外部端口'])),
				td(E('b', {}, ['内部地址'])), td(E('b', {}, ['状态'])), td(E('b', {}, ['操作']))
			])];

			items.forEach(function (it) {
				rows.push(E('tr', {}, [
					td(it.name || '(未命名)'),
					td(it.proto || 'tcp'),
					td(it.ext_port),
					td((it.int_ip || '') + ':' + (it.int_port || it.ext_port)),
					td(it.enabled
						? E('span', { 'class': 'xg040-ok' }, ['启用'])
						: E('span', { 'class': 'xg040-muted' }, ['停用'])),
					td(E('div', { 'style': 'display:flex;gap:6px' }, [
						common.button('编辑', null, function () { self.edit(it); }),
						common.button(it.enabled ? '停用' : '启用', null,
							function () { self.toggle(it); }),
						common.button('删除', 'danger', function () { self.del(it); })
					]))
				]));
			});

			box.appendChild(E('table', { 'style': 'width:100%;border-collapse:collapse;font-size:12.5px' }, rows));
		}).catch(function (e) { console.error('[xg040-net]', e); });
	},

	edit: function (it) {
		editing = it.section;
		document.getElementById('pm-name').value = it.name || '';
		document.getElementById('pm-proto').value = it.proto || 'tcp';
		document.getElementById('pm-ext').value = it.ext_port || '';
		document.getElementById('pm-ip').value = it.int_ip || '';
		document.getElementById('pm-ipt').value = it.int_port || '';
		var out = document.getElementById('pm-out');
		out.innerHTML = '';
		out.appendChild(E('div', { 'class': 'xg040-note' }, ['正在编辑：' + (it.name || it.section) + '（保存后覆盖）']));
	},

	reset: function () {
		editing = null;
		['pm-name', 'pm-ext', 'pm-ip', 'pm-ipt'].forEach(function (id) {
			var e = document.getElementById(id);
			if (e) e.value = '';
		});
		document.getElementById('pm-proto').value = 'tcp';
		var out = document.getElementById('pm-out');
		if (out) out.innerHTML = '';
	},

	save: function () {
		var self = this;
		var out = document.getElementById('pm-out');
		var d = {
			name: document.getElementById('pm-name').value.trim(),
			proto: document.getElementById('pm-proto').value,
			ext_port: document.getElementById('pm-ext').value.trim(),
			int_ip: document.getElementById('pm-ip').value.trim(),
			int_port: document.getElementById('pm-ipt').value.trim(),
			enabled: '1'
		};

		if (!/^[0-9]+$/.test(d.ext_port)) return this.say(out, '外部端口必须是数字', true);
		if (!/^[0-9]+$/.test(d.int_port)) return this.say(out, '内部端口必须是数字', true);
		if (!/^\d+\.\d+\.\d+\.\d+$/.test(d.int_ip)) return this.say(out, '内部 IP 格式不对', true);

		this.say(out, '提交中…', false);

		var p = editing
			? setPortmap(editing, d.name, d.proto, d.ext_port, d.int_ip, d.int_port, d.enabled)
			: addPortmap(d.name, d.proto, d.ext_port, d.int_ip, d.int_port, d.enabled);

		return p.then(function (r) {
			if (r && r.error) { self.say(out, String(r.error), true); return; }
			self.say(out, '已保存并生效', false);
			self.reset();
			self.fetch();
		}).catch(function (e) { self.say(out, String(e), true); });
	},

	toggle: function (it) {
		var self = this;
		var out = document.getElementById('pm-out');
		return setPortmap(it.section, null, null, null, null, null, it.enabled ? '0' : '1')
			.then(function (r) {
				if (r && r.error) { self.say(out, String(r.error), true); return; }
				self.fetch();
			}).catch(function (e) { self.say(out, String(e), true); });
	},

	del: function (it) {
		var self = this;
		if (!window.confirm('删除端口映射「' + (it.name || it.section) + '」？')) return;
		var out = document.getElementById('pm-out');
		return delPortmap(it.section).then(function (r) {
			if (r && r.error) { self.say(out, String(r.error), true); return; }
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
