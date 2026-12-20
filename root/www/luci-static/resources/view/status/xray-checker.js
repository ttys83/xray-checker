'use strict';
'require dom';
'require poll';
'require rpc';
'require view';

const getStatus = rpc.declare({
	object: 'xray-checker',
	method: 'status'
});

const getHistory = rpc.declare({
	object: 'xray-checker',
	method: 'history',
	params: ['id', 'period']
});

function coloredStatus(label, light, dark) {
	return E('span', {
		style: `color: ${light}; color: light-dark(${light}, ${dark});`
	}, [label]);
}

function rowStatus(server, staleAfter) {
	if (!server.checked_at)
		return _('Not checked yet');
	if (Date.now() / 1000 - server.checked_at > staleAfter)
		return _('Stale result');

	switch (server.status) {
	case 'ok': return coloredStatus(_('Available'), '#137333', '#81c995');
	case 'unexpected_http': return coloredStatus(_('Unexpected HTTP code'), '#8a6100', '#fdd663');
	case 'timeout': return coloredStatus(_('Timed out'), '#b3261e', '#f28b82');
	case 'connection_error': return coloredStatus(_('Connection error'), '#b3261e', '#f28b82');
	default: return _('Unknown status');
	}
}

function outboundAddress(ip, country) {
	if (!ip)
		return '—';
	return country ? `${ip} (${country})` : ip;
}

function show(message, probe, table, data) {
	const messages = {
		idle: _('Waiting for the first check.'),
		running: _('Checking VPS in order.'),
		complete: '',
		config_error: _('The checker configuration is missing or invalid.'),
		xray_start_error: _('The Xray monitor could not start or open all SOCKS ports.'),
		xray_exit_error: _('The Xray monitor exited during the cycle.'),
		interrupted: _('The check was interrupted.')
	};
	const staleAfter = data.stale_after || 900;
	const rows = (data.servers || []).map(function(server) {
		const checked = server.checked_at
			? new Date(server.checked_at * 1000).toLocaleString()
			: '—';
		return E('tr', { class: 'tr' }, [
			E('td', { class: 'td' }, [server.name || server.id]),
			E('td', { class: 'td' }, [
				E('div', {}, [outboundAddress(server.outbound_ipv4, server.outbound_ipv4_country)]),
				E('div', {}, [outboundAddress(server.outbound_ipv6, server.outbound_ipv6_country)])
			]),
			E('td', { class: 'td' }, [rowStatus(server, staleAfter)]),
			E('td', { class: 'td' }, [String(server.http_code || '—')]),
			E('td', { class: 'td' }, [
				server.latency_ms == null ? '—' : _('%s ms').format(server.latency_ms)
			]),
			E('td', { class: 'td' }, [checked])
		]);
	});

	dom.content(message, [messages[data.status] || '']);
	message.hidden = !message.textContent;
	const probeUrl = data.probe_url;
	probe.hidden = typeof probeUrl !== 'string' || !probeUrl.startsWith('https://');
	dom.content(probe, probe.hidden ? [] : [
		_('Test URL'), ': ',
		E('a', { href: probeUrl, target: '_blank', rel: 'noopener noreferrer' }, [probeUrl])
	]);
	dom.content(table, rows.length ? rows : [
		E('tr', { class: 'tr' }, [
			E('td', { class: 'td', colspan: 6 }, [_('No VPS results yet.')])
		])
	]);
}

function drawHistory(canvas, history, gap) {
	const width = canvas.clientWidth || 640;
	const height = 240;
	const scale = Math.min(window.devicePixelRatio || 1, 2);
	canvas.width = Math.round(width * scale);
	canvas.height = Math.round(height * scale);

	const ctx = canvas.getContext('2d');
	ctx.scale(scale, scale);
	ctx.font = '12px sans-serif';
	const foreground = getComputedStyle(canvas).color;
	const left = 44, right = width - 12, top = 14, bottom = height - 46;
	const duration = history.until - history.since;
	const maxLatency = history.samples.reduce(function(max, sample) {
		return sample.status === 'ok' ? Math.max(max, sample.latency_ms || 0) : max;
	}, 0);
	const ceiling = Math.max(50, Math.ceil(maxLatency / 50) * 50);

	ctx.textAlign = 'right';
	for (let i = 0; i <= 4; i++) {
		const y = bottom - (bottom - top) * i / 4;
		ctx.fillStyle = foreground;
		ctx.fillText(String(Math.round(ceiling * i / 4)), left - 6, y + 4);
		ctx.strokeStyle = foreground;
		ctx.globalAlpha = 0.18;
		ctx.beginPath();
		ctx.moveTo(left, y);
		ctx.lineTo(right, y);
		ctx.stroke();
		ctx.globalAlpha = 1;
	}

	for (let i = 0; i <= 2; i++) {
		const time = new Date((history.since + duration * i / 2) * 1000);
		const label = duration > 86400
			? time.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
			: time.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
		ctx.textAlign = ['left', 'center', 'right'][i];
		ctx.fillText(label, left + (right - left) * i / 2, height - 5);
	}

	const points = history.samples.map(function(sample) {
		const ok = sample.status === 'ok' && Number.isFinite(sample.latency_ms);
		return {
			sample, ok,
			x: left + (sample.checked_at - history.since) * (right - left) / duration,
			y: ok ? bottom - sample.latency_ms * (bottom - top) / ceiling : bottom + 12
		};
	});

	ctx.strokeStyle = '#377dd3';
	ctx.lineWidth = 2;
	ctx.beginPath();
	let previous = null;
	for (const point of points) {
		if (!point.ok) {
			previous = null;
			continue;
		}
		if (previous && point.sample.checked_at - previous.sample.checked_at <= gap)
			ctx.lineTo(point.x, point.y);
		else
			ctx.moveTo(point.x, point.y);
		previous = point;
	}
	ctx.stroke();

	for (const point of points) {
		ctx.beginPath();
		if (point.ok) {
			ctx.fillStyle = '#377dd3';
			ctx.arc(point.x, point.y, 2, 0, 2 * Math.PI);
			ctx.fill();
		} else {
			ctx.strokeStyle = point.sample.status === 'unexpected_http' ? '#b97900' : '#cf5148';
			ctx.moveTo(point.x - 3, point.y - 3);
			ctx.lineTo(point.x + 3, point.y + 3);
			ctx.moveTo(point.x + 3, point.y - 3);
			ctx.lineTo(point.x - 3, point.y + 3);
			ctx.stroke();
		}
	}
	return points;
}

function historyView() {
	const server = E('select', { 'aria-label': _('VPS') });
	const period = E('select', { 'aria-label': _('History period') }, [
		E('option', { value: '1h' }, [_('1 hour')]),
		E('option', { value: '24h', selected: '' }, [_('24 hours')]),
		E('option', { value: '7d' }, [_('7 days')])
	]);
	const message = E('p', { role: 'status' });
	const legend = E('p', { hidden: '' }, ['× ', _('Failed checks')]);
	const details = E('p', { 'aria-live': 'polite' });
	const canvas = E('canvas', {
		tabindex: '0',
		'aria-label': _('Latency in milliseconds. Use the arrow keys to explore samples.'),
		style: 'width: 100%; height: 240px;'
	});
	canvas.hidden = true;

	let servers = [], serverOptions = '', gap = 900;
	let sequence = 0, requested = null, displayed = null;
	let history = null, points = [], selectedPoint = -1;

	function inspect(index) {
		const point = points[index];
		if (!point) {
			dom.content(details, []);
			return;
		}
		selectedPoint = index;
		const sample = point.sample;
		const state = {
			ok: _('Available'),
			timeout: _('Timed out'),
			connection_error: _('Connection error'),
			unexpected_http: _('Unexpected HTTP code')
		};
		const info = [
			new Date(sample.checked_at * 1000).toLocaleString(),
			state[sample.status] || _('Unknown status')
		];
		if (sample.latency_ms != null)
			info.push(_('%s ms').format(sample.latency_ms));
		if (sample.http_code != null)
			info.push(_('HTTP %s').format(sample.http_code));
		dom.content(details, [info.join(' · ')]);
	}

	function draw() {
		if (history && !canvas.hidden)
			points = drawHistory(canvas, history, gap);
	}

	function refresh() {
		const selected = servers.find(function(item) { return item.id === server.value; });
		if (!selected) {
			sequence++;
			requested = null;
			displayed = null;
			history = null;
			points = [];
			canvas.hidden = true;
			legend.hidden = true;
			dom.content(details, []);
			dom.content(message, [_('No VPS results yet.')]);
			return Promise.resolve();
		}
		const selection = [selected.id, period.value].join(':');
		const current = [selection, selected.checked_at].join(':');
		if (current === requested) {
			draw();
			return Promise.resolve();
		}
		requested = current;
		const request = ++sequence;
		if (selection !== displayed) {
			canvas.hidden = true;
			legend.hidden = true;
			points = [];
			dom.content(details, []);
			dom.content(message, [_('Loading history…')]);
		}

		return getHistory(selected.id, period.value).then(function(result) {
			if (request !== sequence)
				return;
			const inspected = points[selectedPoint]?.sample.checked_at;
			displayed = selection;
			history = result;
			canvas.hidden = !result.samples.length;
			legend.hidden = canvas.hidden;
			dom.content(message, canvas.hidden ? [_('No samples in this period.')] : []);
			if (!canvas.hidden) {
				draw();
				const index = points.findIndex(function(point) { return point.sample.checked_at === inspected; });
				inspect(index >= 0 ? index : points.length - 1);
			} else {
				points = [];
				dom.content(details, []);
			}
		}).catch(function() {
			if (request === sequence) {
				requested = null;
				dom.content(message, [_('Could not load latency history.')]);
			}
		});
	}

	server.addEventListener('change', refresh);
	period.addEventListener('change', refresh);
	canvas.addEventListener('pointermove', function(event) {
		const x = event.clientX - canvas.getBoundingClientRect().left;
		let nearest = -1, distance = 16;
		for (let i = 0; i < points.length; i++) {
			const delta = Math.abs(points[i].x - x);
			if (delta < distance) {
				distance = delta;
				nearest = i;
			}
		}
		if (nearest >= 0 && nearest !== selectedPoint)
			inspect(nearest);
	});
	canvas.addEventListener('keydown', function(event) {
		if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight')
			return;
		event.preventDefault();
		const next = selectedPoint + (event.key === 'ArrowLeft' ? -1 : 1);
		inspect(Math.max(0, Math.min(points.length - 1, next)));
	});

	return {
		element: E('section', {}, [
			E('h3', {}, [_('HTTPS latency (ms)')]),
			E('p', {}, [server, ' ', period]),
			message,
			canvas,
			legend,
			details
		]),
		update: function(data) {
			servers = data.servers || [];
			gap = data.stale_after || 900;
			const options = JSON.stringify(servers.map(function(item) { return [item.id, item.name]; }));
			if (options !== serverOptions) {
				serverOptions = options;
				const previous = server.value;
				dom.content(server, servers.map(function(item) {
					return E('option', { value: item.id }, [item.name || item.id]);
				}));
				if (servers.some(function(item) { return item.id === previous; }))
					server.value = previous;
			}
			return refresh();
		}
	};
}

return view.extend({
	load: function() {
		return getStatus();
	},

	render: function(data) {
		const message = E('p', { role: 'status' });
		const probe = E('p');
		const body = E('tbody');
		const history = historyView();
		show(message, probe, body, data);
		history.update(data);
		poll.add(function() {
			return getStatus().then(function(updated) {
				show(message, probe, body, updated);
				return history.update(updated);
			}, function() {
				dom.content(message, [_('Could not refresh the results.')]);
				message.hidden = false;
			});
		}, 10);

		return E('div', {}, [
			E('h2', {}, [_('Xray')]),
			probe,
			message,
			E('table', { class: 'table' }, [
				E('thead', {}, [E('tr', { class: 'tr table-titles' }, [
					E('th', { class: 'th', scope: 'col' }, [_('VPS')]),
					E('th', { class: 'th', scope: 'col' }, [_('Outbound IP')]),
					E('th', { class: 'th', scope: 'col' }, [_('Status')]),
					E('th', { class: 'th', scope: 'col' }, [_('HTTP code')]),
					E('th', { class: 'th', scope: 'col' }, [_('Latency')]),
					E('th', { class: 'th', scope: 'col' }, [_('Last check')])
				])]),
				body
			]),
			history.element
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
