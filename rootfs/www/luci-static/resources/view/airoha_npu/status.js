'use strict';
'require view';
'require poll';
'require rpc';
'require ui';

/*
 * airoha_npu/status —— 加速引擎卡片版（★624，2026-11-08）
 *
 * ★624 用户反馈：★615 的 lede/turboacc 表格版把「加速引擎」压成三列细字表，
 *   长说明被挤到右列、开关挂在说明文字末尾，整块视觉很散 → 恢复 ★614 之前的
 *   卡片样式（状态圆点 + 徽章 + 拨片开关），与旧版 offload-item 一致。
 *
 * 保留 ★614 / ★615 的真值原则（只换外观，不换数据口径）：
 *   - 只呈现真实可读状态：内核模块在位性 + ★606 唯一安全只读节点
 *     /proc/tc3162/hwnat_bandwidth（★614 rpcd 已改 sysfs 探测）。
 *   - 5s 轮询；所有状态来自 rpcd 实时值，不是写死。
 *   - 不渲染永远为零/推断值：getFrameEngine（EN7581 无 PSE/GDM 寄存器图）、
 *     getTokenInfo（mt76 debugfs token_info 本机不存在）、FE 拓扑图
 *     （DTS 硬编码地址 + 保留内存推断值）一律不画。
 */

var callGetStatus = rpc.declare({ object: 'luci.airoha_npu', method: 'getStatus' });
var callGetPpeEntries = rpc.declare({ object: 'luci.airoha_npu', method: 'getPpeEntries' });
var callGetFlowOffload = rpc.declare({ object: 'luci.airoha_npu', method: 'getFlowOffload' });
var callGetMulticastAccel = rpc.declare({ object: 'luci.airoha_npu', method: 'getMulticastAccel' });
var callSetMulticastAccel = rpc.declare({ object: 'luci.airoha_npu', method: 'setMulticastAccel', params: ['enabled'] });
var callGetGroAccel = rpc.declare({ object: 'luci.airoha_npu', method: 'getGroAccel' });
var callSetGroAccel = rpc.declare({ object: 'luci.airoha_npu', method: 'setGroAccel', params: ['enabled'] });

/* ── Theme-adaptive CSS（★624：卡片样式，变量与 flowsense 页同源） ── */
var themeCSS = '\
.npu-dashboard{--npu-cyan:#00c8ff;--npu-green:#00cc44;--npu-amber:#f5a623;--npu-red:#d0021b;--airoha-font-ui:system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei","Noto Sans CJK SC",sans-serif;--airoha-font-mono:ui-monospace,SFMono-Regular,Consolas,"Liberation Mono",Menlo,monospace;font-family:var(--airoha-font-ui);font-size:13px;line-height:1.5;letter-spacing:0;color:var(--soc-text);-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}\
.npu-dashboard h2{margin:0 0 14px;font-family:var(--airoha-font-ui);font-size:22px;line-height:1.3;font-weight:600;letter-spacing:0;color:var(--soc-text)}\
.npu-section{background:var(--soc-card-bg);border:1px solid var(--soc-border);border-radius:8px;padding:14px;margin:12px 0!important}\
.npu-section>h3{font-size:16px;line-height:1.4;font-weight:600;letter-spacing:0;margin:0 0 12px;padding:0 0 8px;border-bottom:1px solid var(--soc-border);color:var(--soc-text)}\
.npu-section-heading{display:flex;align-items:center;justify-content:space-between;gap:12px;margin:0 0 12px;padding:0 0 8px;border-bottom:1px solid var(--soc-border)}\
.npu-section-heading>h3{font-size:16px;line-height:1.4;font-weight:600;letter-spacing:0;margin:0;padding:0;border:0;color:var(--soc-text)}\
.offload-row{display:grid;grid-template-columns:repeat(auto-fit,minmax(250px,1fr));gap:10px;padding:0;margin:12px 0}\
.offload-item{background:var(--soc-card-bg);border:1px solid var(--soc-border);border-left:3px solid var(--soc-border);border-radius:12px;padding:11px 14px;min-width:0;box-sizing:border-box;display:grid;grid-template-columns:minmax(0,1fr) auto;align-items:center;gap:12px;transition:border-color .3s}\
.offload-item:has(.offload-on){border-left-color:var(--npu-green)}\
.offload-item:has(.offload-off){border-left-color:#6b7280}\
.offload-main{min-width:0}\
.offload-name{display:flex;align-items:center;gap:10px;min-width:0;font-size:13px;line-height:1.4;font-weight:600}\
.offload-name .soc-text{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}\
.offload-desc{margin-top:6px;font-size:11.5px;line-height:1.5;color:var(--soc-muted);word-break:break-word}\
.offload-dot{width:8px;height:8px;border-radius:50%;background:#9ca3af;flex:0 0 auto;transition:background .25s,box-shadow .25s}\
.offload-item:has(.offload-on) .offload-dot{background:#22c55e;box-shadow:0 0 0 4px rgba(34,197,94,.12)}\
.offload-controls{display:flex;align-items:center;justify-content:flex-end;gap:10px;min-width:112px}\
.npu-toggle{position:relative;display:inline-flex;width:52px;height:30px;flex:0 0 auto;cursor:pointer}\
.npu-toggle-input{position:absolute;width:1px;height:1px;opacity:0;margin:0}\
.npu-toggle-track{position:absolute;inset:0;border:1px solid #cbd5e1;border-radius:999px;background:#d7dce2;transition:background .25s,border-color .25s,box-shadow .25s}\
.npu-toggle-track:before{content:"";position:absolute;width:24px;height:24px;left:2px;top:2px;border-radius:50%;background:#fff;box-shadow:0 1px 3px rgba(15,23,42,.24);transition:transform .25s}\
.npu-toggle-input:checked+.npu-toggle-track{background:#22c55e;border-color:#16a34a}\
.npu-toggle-input:checked+.npu-toggle-track:before{transform:translateX(22px)}\
.npu-toggle-input:focus-visible+.npu-toggle-track{box-shadow:0 0 0 3px rgba(0,200,255,.25)}\
.npu-toggle-input:disabled+.npu-toggle-track{opacity:.55;cursor:wait}\
.offload-badge{font-size:12px;font-weight:600;line-height:1.4;letter-spacing:0;padding:0;border:0;background:transparent;font-family:var(--airoha-font-ui);display:inline-flex;align-items:center;white-space:nowrap}\
.offload-on{color:#16a34a}\
.offload-off{color:#6b7280}\
@media(max-width:1050px){.offload-row{grid-template-columns:repeat(auto-fit,minmax(220px,1fr))}}\
@media(max-width:640px){.offload-row{grid-template-columns:1fr}.npu-section{padding:11px}}\
';

function isDarkMode() {
	/* 采样多个元素的背景色，取首个非透明读数判定明暗 */
	var els = [document.body, document.querySelector('.main-content'), document.querySelector('#maincontent'), document.querySelector('.cbi-map')];
	for (var i = 0; i < els.length; i++) {
		if (!els[i]) continue;
		var bg = window.getComputedStyle(els[i]).backgroundColor;
		var m = bg.match(/\d+/g);
		if (m && m.length >= 3) {
			var a = m.length >= 4 ? parseFloat(m[3]) : 1;
			if (a < 0.1) continue; /* transparent, skip */
			var lum = (parseInt(m[0]) * 299 + parseInt(m[1]) * 587 + parseInt(m[2]) * 114) / 1000;
			return lum < 128;
		}
	}
	/* Fallback: check if any known dark theme stylesheet is loaded */
	var sheets = document.querySelectorAll('link[href*="dark"], link[href*="glass"]');
	return sheets.length > 0;
}

var _lastDarkMode = null;

function injectCSS() {
	var el = document.getElementById('npu-theme-css');
	if (!el) { el = document.createElement('style'); el.id = 'npu-theme-css'; document.head.appendChild(el); }

	var dark = isDarkMode();
	if (dark === _lastDarkMode) return;
	_lastDarkMode = dark;

	var vars = dark
		? ':root{--soc-card-bg:#1e1e1e;--soc-border:#333;--soc-muted:#999;--soc-text:#e0e0e0;--soc-bar-track:#333}'
		: ':root{--soc-card-bg:#fff;--soc-border:#d0d0d0;--soc-muted:#666;--soc-text:#222;--soc-bar-track:#e0e0e0}';
	el.textContent = themeCSS + vars;
}

function isEnabled(v) {
	return v === true || v === 1 || v === '1';
}

/* 字节数人性化：hwnat_bandwidth 的 count1/count2 是累计字节 */
function fmtBytes(n) {
	n = Number(n) || 0;
	if (n >= 1073741824) return (n / 1073741824).toFixed(2) + ' GiB';
	if (n >= 1048576) return (n / 1048576).toFixed(1) + ' MiB';
	if (n >= 1024) return (n / 1024).toFixed(1) + ' KiB';
	return n + ' B';
}

/*
 * 引擎卡片（★624）：左 = 圆点 + 名称 + 说明；右 = 徽章 + 拨片开关。
 * toggleFn 为 null 表示该项只读（HNAT / NPU 由厂商启动链与驱动决定，不提供开关）。
 */
function renderEngineCard(id, name, desc, on, onText, offText, toggleFn) {
	var badge = E('span', {
		'id': id + '-badge',
		'class': 'offload-badge ' + (on ? 'offload-on' : 'offload-off')
	}, on ? onText : offText);

	var controls = [];

	if (toggleFn) {
		var toggle = E('input', {
			'id': id + '-toggle',
			'type': 'checkbox',
			'class': 'npu-toggle-input',
			'change': function(ev) {
				var val = ev.target.checked ? 1 : 0;
				ev.target.disabled = true;
				toggleFn(val).then(function(r) {
					ev.target.disabled = false;
					if (r && r.error) {
						ev.target.checked = !val;
						ui.addNotification(null, E('p', {}, _('错误：') + r.error), 'error');
					} else {
						updateEngineCard(id, val, onText, offText);
					}
				}).catch(function() {
					ev.target.checked = !val;
					ev.target.disabled = false;
				});
			}
		});
		toggle.checked = on;
		controls.push(E('label', { 'class': 'npu-toggle', 'title': on ? _('点击禁用') : _('点击启用') }, [
			toggle,
			E('span', { 'class': 'npu-toggle-track' })
		]));
	}

	controls.push(badge);

	return E('div', { 'class': 'offload-item', 'id': id + '-card' }, [
		E('div', { 'class': 'offload-main' }, [
			E('div', { 'class': 'offload-name' }, [
				E('span', { 'class': 'offload-dot' }),
				E('span', { 'class': 'soc-text' }, name)
			]),
			E('div', { 'class': 'offload-desc' }, desc)
		]),
		E('div', { 'class': 'offload-controls' }, controls)
	]);
}

/* 轮询刷新：徽章文案/颜色 + 拨片位置（★624 卡片态） */
function updateEngineCard(id, on, onText, offText) {
	on = isEnabled(on);
	var b = document.getElementById(id + '-badge');
	if (b) {
		b.className = 'offload-badge ' + (on ? 'offload-on' : 'offload-off');
		b.textContent = on ? onText : offText;
	}
	var t = document.getElementById(id + '-toggle');
	if (t && !t.matches(':focus') && !t.disabled) t.checked = on;
}

/* PPE 卸载表：hwnat_bandwidth per-MAC 行（★614：有字节流的 MAC = 真实卸载信号） */
function renderPpeRows(entries) {
	return entries.map(function(e) {
		var mac = e.orig || '-';
		var bytes = e.new_flow || '';
		var m = bytes.match(/^bytes=(\d+)\/(\d+)$/);
		var b1 = m ? m[1] : '0', b2 = m ? m[2] : '0';
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, e.index),
			E('td', { 'class': 'td' }, mac),
			E('td', { 'class': 'td' }, fmtBytes(b1)),
			E('td', { 'class': 'td' }, fmtBytes(b2))
		]);
	});
}

function updatePpeTable(entries) {
	var table = document.getElementById('ppe-table');
	if (!table) return;
	while (table.rows.length > 1) table.deleteRow(1);
	renderPpeRows(entries).forEach(function(row) { table.appendChild(row); });
	var empty = document.getElementById('ppe-empty');
	if (empty) empty.style.display = entries.length ? 'none' : '';
}

return view.extend({
	load: function() {
		return Promise.resolve([]);
	},

	render: function() {
		injectCSS();

		var view = E('div', { 'class': 'cbi-map npu-dashboard' }, [
			E('h2', {}, _('硬件加速状态')),

			/* ── 加速引擎（★624：卡片态，圆点 + 徽章 + 拨片开关） ── */
			E('div', { 'class': 'cbi-section npu-section' }, [
				E('h3', {}, _('加速引擎')),
				E('div', { 'class': 'offload-row' }, [
					renderEngineCard('st-hwnat', _('硬件流卸载引擎 (HNAT)'),
						_('hw_nat 内核模块；由原厂启动链加载，自动把 conntrack 流绑入 FOE 表'),
						false, _('运行中'), _('未加载'), null),
					renderEngineCard('st-npu', _('NPU 卸载引擎'),
						_('Airoha NPU 平台驱动（npu 设备节点在位即视为加载）'),
						false, _('已加载'), _('未加载'), null),
					renderEngineCard('st-mc', _('组播硬件加速'),
						_('hw_nat -V 0/1；开关状态持久化于 /etc/config/airoha_npu，开机由 xg040-accel 重放'),
						true, _('已开启'), _('已关闭'),
						function(v) { return callSetMulticastAccel(v); }),
					renderEngineCard('st-gro', _('GRO 收包聚合'),
						_('ethtool -K gro（LAN 物理口 + PON 路由 WAN 口），运行态即真值'),
						true, _('已开启'), _('已关闭'),
						function(v) { return callSetGroAccel(v); })
				])
			]),

			/* ── 卸载流量（条件渲染：引擎未加载时整块隐藏） ── */
			E('div', { 'class': 'cbi-section npu-section', 'id': 'offload-section' }, [
				E('h3', {}, _('卸载流量')),
				E('p', { 'class': 'alert-message warning', 'id': 'offload-offline', 'style': 'display:none' },
					_('硬件流卸载引擎未运行——FOE 卸载表无数据。请确认原厂启动链（hw_nat.ko）已加载。')),
				E('p', {}, E('span', { 'id': 'offload-counts', 'class': 'label label-success' }, '0 / 0'),
					' ', _('已卸载（有字节的 MAC） / 跟踪 MAC 总数'),
					E('br'), E('span', { 'class': 'text-muted', 'style': 'font-size:12px' },
						_('数据源：/proc/tc3162/hwnat_bandwidth（★606 唯一安全只读节点，per-MAC 累计字节）'))),
				E('table', { 'class': 'table', 'id': 'ppe-table' }, [
					E('tr', { 'class': 'tr table-titles' }, [
						E('th', { 'class': 'th' }, _('序号')),
						E('th', { 'class': 'th' }, _('MAC')),
						E('th', { 'class': 'th' }, _('RX 字节')),
						E('th', { 'class': 'th' }, _('TX 字节'))
					])
				]),
				E('p', { 'id': 'ppe-empty', 'style': 'display:none' }, _('当前没有活跃卸载的 MAC'))
			])
		]);

		var fetchData = function() {
			return Promise.all([
				callGetStatus().catch(function() { return {}; }),
				callGetPpeEntries().catch(function() { return { entries: [] }; }),
				callGetFlowOffload().catch(function() { return { enabled: 0 }; }),
				callGetMulticastAccel().catch(function() { return { enabled: 1 }; }),
				callGetGroAccel().catch(function() { return { enabled: 1 }; })
			]).then(function(d) {
				var st = d[0] || {}, ppe = d[1] || {}, flo = d[2] || {},
				    mc = d[3] || { enabled: 1 }, gro = d[4] || { enabled: 1 };

				var engineOn = isEnabled(flo.enabled);
				var npuOn = isEnabled(st.npu_loaded);
				var bound = st.offload_bound || 0;
				var total = st.offload_total || 0;

				updateEngineCard('st-hwnat', engineOn, _('运行中'), _('未加载'));
				updateEngineCard('st-npu', npuOn, _('已加载'), _('未加载'));
				updateEngineCard('st-mc', isEnabled(mc.enabled), _('已开启'), _('已关闭'));
				updateEngineCard('st-gro', isEnabled(gro.enabled), _('已开启'), _('已关闭'));

				var counts = document.getElementById('offload-counts');
				if (counts) counts.textContent = bound + ' / ' + total;

				var offline = document.getElementById('offload-offline');
				var section = document.getElementById('offload-section');
				if (offline) offline.style.display = engineOn ? 'none' : '';
				if (section) section.style.display = engineOn ? '' : 'none';

				if (engineOn) {
					var entries = Array.isArray(ppe.entries) ? ppe.entries : [];
					updatePpeTable(entries);
				}
			}).catch(function(err) {
				console.error('[airoha_npu] poll error:', err);
			});
		};

		fetchData();
		poll.add(fetchData, 5);

		return view;
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
