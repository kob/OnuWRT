'use strict';
'require view';
'require poll';
'require rpc';
'require ui';

/* ── Drop-delta tracking (all counters are cumulative since interface up) ── */
var _prevPseDrops    = null;
var _prevCdmHwfDrops = null;
var _prevBridgeDrops = null;
var _prevEthBytes    = {};    // iface -> {tx, rx, time}
var _maxEthMbps      = {};    // iface -> peak Mbps seen; grows, never shrinks

/* ── RPC Declarations ── */
var callGetOverview     = rpc.declare({ object: 'luci.airoha_flowsense', method: 'getOverview' });
var callGetPingTarget    = rpc.declare({ object: 'luci.airoha_flowsense', method: 'getPingTarget' });
var callSetPingTarget    = rpc.declare({ object: 'luci.airoha_flowsense', method: 'setPingTarget', params: ['target'] });

/* ── Theme-adaptive CSS ── */
var themeCSS = '\
.soc-card{background:var(--soc-card-bg);border:1px solid var(--soc-border);border-radius:8px;padding:14px;transition:border-color .3s}\
.soc-card-accent{border-left-width:3px;border-left-style:solid}\
.soc-muted{color:var(--soc-muted)}\
.soc-text{color:var(--soc-text)}\
.soc-label{font-size:12px;line-height:1.4;color:var(--soc-muted)}\
.soc-bar-track{background:var(--soc-bar-track);border-radius:4px;overflow:hidden}\
.soc-pse-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:6px}\
.soc-pse-cell{background:var(--soc-card-bg);border:1px solid var(--soc-border);border-radius:5px;padding:6px 8px;font-size:12px;line-height:1.4}\
.soc-gdm-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;margin-bottom:10px}\
.soc-cdm-grid{display:grid;grid-template-columns:repeat(2,1fr);gap:10px;margin-bottom:10px}\
.flowsense-dashboard{--airoha-font-ui:system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei","Noto Sans CJK SC",sans-serif;--airoha-font-mono:ui-monospace,SFMono-Regular,Consolas,"Liberation Mono",Menlo,monospace;font-family:var(--airoha-font-ui);font-size:13px;line-height:1.5;letter-spacing:0;color:var(--soc-text);-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}\
.flowsense-dashboard h2{margin:0 0 14px;font-family:var(--airoha-font-ui);font-size:22px;line-height:1.3;font-weight:600;letter-spacing:0;color:var(--soc-text)}\
.flowsense-dashboard .cbi-button,.flowsense-dashboard .cbi-input-select,.flowsense-dashboard input{font-family:var(--airoha-font-ui);font-size:13px!important;line-height:1.4;letter-spacing:0}\
.flowsense-dashboard svg text{font-family:var(--airoha-font-mono)!important;letter-spacing:0!important;font-variant-numeric:tabular-nums}\
.compass-wrap{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));align-items:stretch;gap:8px;padding:4px 0}\
.eth-gauge-wrap{display:flex;flex-direction:row;gap:8px;flex-wrap:wrap;margin-top:8px}\
.compass-gauge-wrap{width:100%;min-width:0;display:flex;justify-content:center;align-items:center}\
.compass-gauge-wrap>svg{width:100%!important;max-width:none!important;display:block}\
.compass-svg-wrap{width:100%;max-width:none}\
.compass-cards{display:flex;flex-direction:row;gap:8px;flex-wrap:wrap;margin-top:12px;margin-bottom:4px}\
.compass-card{background:var(--soc-card-bg);border:1px solid var(--soc-border);border-left:3px solid var(--compass-card-accent,var(--soc-border));border-radius:8px;padding:10px 14px;flex:1;min-width:140px;transition:border-color .3s}\
.compass-card-title{font-size:11px;line-height:1.35;text-transform:uppercase;letter-spacing:0;color:var(--soc-muted);margin-bottom:4px;font-family:var(--airoha-font-ui);font-weight:600}\
.compass-card-value{font-size:20px;font-weight:700;line-height:1.15;font-family:var(--airoha-font-mono);font-variant-numeric:tabular-nums}\
.compass-card-sub{font-size:12px;line-height:1.4;color:var(--soc-muted);margin-top:3px}\
.lg-card{background:var(--soc-card-bg);border:1px solid var(--soc-border);border-radius:10px;padding:12px 14px;display:flex;flex-direction:column;gap:8px;min-width:0;box-sizing:border-box}\
.lg-card-title{font-size:11px;font-weight:700;letter-spacing:.8px;text-transform:uppercase;color:var(--soc-muted);font-family:var(--airoha-font-ui,monospace)}\
.lg-row{margin-top:2px}\
.lg-head{display:flex;align-items:baseline;justify-content:space-between;gap:8px;margin-bottom:4px}\
.lg-label{font-size:10px;font-weight:600;color:var(--soc-muted);font-family:var(--airoha-font-ui,monospace)}\
.lg-val{font-size:18px;font-weight:700;font-family:var(--airoha-font-mono,monospace);font-variant-numeric:tabular-nums;line-height:1.2}\
.lg-track{height:8px;border-radius:4px;background:var(--soc-border);opacity:.45;overflow:hidden}\
.lg-fill{height:100%;border-radius:4px;transition:width .5s ease,background .5s ease}\
.lg-sub{font-size:10px;color:var(--soc-muted);font-family:var(--airoha-font-ui,monospace);margin-top:auto}\
@media(max-width:1050px){.compass-wrap{grid-template-columns:repeat(2,minmax(0,1fr))}}\
@media(max-width:640px){.compass-wrap{grid-template-columns:1fr}}\
.alert-wrap{margin-bottom:8px}\
.alert-item{display:flex;align-items:flex-start;gap:10px;padding:8px 12px;border-radius:5px;margin-bottom:5px;font-size:13px}\
.alert-warning{border-left:3px solid #f5a623;background:rgba(245,166,35,0.1)}\
.alert-error{border-left:3px solid #d0021b;background:rgba(208,2,27,0.1)}\
.alert-icon{font-size:16px;line-height:1;flex-shrink:0;margin-top:1px}\
.alert-title{font-weight:600;margin-bottom:2px}\
.alert-msg{font-size:12px;color:var(--soc-muted)}\
@keyframes sqm-pulse{0%{opacity:0.2}50%{opacity:1}100%{opacity:0.2}}\
.ppe-terminal{background:var(--soc-card-bg);border:1px solid var(--soc-border);border-left:3px solid #00c8ff;border-radius:8px;overflow:hidden;display:flex;flex-direction:column;flex:1;min-width:220px;max-width:100%;box-sizing:border-box}\
.ppe-terminal-bar{background:color-mix(in srgb,var(--soc-card-bg) 88%,var(--soc-border));padding:8px 12px;display:flex;align-items:center;gap:8px;border-bottom:1px solid var(--soc-border);flex-shrink:0}\
.ppe-terminal-dot{width:7px;height:7px;border-radius:50%;display:inline-block;flex-shrink:0;background:#00c8ff;box-shadow:0 0 6px rgba(0,200,255,.45)}\
.ppe-terminal-title{color:var(--soc-text);font-size:12px;line-height:1.4;font-weight:600;letter-spacing:0;font-family:var(--airoha-font-ui);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;flex:1;min-width:0}\
.ppe-pause-button{min-width:72px;flex:0 0 auto;padding:4px 12px!important}\
.ppe-terminal-body{padding:10px 12px;overflow:auto;flex:1;min-width:0;width:100%;max-width:100%;min-height:200px;box-sizing:border-box;color:var(--soc-text)}\
.ppe-flow-content{width:100%;min-width:0;font-family:var(--airoha-font-mono);font-size:12px;line-height:1.5;font-variant-numeric:tabular-nums}\
.ppe-flow-section+.ppe-flow-section{margin-top:14px}\
.ppe-flow-summary{display:flex;align-items:baseline;gap:8px;flex-wrap:wrap;margin-bottom:6px}\
.ppe-flow-kind{font-weight:700}\
.ppe-flow-total{color:var(--soc-text)}\
.ppe-flow-meta,.ppe-flow-more,.ppe-flow-empty,.ppe-flow-footer{color:var(--soc-muted)}\
.ppe-flow-table-wrap{width:100%;max-width:100%;overflow-x:auto}\
.ppe-flow-table{width:100%;border-collapse:collapse;table-layout:fixed;font:inherit;color:var(--soc-text)}\
.ppe-flow-table th,.ppe-flow-table td{box-sizing:border-box;text-align:left;vertical-align:top;padding:5px 6px;border-bottom:1px solid var(--soc-border)}\
.ppe-flow-table th{color:var(--soc-muted);font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}\
.ppe-flow-table td{white-space:normal;overflow-wrap:anywhere;word-break:break-word}\
.ppe-flow-more,.ppe-flow-empty{padding:6px}\
.ppe-flow-footer{margin-top:12px}\
.ppe-gauge-row{display:flex;gap:10px;flex-wrap:wrap;margin:0 0 12px}\
.ppe-gauge-card{flex:1 1 120px;min-width:120px;background:var(--soc-card-bg);border:1px solid var(--soc-border);border-radius:8px;padding:10px 12px;text-align:center}\
.ppe-gauge-label{font-size:10px;letter-spacing:.5px;text-transform:uppercase;color:var(--soc-muted);font-weight:600;font-family:var(--airoha-font-ui)}\
.ppe-gauge-num{font-size:26px;font-weight:700;line-height:1.3;font-family:var(--airoha-font-mono);font-variant-numeric:tabular-nums;color:var(--soc-text)}\
.ppe-gauge-sub{font-size:10px;color:var(--soc-muted);font-family:var(--airoha-font-ui)}\
@media(max-width:700px){.ppe-flow-table colgroup,.ppe-flow-table thead{display:none}.ppe-flow-table,.ppe-flow-table tbody{display:block;width:100%}.ppe-flow-table tr{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px 10px;padding:8px 0;border-bottom:1px solid var(--soc-border)}.ppe-flow-table td{display:block;width:auto!important;min-width:0;padding:0;border:0}.ppe-flow-table td:before{content:attr(data-label);display:block;margin-bottom:2px;color:var(--soc-muted);font-size:10px;font-weight:600}.ppe-flow-table td.ppe-flow-wide{grid-column:1/-1}}\
';

function isDarkMode() {
	var els = [document.body, document.querySelector('.main-content'), document.querySelector('#maincontent'), document.querySelector('.cbi-map')];
	for (var i = 0; i < els.length; i++) {
		if (!els[i]) continue;
		var bg = window.getComputedStyle(els[i]).backgroundColor;
		var m = bg.match(/\d+/g);
		if (m && m.length >= 3) {
			var a = m.length >= 4 ? parseFloat(m[3]) : 1;
			if (a < 0.1) continue;
			var lum = (parseInt(m[0]) * 299 + parseInt(m[1]) * 587 + parseInt(m[2]) * 114) / 1000;
			return lum < 128;
		}
	}
	var sheets = document.querySelectorAll('link[href*="dark"], link[href*="glass"]');
	return sheets.length > 0;
}

var _lastDarkMode = null;

function injectCSS() {
	var el = document.getElementById('soc-theme-css');
	if (!el) { el = document.createElement('style'); el.id = 'soc-theme-css'; document.head.appendChild(el); }
	var dark = isDarkMode();
	if (dark === _lastDarkMode) return;
	_lastDarkMode = dark;
	var vars = dark
		? ':root{--soc-card-bg:#1e1e1e;--soc-border:#333;--soc-muted:#999;--soc-text:#e0e0e0;--soc-bar-track:#333}'
		: ':root{--soc-card-bg:#fff;--soc-border:#d0d0d0;--soc-muted:#666;--soc-text:#222;--soc-bar-track:#e0e0e0}';
	el.textContent = themeCSS + vars;
}

/* ── Existing Helpers ── */
function fmtK(n) {
	if (!n || n === 0) return '0';
	if (n >= 1e6) return (n / 1e6).toFixed(1) + 'M';
	if (n >= 1e3) return (n / 1e3).toFixed(1) + 'K';
	return n.toString();
}

function calcTotalMem(regions) {
	var t = 0;
	(regions || []).forEach(function(r) {
		var m = (r.size || '').match(/(\d+)\s*(KiB|MiB|GiB)/i);
		if (m) { var s = parseInt(m[1]); var u = m[2][0].toUpperCase(); t += u === 'G' ? s*1048576 : u === 'M' ? s*1024 : s; }
	});
	return t >= 1024 ? (t/1024).toFixed(0)+' MiB' : t+' KiB';
}

function pleHealth(free) {
	if (typeof free !== 'number' || free < 0) return { text: 'N/A', color: '#888' };
	if (free >= 1000000) return { text: '\u6b63\u5e38', color: '#4caf50' };
	if (free >=  100000) return { text: '\u8b66\u544a', color: '#ff9800' };
	return { text: '\u5371\u9669', color: '#f44336' };
}

function formatPleCount(free) {
	if (typeof free !== 'number' || free < 0) return '—';
	if (free >= 1000000) return (free/1000000).toFixed(1) + 'M';
	if (free >= 1000)    return Math.round(free/1000) + 'K';
	return free + '';
}

/* ── PPE Panels ── */
function renderPpePanel(label, labelColor, stateLabel, stateClass, entries, total, showNew) {
	var rows = [
		E('tr', { 'class': 'tr cbi-section-table-titles' }, [
			E('th', { 'class': 'th', 'style': 'width:55px' }, _('Index')),
			E('th', { 'class': 'th', 'style': 'width:45px' }, _('State')),
			E('th', { 'class': 'th', 'style': 'width:65px' }, _('Type')),
			E('th', { 'class': 'th' }, _('Original'))
		].concat(showNew ? [ E('th', { 'class': 'th' }, _('Translated')) ] : []))
	];

	(entries || []).forEach(function(e) {
		rows.push(E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td', 'style': 'font-size:11px;font-family:monospace' }, e.index||'-'),
			E('td', { 'class': 'td' }, E('span', { 'class': stateClass, 'style': 'font-size:10px' }, stateLabel)),
			E('td', { 'class': 'td', 'style': 'font-size:11px' }, (e.type||'').trim()),
			E('td', { 'class': 'td', 'style': 'font-size:11px;font-family:monospace;word-break:break-all' }, e.orig||'-')
		].concat(showNew ? [
			E('td', { 'class': 'td', 'style': 'font-size:11px;font-family:monospace;word-break:break-all' }, e.new_flow||'-')
		] : [])));
	});

	if (!entries || entries.length === 0) {
		rows.push(E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td soc-muted', 'colspan': showNew ? '5' : '4', 'style': 'text-align:center;padding:12px' }, _('No entries'))
		]));
	}

	var countText = total + ' entries' + (total > 25 ? ' (showing 25)' : '');
	return E('div', { 'style': 'flex:1;min-width:0' }, [
		E('div', { 'style': 'display:flex;align-items:baseline;gap:8px;margin-bottom:6px' }, [
			E('span', { 'style': 'font-weight:700;font-size:13px;color:'+labelColor }, label),
			E('span', { 'class': 'soc-muted', 'style': 'font-size:11px', 'id': 'ppe-count-'+(showNew?'bnd':'unb') }, countText)
		]),
		E('div', { 'style': 'overflow-x:auto' }, [
			E('table', { 'class': 'table', 'id': 'ppe-table-'+(showNew?'bnd':'unb'), 'style': 'font-size:11px' }, rows)
		])
	]);
}

function renderPpePanels(ppe) {
	var bnd = ppe.bnd || { total: 0, entries: [] };
	var unb = ppe.unb || { total: 0, entries: [] };
	return E('div', { 'style': 'display:flex;gap:16px;align-items:flex-start' }, [
		renderPpePanel('BND — Hardware Offloaded', '#00c8ff', 'BND', 'label-success', bnd.entries, bnd.total, true),
		renderPpePanel('UNB — Pending / Learning', '#4caf50', 'UNB', '', unb.entries, unb.total, false)
	]);
}

function updatePpePanels(ppe) {
	var bnd = ppe.bnd || { total: 0, entries: [] };
	var unb = ppe.unb || { total: 0, entries: [] };

	function refreshPanel(tableId, countId, entries, total, showNew, stateLabel, stateClass) {
		var el = document.getElementById(countId);
		if (el) el.textContent = total + ' entries' + (total > 25 ? ' (showing 25)' : '');
		var tb = document.getElementById(tableId);
		if (!tb) return;
		while (tb.rows.length > 1) tb.deleteRow(1);
		if (!entries || entries.length === 0) {
			var row = tb.insertRow(-1); row.className = 'tr';
			var cell = row.insertCell(-1); cell.className = 'td soc-muted';
			cell.colSpan = showNew ? 5 : 4;
			cell.style.textAlign = 'center'; cell.style.padding = '12px';
			cell.textContent = 'No entries';
			return;
		}
		entries.forEach(function(e) {
			var row = tb.insertRow(-1); row.className = 'tr';
			var c1 = row.insertCell(-1); c1.className='td'; c1.style='font-size:11px;font-family:monospace'; c1.textContent=e.index||'-';
			var c2 = row.insertCell(-1); c2.className='td';
			var badge = document.createElement('span');
			if (stateClass) badge.className = stateClass;
			badge.style.fontSize = '10px';
			badge.textContent = stateLabel;
			c2.appendChild(badge);
			var c3 = row.insertCell(-1); c3.className='td'; c3.style='font-size:11px'; c3.textContent=(e.type||'').trim();
			var c4 = row.insertCell(-1); c4.className='td'; c4.style='font-size:11px;font-family:monospace;word-break:break-all'; c4.textContent=e.orig||'-';
			if (showNew) { var c5=row.insertCell(-1); c5.className='td'; c5.style='font-size:11px;font-family:monospace;word-break:break-all'; c5.textContent=e.new_flow||'-'; }
		});
	}

	refreshPanel('ppe-table-bnd', 'ppe-count-bnd', bnd.entries, bnd.total, true, 'BND', 'label-success');
	refreshPanel('ppe-table-unb', 'ppe-count-unb', unb.entries, unb.total, false, 'UNB', '');
}

/* ── PPE Terminal Panel ── */
function renderPpeFlowTable(entries, accent) {
	var headers = ['Index', 'State', 'Type', 'Original Flow', 'New Flow', 'Ethernet'];
	var rows = (entries || []).map(function(e) {
		var type = ((e.type || '') + (e.proto ? ' ' + e.proto : '')).trim() || '-';
		var typeColor = (e.type || '').indexOf('IPv6') >= 0 ? '#9c27b0' : '#999';
		var stateColor = (e.state === 'BND' || e.state === 'BIND') ? '#00c8ff' : '#ff9800';
		return E('tr', { 'class': 'ppe-flow-row' }, [
			E('td', { 'data-label': headers[0], 'style': 'color:#777' }, e.index || '????'),
			E('td', { 'data-label': headers[1], 'style': 'color:' + stateColor }, e.state || '-'),
			E('td', { 'data-label': headers[2], 'style': 'color:' + typeColor }, type),
			E('td', { 'class': 'ppe-flow-wide', 'data-label': headers[3], 'style': 'color:' + accent }, e.orig || '-'),
			E('td', { 'class': 'ppe-flow-wide', 'data-label': headers[4], 'style': 'color:var(--soc-muted)' }, e.new_flow || '-'),
			E('td', { 'class': 'ppe-flow-wide', 'data-label': headers[5], 'style': 'color:#999' }, e.eth || '-')
		]);
	});

	return E('div', { 'class': 'ppe-flow-table-wrap' }, [
		E('table', { 'class': 'ppe-flow-table' }, [
			E('colgroup', {}, [
				E('col', { 'style': 'width:7%' }),
				E('col', { 'style': 'width:7%' }),
				E('col', { 'style': 'width:10%' }),
				E('col', { 'style': 'width:28%' }),
				E('col', { 'style': 'width:28%' }),
				E('col', { 'style': 'width:20%' })
			]),
			E('thead', {}, [
				E('tr', {}, headers.map(function(header) { return E('th', {}, header); }))
			]),
			E('tbody', {}, rows)
		])
	]);
}

function renderPpeFlowSection(name, accent, stats, showIpCounts) {
	stats = stats || {};
	var total = stats.total || 0;
	var entries = Array.isArray(stats.entries) ? stats.entries : [];
	var summary = [
		E('span', { 'class': 'ppe-flow-kind', 'style': 'color:' + accent }, '\u25a0 ' + name),
		E('span', { 'class': 'ppe-flow-total' }, total + ' flows')
	];
	if (showIpCounts) summary.push(E('span', { 'class': 'ppe-flow-meta' }, '(v4:' + (stats.ipv4 || 0) + ' v6:' + (stats.ipv6 || 0) + ')'));

	var content = [E('div', { 'class': 'ppe-flow-summary' }, summary)];
	if (entries.length) {
		content.push(renderPpeFlowTable(entries, accent));
		if (total > entries.length) content.push(E('div', { 'class': 'ppe-flow-more' }, '+' + (total - entries.length) + ' more'));
	} else {
		content.push(E('div', { 'class': 'ppe-flow-empty' }, 'no entries'));
	}

	return E('div', { 'class': 'ppe-flow-section' }, content);
}

function ppeGaugeState(counter, delta) {
	if (!counter && !delta) return { color: '#d0021b', tag: 'PPE 未跑流量（查 nas0_X 绑定）' };
	if (!delta)             return { color: '#f5a623', tag: '本轮无新流' };
	return { color: '#00c8ff', tag: '卸载活跃' };
}

function renderPpeGaugeRow(ppe) {
	var counter = ppe.foe_counter || 0;
	var delta = ppe.foe_delta || 0;
	var st = ppeGaugeState(counter, delta);
	return E('div', { 'class': 'ppe-gauge-row' }, [
		E('div', { 'class': 'ppe-gauge-card' }, [
			E('div', { 'class': 'ppe-gauge-label' }, 'hw_nat 流量计数'),
			E('div', { 'class': 'ppe-gauge-num', 'style': 'color:' + st.color }, String(counter)),
			E('div', { 'class': 'ppe-gauge-sub' }, st.tag)
		]),
		E('div', { 'class': 'ppe-gauge-card' }, [
			E('div', { 'class': 'ppe-gauge-label' }, '本轮增量 (5s)'),
			E('div', { 'class': 'ppe-gauge-num', 'style': 'color:' + st.color }, '+' + delta),
			E('div', { 'class': 'ppe-gauge-sub' }, 'FOE 新建流')
		])
	]);
}

function renderPpeTerminalBody(ppe) {
	ppe = ppe || {};
	return E('div', { 'class': 'ppe-flow-content' }, [
		E('div', { 'class': 'ppe-flow-summary' }, [
			E('span', { 'class': 'ppe-flow-kind', 'style': 'color:#00c8ff' }, 'PPE FLOW MONITOR'),
			E('span', { 'class': 'ppe-flow-meta' }, '\u00b7 live refresh 5s')
		]),
		renderPpeGaugeRow(ppe),
		(ppe.vendor ? E('div', { 'class': 'ppe-flow-footer' },
			'厂商栈不导出逐条 FOE 流表（真实流表需 hw_nat -g + hwnat_debug）') : E('span', {}, '')),
		renderPpeFlowSection('BND', '#00c8ff', ppe.bnd, true),
		renderPpeFlowSection('UNB', '#ff9800', ppe.unb, false),
		E('div', { 'class': 'ppe-flow-footer' }, 'Updated automatically every 5 seconds')
	]);
}

function renderPpeTerminal(ppe, pauseButton) {
	var bar = E('div', { 'class': 'ppe-terminal-bar' }, [
		E('span', { 'class': 'ppe-terminal-dot' }),
		E('span', { 'class': 'ppe-terminal-title' }, 'PPE 流量监控'),
		pauseButton
	]);
	var body = E('div', { 'class': 'ppe-terminal-body', 'id': 'ppe-terminal-body' }, renderPpeTerminalBody(ppe));
	return E('div', { 'class': 'ppe-terminal' }, [ bar, body ]);
}

/* ── Compass Math ── */
function arcPt(cx, cy, r, deg) {
	var rad = deg * Math.PI / 180;
	return [cx + r * Math.cos(rad), cy + r * Math.sin(rad)];
}

function arcPath(cx, cy, r, startDeg, endDeg) {
	var s = arcPt(cx, cy, r, startDeg);
	var e = arcPt(cx, cy, r, endDeg);
	var span = endDeg - startDeg;
	if (span < 0) span += 360;
	var large = span > 180 ? 1 : 0;
	return 'M '+s[0].toFixed(1)+' '+s[1].toFixed(1)+
	       ' A '+r+' '+r+' 0 '+large+' 1 '+
	       e[0].toFixed(1)+' '+e[1].toFixed(1);
}

function needleTip(latencyMs) {
	// Full west arc 120°→240° (120° sweep). Log scale so low-latency range is sensitive.
	// 0ms = 120° (lower-left, good), 100ms = 240° (upper-left, bad/near north)
	var clamped = Math.min(Math.max(latencyMs||0, 0), 100);
	var logPct = Math.log(clamped + 1) / Math.log(101); // 0→0, 100ms→1
	var deg = 120 + logPct * 120;
	var rad = deg * Math.PI / 180;
	return [150 + 75 * Math.cos(rad), 150 + 75 * Math.sin(rad)];
}

function latencyColor(ms) {
	if (ms <= 60) return '#00cc44';
	if (ms <= 100) return '#f5a623';
	return '#d0021b';
}

/* ── Conflict Alerts ── */
function translateAlertMsg(msg) {
	var t = _(msg);
	if (t !== msg) return t;
	var m = msg.match(/^([^(]+)\s*\(([^)]+)\)\s*(.*)$/);
	if (m) {
		var template = m[1].trim() + '. ' + m[3].trim();
		template = template.replace(/\.\s*\./g, '.');
		var tt = _(template);
		if (tt !== template) {
			var firstPeriod = tt.indexOf('。');
			if (firstPeriod === -1) firstPeriod = tt.indexOf('.');
			if (firstPeriod !== -1) {
				return tt.substring(0, firstPeriod) + ' (' + m[2] + ')' + tt.substring(firstPeriod);
			}
		}
	}
	return msg;
}

function renderConflictAlerts(alertData) {
	var alerts = (alertData && Array.isArray(alertData.alerts)) ? alertData.alerts : [];
	if (!alerts.length) return E('div', { 'id': 'conflict-alerts' });
	var items = alerts.map(function(a) {
		var isErr = a.severity === 'error';
		return E('div', { 'class': 'alert-item ' + (isErr ? 'alert-error' : 'alert-warning') }, [
			E('span', { 'class': 'alert-icon' }, isErr ? '\u26A0' : '\u26A1'),
			E('div', {}, [
				E('div', { 'class': 'alert-title' }, _(a.title || '')),
				E('div', { 'class': 'alert-msg' }, translateAlertMsg(a.message || ''))
			])
		]);
	});
	return E('div', { 'id': 'conflict-alerts', 'class': 'alert-wrap' }, items);
}

/* ── HW Buffer Health (replaces SQM — NPU traffic bypasses qdisc entirely) ── */
function hwBufferState(fe, ppe, mode) {
	fe = fe || {}; ppe = ppe || {}; mode = mode || 'router';

	// PSE port drops: cumulative across all internal ports (0-9).
	// These include CDM/PPE internal paths that drop normally — not a reliable
	// congestion signal on their own. Track for display only.
	var ports = Array.isArray(fe.pse_ports) ? fe.pse_ports : [];
	var pseDrops = 0;
	ports.forEach(function(p) { pseDrops += (p.drops || 0); });

	// CDM HW-forwarding drops — frames the NPU forwarded that CDM couldn't accept.
	// More sensitive than GDM TX drops (which only fire at wire-level jam) and
	// directly reflects NPU path congestion.
	var cdmHwfDrops = ((fe.cdm1||{}).rx_hwf_drop||0) + ((fe.cdm2||{}).rx_hwf_drop||0);

	// Delta since last poll — null on first call (baseline only, no alarm)
	var pseDelta    = (_prevPseDrops    !== null && pseDrops    >= _prevPseDrops)    ? (pseDrops    - _prevPseDrops)    : 0;
	var cdmHwfDelta = (_prevCdmHwfDrops !== null && cdmHwfDrops >= _prevCdmHwfDrops) ? (cdmHwfDrops - _prevCdmHwfDrops) : 0;
	_prevPseDrops    = pseDrops;
	_prevCdmHwfDrops = cdmHwfDrops;

	// DROPPING on CDM HW-forwarding drops or very high PSE bursts (>200/poll).
	var activeDrop = cdmHwfDelta > 0 || pseDelta > 200;

	// PPE offload efficiency — BND/(BND+UNB). Shown in subtitle for info only.
	// LOW OFFLOAD state removed: low BND% when idle is expected, not a problem.
	var ppeBound = (ppe.bnd || {}).total || 0;
	var ppeUnb   = (ppe.unb || {}).total || 0;
	var ppeTotal = ppeBound + ppeUnb;
	var ppePct   = ppeTotal > 0 ? Math.round(ppeBound / ppeTotal * 100) : 0;

	var color = activeDrop ? '#f5a623' : '#00cc44';
	return {
		pseDrops: pseDrops, cdmHwfDrops: cdmHwfDrops, pseDelta: pseDelta, cdmHwfDelta: cdmHwfDelta,
		activeDrop: activeDrop,
		ppeBound: ppeBound, ppeTotal: ppeTotal, ppePct: ppePct,
		color: color, pulsing: activeDrop
	};
}

/* ── Compass SVG ── */
function compassState(bypass, hwBuf, jitter, wan) {
	bypass = bypass || {}; hwBuf = hwBuf || {}; jitter = jitter || {};
	wan = wan || {};

	var npuActive = bypass.npu_active  === true;
	var hwEnabled = bypass.hw_offload_enabled === true;
	var cpuPct    = bypass.cpu_pct  || 0;
	var wanMbps   = bypass.wan_mbps || 0;

	var latMs = jitter.last_ping || 0;
	var errCount = (wan.rx_errors||0) + (wan.tx_errors||0);
	var eastAlarm = errCount > 0;

	return {
		npuActive:npuActive, hwEnabled:hwEnabled, cpuPct:cpuPct, wanMbps:wanMbps,
		hwBuf:hwBuf,
		latMs:latMs, errCount:errCount, eastAlarm:eastAlarm,
		latColor:latencyColor(latMs),
		eastColor: eastAlarm ? '#d0021b' : '#00cc44'
	};
}

function buildCompassSVG(cs, mode, ppe) {
	var errCount = cs.errCount || 0;
	var hb = cs.hwBuf || {};
	var bufDelta = (hb.pseDelta || 0) + (hb.cdmHwfDelta || 0);
	// Bars show anomaly intensity: idle/healthy stays empty, more errors/drops fill more.
	var integrityPct = errCount > 0 ? Math.min(100, Math.max(6, Math.round(errCount / 10 * 100))) : 0;
	var bufferPct = bufDelta > 0 ? Math.min(100, Math.max(6, Math.round(bufDelta / 200 * 100))) : 0;
	var integrityColor = errCount > 0 ? (cs.eastColor || '#d0021b') : '#00cc44';
	var bufferColor = bufDelta > 0 ? (hb.color || '#f5a623') : '#00cc44';
	return _barGaugeHTML({
		title: '健康度',
		sub: '完整性 / 硬件缓冲',
		rows: [
			{ label: 'errors', pct: integrityPct, color: integrityColor, val: String(errCount) },
			{ label: 'drops', pct: bufferPct, color: bufferColor, val: String(bufDelta), pulse: !!(hb.pulsing && bufferPct > 0) }
		]
	});
}

function updateCompassSVG(cs, mode, ppe) {
	var wrap = document.getElementById('compass-svg-wrap');
	if (wrap) wrap.innerHTML = buildCompassSVG(cs, mode, ppe);
}

/* ── Horizontal Bar Gauge (shared builder) ── */
function _cpuLoadColor(pct) {
	return pct <= 60 ? '#00cc44' : (pct <= 85 ? '#f5a623' : '#d0021b');
}
function _barGaugeHTML(cfg) {
	var rows = cfg.rows || [];
	var h = '';
	for (var i = 0; i < rows.length; i++) {
		var r = rows[i];
		h += '<div class="lg-row">'
		   +   '<div class="lg-head">'
		   +     (rows.length > 1 && r.label ? '<span class="lg-label">' + r.label + '</span>' : '')
		   +     '<span class="lg-val" style="color:' + r.color + '">' + r.val + '</span>'
		   +   '</div>'
		   +   '<div class="lg-track"><div class="lg-fill" style="width:' + Math.max(0, Math.min(100, r.pct || 0)) + '%;background:' + r.color + (r.pulse ? ';animation:sqm-pulse 1.5s ease-in-out infinite' : '') + '"></div></div>'
		   + '</div>';
	}
	return '<div class="lg-card">'
	     + '<div class="lg-card-title">' + cfg.title + '</div>'
	     + h
	     + (cfg.sub ? '<div class="lg-sub">' + cfg.sub + '</div>' : '')
	     + '</div>';
}

/* ── Split CPU/NPU Share Gauges ── */
function _cnPpeRingStyle(ppe, ti) {
	var ple = (ti && typeof ti.ple_free === 'number') ? ti.ple_free : -1;
	if (ple >= 0 && ple < 100000) return { style: 'filter:blur(6px);opacity:0.85', color: '#f44336' };
	if (ple >= 0 && ple < 1000000) return { style: 'filter:blur(5px);opacity:0.7', color: '#ff9800' };
	var bnd = (ppe && ppe.bnd) ? (ppe.bnd.total || 0) : 0;
	if (bnd === 0) return { style: 'opacity:0', color: '#00c8ff' };
	var intensity = Math.min(1, bnd / 100);
	return { style: 'filter:blur(' + (3 + intensity * 6).toFixed(1) + 'px);opacity:' + (0.5 + intensity * 0.45).toFixed(2), color: '#00c8ff' };
}

function _sharePctData(cs, ppe) {
	var bnd = (ppe && ppe.bnd) ? (ppe.bnd.total || 0) : 0;
	var unb = (ppe && ppe.unb) ? (ppe.unb.total || 0) : 0;
	var total = bnd + unb;
	return {
		cpuPct: Math.max(0, Math.min(100, cs.cpuPct || 0)),
		npuPct: total > 0 ? Math.round(bnd / total * 100) : 0,
		bnd: bnd,
		unb: unb,
		total: total
	};
}

function buildShareGaugeSVG(id, title, pct, color, sub, ring) {
	var p = Math.max(0, Math.min(100, pct || 0));
	return _barGaugeHTML({
		title: title,
		sub: sub,
		rows: [{
			pct: p,
			color: (title === 'CPU 占比') ? _cpuLoadColor(p) : color,
			val: p + '%'
		}]
	});
}

function buildCpuShareSVG(cs, ppe) {
	var d = _sharePctData(cs, ppe);
	return buildShareGaugeSVG('cpu-share', 'CPU 占比', d.cpuPct, '#ffe066', '实时负载', null);
}

function buildNpuShareSVG(cs, ppe, ti) {
	ppe = ppe || {};
	var bnd = ppe.bnd || {};
	var n4 = bnd.ipv4 || 0;
	var n6 = bnd.ipv6 || 0;
	var max = Math.max(8, n4, n6);
	return _barGaugeHTML({
		title: 'IP 卸载',
		rows: [
			{ label: 'IPv4', pct: n4 / max * 100, color: '#00c8ff', val: String(n4) },
			{ label: 'IPv6', pct: n6 / max * 100, color: '#9c27b0', val: String(n6) }
		]
	});
}

function buildLatencyGaugeSVG(cs, jitter) {
	jitter = jitter || {};
	var lat = Math.max(0, cs.latMs || 0);
	var pct = lat > 0 ? Math.min(100, Math.round(lat / 120 * 100)) : 0;
	var color = lat > 0 ? cs.latColor : '#888';
	var value = lat > 0 ? lat.toFixed(1) : '--';
	var sub = 'Jitter ' + ((jitter.jitter || 0).toFixed ? (jitter.jitter || 0).toFixed(1) : (jitter.jitter || 0)) + 'ms';
	return _barGaugeHTML({
		title: '延迟',
		sub: sub,
		rows: [{ pct: pct, color: color, val: value !== '--' ? value + ' ms' : value }]
	});
}

function updateLatencyGaugeSVG(cs, jitter) {
	var lat = document.getElementById('latency-svg-wrap');
	if (lat) lat.innerHTML = buildLatencyGaugeSVG(cs, jitter);
}

function updateCpuNpuShareSVG(cs, ppe, ti) {
	var cpu = document.getElementById('cpu-share-svg-wrap');
	if (cpu) cpu.innerHTML = buildCpuShareSVG(cs, ppe);
	var npu = document.getElementById('npu-share-svg-wrap');
	if (npu) npu.innerHTML = buildNpuShareSVG(cs, ppe, ti);
}

/* ── Ethernet Port Horizontal Bar Gauges ── */
function _ethLabel(iface) {
	var m = { wan:'WAN', lan1:'LAN 1', lan2:'LAN 2', lan3:'LAN 3', lan4:'LAN 4' };
	return m[iface] || iface.toUpperCase();
}
function _ethSpeed(speed) {
	if (!speed || speed <= 0) return 'NO LINK';
	if (speed >= 10000) return '10G';
	if (speed >= 5000)  return '5G';
	if (speed >= 2500)  return '2.5G';
	if (speed >= 1000)  return '1G';
	if (speed >= 100)   return '100M';
	return speed + 'M';
}
function _ethFmt(mbps) {
	if (mbps >= 100) return mbps.toFixed(0);
	if (mbps >= 10)  return mbps.toFixed(1);
	return mbps.toFixed(2);
}

function buildEthPortSVG(port, txMbps, rxMbps, ppe) {
	var iface    = port.iface || '';
	var isWan    = (iface === 'wan');
	var up       = !!port.up;
	var maxSc    = _maxEthMbps[iface] || 100;
	var barW     = 140;
	var txPct    = up ? Math.min(1, txMbps / maxSc) : 0;
	var rxPct    = up ? Math.min(1, rxMbps / maxSc) : 0;
	var txW      = (txPct * barW).toFixed(1);
	var rxW      = (rxPct * barW).toFixed(1);
	var txVal    = up ? _ethFmt(txMbps) : '--';
	var rxVal    = up ? _ethFmt(rxMbps) : '--';
	var label    = _ethLabel(iface);
	var spLbl    = _ethSpeed(up ? (port.speed || 0) : 0);
	var portClr  = up ? (isWan ? '#00ffff' : '#00ff00') : '#555';
	var dimOp    = up ? '1' : '0.4';
	// Footer: WAN shows total BND/UNB; LAN ports show per-port BND from bridge FDB match
	var footerTxt, footerClr;
	if (isWan) {
		if (up) {
			var bndTotal  = (ppe && ppe.bnd) ? (ppe.bnd.total || 0) : 0;
			var wiredBnd  = bndTotal;
			var unbTotal  = (ppe && ppe.unb) ? (ppe.unb.total || 0) : 0;
			var wiredUnb  = unbTotal;
			footerTxt = 'BND: ' + wiredBnd + '  UNB: ' + wiredUnb;
			footerClr = '#00c8ff';
		} else {
			footerTxt = '';
			footerClr = '#555';
		}
	} else {
		var portIdx  = {lan1:0, lan2:1, lan3:2, lan4:3}[iface];
		var bndPort  = (ppe && ppe.bnd && ppe.bnd.port_bnd) ? (ppe.bnd.port_bnd[portIdx] || 0) : 0;
		footerTxt = 'BND: ' + bndPort;
		footerClr = bndPort > 0 ? '#00c8ff' : '#555';
	}

	return '<svg viewBox="0 0 240 90" xmlns="http://www.w3.org/2000/svg" style="width:100%;display:block">' +
	'<rect x="1" y="1" width="238" height="88" rx="6" fill="none" stroke="#222222" stroke-width="2.5"/>' +
	'<rect x="3" y="3" width="234" height="84" rx="5" fill="var(--soc-card-bg)" stroke="var(--soc-border)" stroke-width="1"/>' +
	'<text x="16" y="16" fill="'+portClr+'" font-size="12" font-weight="700" font-family="monospace">'+label+'</text>' +
	'<text x="234" y="16" text-anchor="end" fill="'+portClr+'" font-size="10" font-family="monospace">'+spLbl+'</text>' +
	'<line x1="12" y1="21" x2="229" y2="21" stroke="#333" stroke-width="0.5"/>' +
	'<text x="12" y="35" fill="#00c8ff" font-size="9" font-family="monospace" letter-spacing="0" opacity="'+dimOp+'">TX</text>' +
	'<rect x="30" y="26" width="'+barW+'" height="13" rx="3" fill="#1e1e1e" opacity="'+dimOp+'"/>' +
	(txPct > 0 ? '<rect x="30" y="26" width="'+txW+'" height="13" rx="3" fill="#00c8ff" opacity="'+dimOp+'"/>' : '') +
	'<text x="218" y="35" text-anchor="end" fill="var(--soc-text)" font-size="10" font-weight="700" font-family="monospace" opacity="'+dimOp+'">'+txVal+'</text>' +
	'<text x="234" y="35" text-anchor="end" fill="var(--soc-muted)" font-size="7" font-family="monospace" opacity="'+dimOp+'">Mb</text>' +
	'<text x="12" y="59" fill="#ff6b35" font-size="9" font-family="monospace" letter-spacing="0" opacity="'+dimOp+'">RX</text>' +
	'<rect x="30" y="50" width="'+barW+'" height="13" rx="3" fill="#1e1e1e" opacity="'+dimOp+'"/>' +
	(rxPct > 0 ? '<rect x="30" y="50" width="'+rxW+'" height="13" rx="3" fill="#ff6b35" opacity="'+dimOp+'"/>' : '') +
	'<text x="218" y="59" text-anchor="end" fill="var(--soc-text)" font-size="10" font-weight="700" font-family="monospace" opacity="'+dimOp+'">'+rxVal+'</text>' +
	'<text x="234" y="59" text-anchor="end" fill="var(--soc-muted)" font-size="7" font-family="monospace" opacity="'+dimOp+'">Mb</text>' +
	'<text x="120" y="80" text-anchor="middle" fill="'+footerClr+'" font-size="7.5" font-family="monospace">'+footerTxt+'</text>' +
	'</svg>';
}

function updateEthPortSVG(port, txMbps, rxMbps, ppe) {
	var wrap = document.getElementById('eth-port-svg-' + port.iface);
	if (wrap) wrap.innerHTML = buildEthPortSVG(port, txMbps, rxMbps, ppe);
}

function buildEthGaugeRow(ethPorts, ppe) {
	var wrap = E('div', { 'class': 'eth-gauge-wrap', 'id': 'eth-gauge-wrap' });
	ethPorts.forEach(function(p) {
		var div = E('div', { 'id': 'eth-port-svg-' + p.iface, 'style': 'flex:1;min-width:140px' });
		div.innerHTML = buildEthPortSVG(p, 0, 0, ppe);
		wrap.appendChild(div);
	});
	return wrap;
}

/* ── Compass Data Cards ── */
function renderCompassCards(cs, bypass, jitter, wan, ppe) {
	wan=wan||{}; ppe=ppe||{};
	var bnd = (ppe.bnd || {}).total || 0;
	var unb = (ppe.unb || {}).total || 0;
	var total = bnd + unb;
	var ppePct = total > 0 ? Math.round(bnd / total * 100) : 0;
	var ppeColor = bnd > 0 ? '#00c8ff' : '#888';

	var eastVal = cs.eastAlarm ? cs.errCount+' '+_('ERROR')+(cs.errCount>1?'S':'') : _('CLEAN');
	var eastSub = 'RX errors: '+(wan.rx_errors||0)+'  TX errors: '+(wan.tx_errors||0);

	var hb = cs.hwBuf || {};
	var southVal   = hb.activeDrop ? _('DROPPING') : _('HEALTHY');
	var southColor = hb.color || '#00cc44';
	var southSub   = 'PSE Δ: '+hb.pseDelta+' CDM Δ: '+hb.cdmHwfDelta;

	function card(title, val, color, sub) {
		return E('div', { 'class': 'compass-card', 'style': '--compass-card-accent:'+color }, [
			E('div', { 'class': 'compass-card-title' }, title),
			E('div', { 'class': 'compass-card-value', 'style': 'color:'+color }, val),
			E('div', { 'class': 'compass-card-sub' }, sub)
		]);
	}

	return E('div', { 'class': 'compass-cards', 'id': 'compass-cards' }, [
		card('PPE 流表', bnd + ' BND', ppeColor, 'UNB: ' + unb + '  |  BND: ' + ppePct + '%'),
		card('完整性', eastVal, cs.eastColor, eastSub),
		card('硬件缓冲', southVal, southColor, southSub)
	]);
}

function updateCompassCards(cs, bypass, jitter, wan, ppe) {
	var cards = document.getElementById('compass-cards');
	if (!cards) return;
	var divs = cards.querySelectorAll('.compass-card');
	if (divs.length < 3) return;
	wan = wan || {}; ppe = ppe || {};
	function setCard(div, val, color, sub) {
		var v = div.querySelector('.compass-card-value');
		var s = div.querySelector('.compass-card-sub');
		div.style.setProperty('--compass-card-accent', color);
		if (v) { v.textContent = val; v.style.color = color; }
		if (s) s.textContent = sub;
	}
	var bnd = (ppe.bnd || {}).total || 0;
	var unb = (ppe.unb || {}).total || 0;
	var total = bnd + unb;
	var ppePct = total > 0 ? Math.round(bnd / total * 100) : 0;
	setCard(divs[0], bnd + ' BND', bnd > 0 ? '#00c8ff' : '#888', 'UNB: ' + unb + '  |  BND: ' + ppePct + '%');
	setCard(divs[1], cs.eastAlarm ? cs.errCount + ' ' + _('ERROR') + (cs.errCount > 1 ? 'S' : '') : _('CLEAN'),
		cs.eastColor, 'RX errors: ' + (wan.rx_errors || 0) + '  TX errors: ' + (wan.tx_errors || 0));
	var hb = cs.hwBuf || {};
	setCard(divs[2], hb.activeDrop ? _('DROPPING') : _('HEALTHY'), hb.color || '#00cc44',
		'PSE Δ: ' + hb.pseDelta + ' CDM Δ: ' + hb.cdmHwfDelta);
	var titles = ['PPE 流表', '完整性', '硬件缓冲'];
	for (var i = 0; i < 3; i++) { var t = divs[i].querySelector('.compass-card-title'); if (t) t.textContent = titles[i]; }
}

function _offloadEnabled(obj) {
	return obj && (obj.enabled === 1 || obj.enabled === true || obj.enabled === '1');
}

function _offloadCard(title, enabled, sub) {
	var color = enabled ? '#00cc44' : '#888';
	return E('div', { 'class': 'compass-card', 'style': '--compass-card-accent:' + color }, [
		E('div', { 'class': 'compass-card-title' }, title),
		E('div', { 'class': 'compass-card-value', 'style': 'color:' + color }, enabled ? _('Enabled') : _('Disabled')),
		E('div', { 'class': 'compass-card-sub' }, sub)
	]);
}

function renderOffloadStatusCards(mc, flow, gro) {
	return E('div', { 'class': 'compass-cards', 'id': 'offload-status-cards' }, [
		_offloadCard('组播硬件加速', _offloadEnabled(mc), 'hw_nat 组播卸载（NPU 页可切换）'),
		_offloadCard(_('HW Flow Offload'), _offloadEnabled(flow), 'hw_nat 引擎（FE FOE 表）'),
		_offloadCard('GRO 收包聚合', _offloadEnabled(gro), 'eth0-3 + PON WAN（ethtool 运行态）')
	]);
}

function updateOffloadStatusCards(mc, flow, gro) {
	var cards = document.getElementById('offload-status-cards');
	if (!cards) return;
	var fresh = renderOffloadStatusCards(mc, flow, gro);
	cards.innerHTML = fresh.innerHTML;
}

/* ══════════════════════════════════════════════════════════════════════
 * 卸载路径诊断 (2026-10-07 新增)
 *
 * 背景: 本页原先只画罗盘和图表, 从不解释「为什么 PPE 流表恒为 0」。
 *       后端 getNpuBypass 其实给出了可信的 path 字段(cpu/npu_idle/npu),
 *       真值来源是 **PPE bound 条数**而非 npu_loaded(后者只要 sysfs 有
 *       平台设备节点就报 true, 在本机是**假阳性** —— npu 根本没在 /proc/modules)。
 *
 * 本区块只把后端已有的真值翻译成人话, 不新增任何假数据、不做推断。
 * ══════════════════════════════════════════════════════════════════════ */

/* 从 bypass / ppe / status 三份快照推导诊断结论。
 * 每条结论 ok: true=通过 / false=未通过 / null=无法判定 */
function offloadDiagnosis(bypass, ppe, status) {
	bypass = bypass || {}; ppe = ppe || {}; status = status || {};

	var path = bypass.path || 'cpu';
	var bound = (ppe.bnd || {}).total || 0;
	var unb = (ppe.unb || {}).total || 0;
	var hwOn = bypass.hw_offload_enabled === true;
	var frameErr = !!(status && status.error);
	var vendor = !!(ppe && ppe.vendor);
	var foeActive = !!(ppe && (ppe.foe_active === 1 || ppe.foe_active === true));

	var checks = [];

	/* 1) 硬件卸载开关 —— 厂商栈看 hw_nat.ko 引擎, DSA 栈看 fw3 UCI */
	checks.push({
		name: _('硬件卸载开关'),
		ok: hwOn,
		text: hwOn
			? (vendor ? _('已开启 (hw_nat.ko 引擎已加载)')
			          : _('已开启 (firewall.flow_offloading_hw=1)'))
			: (vendor ? _('未开启 —— hw_nat.ko 未加载')
			          : _('未开启 —— 这是 PPE 流表为 0 的直接原因'))
	});

	/* 2) 厂商栈不导出逐条 FOE 表, 以 hwnat_bandwidth 的 per-MAC 字节计数增长为等价证据 */
	checks.push({
		name: vendor ? _('hw_nat 流量计数') : _('PPE 硬件流表'),
		ok: vendor ? (foeActive ? true : null) : (bound > 0),
		text: vendor
			? (foeActive ? _('计数持续增长 (+%d / 采样)；厂商栈不导出逐条 FOE 表').format((ppe && ppe.foe_delta) || 0)
			             : _('计数暂未增长 (空闲或 hw_nat 未加载)，无法判定'))
			: (bound > 0 ? _('已绑定 %d 条流').format(bound)
			             : _('0 条绑定流 (未绑定 %d 条)').format(unb))
	});

	/* 3) 当前转发路径 */
	var pathText = {
		npu:      vendor ? _('hw_nat 引擎就绪, 流量计数持续增长') : _('硬件卸载中 (NPU)'),
		npu_idle: vendor ? _('hw_nat 引擎就绪, 当前无计数增长 (空闲)') : _('开关已开, 但尚无流量进入硬件'),
		cpu:      vendor ? _('hw_nat 引擎未加载') : _('软件路径 (CPU)')
	}[path] || path;
	checks.push({
		name: _('当前转发路径'),
		ok: path === 'npu' ? true : (hwOn ? null : false),
		text: pathText
	});

	/* 4) Frame Engine —— 厂商栈由 hw_nat 引擎 + bitmap 提供等价真值 */
	checks.push({
		name: vendor ? _('帧引擎 (hw_nat)') : _('Frame Engine'),
		ok: frameErr ? false : true,
		text: frameErr
			? _('不可用 —— ') + String(status.error)
			: (vendor ? _('已就绪 —— ') + String((status && status.engine) || 'hw_nat')
			                + ' / bitmap ' + String((status && status.bitmap) || '-')
			                + ' / 计数 ' + String((status && status.foe_counter) || 0)
			          : _('可读'))
	});

	return { path: path, checks: checks, bound: bound, unb: unb, hwOn: hwOn };
}

/* 渲染诊断卡片 */
function renderOffloadDiagnosis(bypass, ppe, status) {
	var dg = offloadDiagnosis(bypass, ppe, status);
	var color = dg.path === 'npu' ? '#00cc44' : (dg.hwOn ? '#f5a623' : '#888');
	var val = dg.path === 'npu' ? _('HW OFFLOAD') : _('CPU PATH');

	var rows = dg.checks.map(function (c) {
		var mark = c.ok === true ? '\u2713' : (c.ok === null ? '?' : '\u2717');
		var col = c.ok === true ? '#00cc44' : (c.ok === null ? '#f5a623' : '#d0021b');
		return E('div', { 'style': 'display:flex;align-items:flex-start;gap:8px;padding:5px 0;' +
			'border-top:1px solid var(--soc-border);font-size:12px;line-height:1.5' }, [
			E('span', { 'style': 'color:' + col + ';font-weight:700;flex:0 0 14px;text-align:center' }, mark),
			E('div', { 'style': 'flex:1;min-width:0' }, [
				E('div', { 'style': 'font-weight:600' }, c.name),
				E('div', { 'class': 'soc-muted' }, c.text)
			])
		]);
	});

	var card = E('div', { 'class': 'compass-card', 'style': '--compass-card-accent:' + color }, [
		E('div', { 'class': 'compass-card-title' }, _('卸载路径诊断')),
		E('div', { 'style': 'display:flex;align-items:baseline;gap:10px;flex-wrap:wrap;margin:2px 0 4px' }, [
			E('span', { 'class': 'compass-card-value', 'style': 'color:' + color }, val),
			E('span', { 'class': 'soc-muted', 'style': 'font-size:12px' },
				(ppe && ppe.vendor)
					? _('厂商栈：以 hw_nat 引擎 + 流量计数为真值')
					: _('NPU 是否真正参与转发 —— 以 PPE 硬件流表为唯一真值'))
		])
	]);
	rows.forEach(function (r) { card.appendChild(r); });

	return E('div', { 'id': 'offload-diagnosis', 'style': 'margin-bottom:10px' }, [ card ]);
}

function updateOffloadDiagnosis(bypass, ppe, status) {
	var host = document.getElementById('offload-diagnosis');
	if (!host) return;
	var fresh = renderOffloadDiagnosis(bypass, ppe, status);
	host.innerHTML = '';
	host.appendChild(fresh);
}

/* ── Main View ── */
return view.extend({
	load: function() {
		// Progressive rendering: don't block on RPC calls, let the page render immediately
		return Promise.resolve([]);
	},

	render: function(data) {
		data = data || [];
		injectCSS();
		var st=data[0]||{}, ppe=data[1]||{}, ti=data[2]||{}, fe=data[3]||{};
		var vo=data[4]||{}, bypass=data[5]||{}, wan=data[6]||{};
		var jitter=data[7]||{}, alertData=data[8]||{}, bridge=data[9]||{};
		var flo=data[10]||{}, ppo=data[11]||{}, eth=data[12]||{};
		var mode = 'router';
		var ppeTablePaused = false;
		var latestPpe = ppe;

		function updatePpeTerminal(ppeSnapshot) {
			var body = document.getElementById('ppe-terminal-body');
			if (!body) return;
			body.innerHTML = '';
			body.appendChild(renderPpeTerminalBody(ppeSnapshot));
		}

		var ppePauseButton = E('button', {
			'type': 'button',
			'class': 'cbi-button cbi-button-neutral ppe-pause-button',
			'title': _('Pause'),
			'aria-pressed': 'false',
			'click': function(ev) {
				ppeTablePaused = !ppeTablePaused;
				var label = ppeTablePaused ? _('Resume') : _('Pause');
				ev.currentTarget.textContent = label;
				ev.currentTarget.title = label;
				ev.currentTarget.setAttribute('aria-pressed', ppeTablePaused ? 'true' : 'false');
				ev.currentTarget.className = 'cbi-button ' +
					(ppeTablePaused ? 'cbi-button-action' : 'cbi-button-neutral') +
					' ppe-pause-button';
				if (!ppeTablePaused) updatePpeTerminal(latestPpe);
			}
		}, _('Pause'));

		var hwBuf = hwBufferState(fe, ppe, mode);
		var cs = compassState(bypass, hwBuf, jitter, wan);

		// Compass SVG container — tachometer is embedded inside (innerHTML so we can update by element ID)
		var compassSvgWrap = E('div', { 'class': 'compass-svg-wrap compass-gauge-wrap', 'id': 'compass-svg-wrap' });
		compassSvgWrap.innerHTML = buildCompassSVG(cs, mode, ppe);

		var cpuWrap = E('div', { 'id': 'cpu-share-svg-wrap', 'class': 'compass-gauge-wrap' });
		cpuWrap.innerHTML = buildCpuShareSVG(cs, ppe);
		var npuWrap = E('div', { 'id': 'npu-share-svg-wrap', 'class': 'compass-gauge-wrap' });
		npuWrap.innerHTML = buildNpuShareSVG(cs, ppe, ti);
		var latencyWrap = E('div', { 'id': 'latency-svg-wrap', 'class': 'compass-gauge-wrap' });
		latencyWrap.innerHTML = buildLatencyGaugeSVG(cs, jitter);

		var view = E('div',{'class':'cbi-map flowsense-dashboard'},[
			E('h2',{},_('Airoha FlowSense')),

			// Conflict alerts
			renderConflictAlerts(alertData),

			// Offload Monitor
			E('div',{'class':'cbi-section'},[
				// Gauges: CPU share, NPU share, latency, health compass
				E('div', { 'class': 'compass-wrap' }, [
					cpuWrap,
					npuWrap,
					latencyWrap,
					compassSvgWrap
				]),
				renderCompassCards(cs, bypass, jitter, wan, ppe),
				renderOffloadStatusCards(vo, flo, ppo),
				/* 卸载路径诊断 —— 明确解释 PPE 流表为 0 的原因 (2026-10-07) */
				renderOffloadDiagnosis(bypass, ppe, fe),
				// Ethernet port gauges row
				buildEthGaugeRow((eth && Array.isArray(eth.ports)) ? eth.ports : [], ppe),
				E('div',{'style':'margin-top:12px'}, renderPpeTerminal(ppe, ppePauseButton))
			]),
		]);

		// Data fetch + DOM update function — called immediately and via poll
		var fetchData = L.bind(function() {
			return callGetOverview().then(L.bind(function(overview) {
				overview = overview || {};
				var d = [
					overview.status, overview.ppe, overview.token, overview.frame,
					overview.multicast, overview.bypass, overview.wan, overview.jitter,
					overview.alerts, overview.bridge, overview.flow, overview.gro,
					overview.eth
				];
				injectCSS();
				var st=d[0]||{}, ppe=d[1]||{}, ti=d[2]||{}, fe=d[3]||{};
				var vo=d[4]||{}, bypass=d[5]||{}, wan=d[6]||{};
				var jitter=d[7]||{}, alertData=d[8]||{}, bridge=d[9]||{};
				var flo=d[10]||{}, ppo=d[11]||{}, eth=d[12]||{};
				var mode = 'router';
				latestPpe = ppe;

				// Compass update (tachometer embedded inside compass)
				var hwBuf = hwBufferState(fe, ppe, mode);
				var cs = compassState(bypass, hwBuf, jitter, wan);
				updateCompassSVG(cs, mode, ppe);
				updateCompassCards(cs, bypass, jitter, wan, ppe);
				updateOffloadStatusCards(vo, flo, ppo);
				updateOffloadDiagnosis(bypass, ppe, fe);

				// CPU, NPU and latency gauges
				updateCpuNpuShareSVG(cs, ppe, ti);
				updateLatencyGaugeSVG(cs, jitter);

				// Conflict alerts
				var alertWrap = document.getElementById('conflict-alerts');
				if (alertWrap) {
					var fresh = renderConflictAlerts(alertData);
					alertWrap.innerHTML = fresh.innerHTML;
				}

				// Ethernet port gauges — compute per-port Mbps deltas from cumulative byte counters
				var ethPorts = (eth && Array.isArray(eth.ports)) ? eth.ports : [];
				var now = Date.now() / 1000;
				ethPorts.forEach(function(p) {
					var prev = _prevEthBytes[p.iface];
					var txMbps = 0, rxMbps = 0;
					if (prev && prev.time) {
						var dt = now - prev.time;
						if (dt > 0) {
							txMbps = Math.max(0, (p.tx_bytes - prev.tx) * 8 / dt / 1e6);
							rxMbps = Math.max(0, (p.rx_bytes - prev.rx) * 8 / dt / 1e6);
						}
					}
					_prevEthBytes[p.iface] = { tx: p.tx_bytes, rx: p.rx_bytes, time: now };
					if (!_maxEthMbps[p.iface] || txMbps > _maxEthMbps[p.iface]) _maxEthMbps[p.iface] = Math.max(txMbps, 100);
					if (rxMbps > _maxEthMbps[p.iface]) _maxEthMbps[p.iface] = rxMbps;
					updateEthPortSVG(p, txMbps, rxMbps, ppe);
				});

				// PPE terminal
				if (!ppeTablePaused) updatePpeTerminal(latestPpe);
			},this));
		}, this);

		// Fetch data immediately (page shows with defaults, then updates)
		fetchData();
		// Poll for periodic updates
		poll.add(fetchData, 5);

		return view;
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
