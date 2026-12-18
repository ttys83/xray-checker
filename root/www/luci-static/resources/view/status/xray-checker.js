'use strict';
'require dom';
'require poll';
'require rpc';
'require view';

const getStatus = rpc.declare({
	object: 'xray-checker',
	method: 'status'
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
			E('td', { class: 'td', colspan: 5 }, [_('No VPS results yet.')])
		])
	]);
}

return view.extend({
	load: function() {
		return getStatus();
	},

	render: function(data) {
		const message = E('p', { role: 'status' });
		const probe = E('p');
		const body = E('tbody');
		show(message, probe, body, data);
		poll.add(function() {
			return getStatus().then(function(updated) {
				show(message, probe, body, updated);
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
					E('th', { class: 'th', scope: 'col' }, [_('Status')]),
					E('th', { class: 'th', scope: 'col' }, [_('HTTP code')]),
					E('th', { class: 'th', scope: 'col' }, [_('Latency')]),
					E('th', { class: 'th', scope: 'col' }, [_('Last check')])
				])]),
				body
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
