import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/agent/data/agent_gateway_registration.dart';
import 'package:orbit/features/agent/data/agent_gateway_service.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

String agentGatewayStatusLabel(AgentGatewayStatus status) => switch (status) {
  AgentGatewayStatus.off => 'Off',
  AgentGatewayStatus.paused => 'Paused',
  AgentGatewayStatus.connecting => 'Connecting…',
  AgentGatewayStatus.connected => 'Connected',
  AgentGatewayStatus.offline => 'Offline',
  AgentGatewayStatus.inviteRequired => 'Invite needed',
  AgentGatewayStatus.failed => 'Connection unavailable',
};

class AgentGatewayScreen extends StatefulWidget {
  const AgentGatewayScreen({super.key, this.service});
  final AgentGatewayService? service;

  @override
  State<AgentGatewayScreen> createState() => _AgentGatewayScreenState();
}

class _AgentGatewayScreenState extends State<AgentGatewayScreen> {
  final _url = TextEditingController();
  final _invite = TextEditingController();
  AgentGatewayService? _service;
  Future<List<AgentRemoteGrantRow>>? _connections;
  Uri? _knownGateway;
  bool _initialized = false, _editing = false, _revoking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final service = _service = widget.service ?? AgentGatewayService.of(LedgerScope.read(context).runtime);
    if (service == null) return;
    _knownGateway = service.gatewayUrl;
    _url.text = _knownGateway?.toString() ?? '';
    _connections = service.connections();
    service.addListener(_changed);
    unawaited(service.loadSaved());
  }

  void _changed() {
    if (!mounted) return;
    final service = _service!;
    final gateway = service.gatewayUrl;
    if (!_editing && gateway != null && gateway != _knownGateway) _url.text = gateway.toString();
    _knownGateway = gateway;
    final refreshed = service.connections();
    setState(() {
      _connections = refreshed;
    });
  }

  Future<void> _start() async {
    final service = _service!;
    final shown = service.gatewayUrl;
    final typed = _url.text.trim();
    final changed = shown != null && typed != shown.toString() && typed != '$shown/';
    if (changed) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Change gateway?'),
          content: const Text('This removes access from the old gateway. Agents need a new approval.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Change gateway')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final invite = _invite.text.trim();
    _invite.clear();
    await service.start(typed, invite: invite.isEmpty ? null : invite, replace: changed);
    if (!mounted || !service.isRegistered || service.status == AgentGatewayStatus.inviteRequired) return;
    setState(() {
      _editing = false;
      _url.text = service.gatewayUrl?.toString() ?? typed;
    });
  }

  Future<void> _revoke(AgentRemoteGrantRow row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke access?'),
        content: Text('${row.clientLabel} will need a new approval to read from Orbit.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Revoke')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _revoking = true);
    try {
      await _service!.revoke(row.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not finish revoking access.')));
      }
    } finally {
      if (mounted) setState(() => _revoking = false);
    }
  }

  @override
  void dispose() {
    final service = _service;
    service?.removeListener(_changed);
    if (service != null) unawaited(Future<void>.microtask(() => service.acceptNewConnections(false)));
    _url.dispose();
    _invite.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    return PageFrame(
      route: 'agents/gateway',
      child: Column(
        children: [
          const OrbitTopBar(title: 'Gateway', back: true),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (service == null)
                  const Text('Gateway access is available in Orbit on Android.')
                else ...[
                  Text(agentGatewayStatusLabel(service.status), style: OrbitText.on(context, OrbitText.section)),
                  if (service.status != AgentGatewayStatus.connected)
                    Text(
                      'Keep Orbit open and unlocked, then resume gateway access.',
                      style: OrbitText.dim(context, OrbitText.rowSecondary),
                    ),
                  const SizedBox(height: 12),
                  if (!service.isRegistered || _editing || service.status == AgentGatewayStatus.inviteRequired) ...[
                    TextField(
                      controller: _url,
                      enabled: service.eligible && !service.busy,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: 'Gateway URL', hintText: 'https://'),
                    ),
                    if (service.status == AgentGatewayStatus.inviteRequired)
                      TextField(
                        controller: _invite,
                        enabled: service.eligible && !service.busy,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(labelText: 'Invite code'),
                      ),
                    FilledButton(
                      onPressed: service.eligible && !service.busy ? _start : null,
                      child: const Text('Connect'),
                    ),
                  ] else ...[
                    Text(service.gatewayUrl?.toString() ?? '', style: OrbitText.dim(context, OrbitText.rowSecondary)),
                    if (service.isActive)
                      OutlinedButton(onPressed: service.pause, child: const Text('Pause'))
                    else
                      FilledButton(onPressed: service.eligible ? _start : null, child: const Text('Resume')),
                    TextButton(
                      onPressed: service.eligible && !service.busy ? () => setState(() => _editing = true) : null,
                      child: const Text('Change gateway'),
                    ),
                  ],
                  if (service.setupFailure case final failure?)
                    Text(_setupMessage(failure), style: OrbitText.dim(context, OrbitText.rowSecondary)),
                  if (service.connectorUrl case final connector?)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Connector URL'),
                      subtitle: const Text('Copy this URL into your agent.'),
                      trailing: IconButton(
                        tooltip: 'Copy connector URL',
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: connector.toString()));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(const SnackBar(content: Text('Connector URL copied')));
                          }
                        },
                        icon: const Icon(Icons.copy_outlined),
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Accept new connection'),
                    subtitle: const Text('Compare the code in Orbit with the code in your browser.'),
                    value: service.accepting,
                    onChanged: service.eligible && service.status == AgentGatewayStatus.connected
                        ? service.acceptNewConnections
                        : null,
                  ),
                  if (service.pairMessage case final message?)
                    Text(message, style: OrbitText.dim(context, OrbitText.rowSecondary)),
                  if (service.pairing case final pair?)
                    _PairApproval(
                      key: ObjectKey(pair),
                      pair: pair,
                      choose: service.choosePairing,
                    ),
                  const SizedBox(height: 16),
                  Text('Connections', style: OrbitText.on(context, OrbitText.section)),
                  FutureBuilder<List<AgentRemoteGrantRow>>(
                    future: _connections,
                    builder: (context, snapshot) {
                      if (!service.eligible || snapshot.hasError) {
                        return Text(
                          'Connections are unavailable.',
                          style: OrbitText.dim(context, OrbitText.rowSecondary),
                        );
                      }
                      final rows = snapshot.data;
                      if (rows == null) return Text('Loading…', style: OrbitText.dim(context, OrbitText.rowSecondary));
                      if (rows.isEmpty) {
                        return Text('No agents connected.', style: OrbitText.dim(context, OrbitText.rowSecondary));
                      }
                      return Column(
                        children: [
                          for (final row in rows)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(row.clientLabel),
                              subtitle: Text(row.revokedAt == null ? 'Read access' : 'Revoked'),
                              trailing: row.revokedAt == null
                                  ? TextButton(
                                      onPressed: _revoking ? null : () => _revoke(row),
                                      child: const Text('Revoke'),
                                    )
                                  : null,
                            ),
                        ],
                      );
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Read activity'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      service.acceptNewConnections(false);
                      unawaited(OrbitShell.of(context).nav.push<void>('agents/gateway/activity'));
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _setupMessage(GatewaySetupFailure failure) => switch (failure) {
    GatewaySetupFailure.invalidUrl => 'Enter a gateway HTTPS address without a path.',
    GatewaySetupFailure.inviteRequired => 'This gateway requires an invite from its operator.',
    GatewaySetupFailure.invalidInvite => 'That invite did not work. Check it and try again.',
    GatewaySetupFailure.unavailable => 'Could not reach this gateway. Check the address and try again.',
    GatewaySetupFailure.interrupted => 'Connection paused. Open and unlock Orbit to resume.',
  };
}

class _PairApproval extends StatefulWidget {
  const _PairApproval({super.key, required this.pair, required this.choose});
  final AgentGatewayPairing pair;
  final void Function(Set<String>? accounts, {bool hideNotes}) choose;

  @override
  State<_PairApproval> createState() => _PairApprovalState();
}

class _PairApprovalState extends State<_PairApproval> {
  late final _selected = widget.pair.accounts.map((account) => account.id).toSet();
  var _hideNotes = true, _submitted = false;

  @override
  Widget build(BuildContext context) {
    final pair = widget.pair;
    final id = Uri.tryParse(pair.request.clientId);
    final verified = pair.request.registration == 'cimd' && id?.scheme == 'https' && id?.host.isNotEmpty == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Approve read access', style: OrbitText.on(context, OrbitText.section)),
        Text(pair.request.clientName, style: OrbitText.on(context, OrbitText.row)),
        Text(
          verified ? 'Verified origin · ${id!.origin}' : 'Unverified client name',
          style: OrbitText.dim(context, OrbitText.rowSecondary),
        ),
        Text('Matching code ${pair.request.code}', style: OrbitText.on(context, OrbitText.row)),
        const Text('This agent can read the selected accounts and ledger-wide categories and tags.'),
        for (final account in pair.accounts)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(account.name),
            value: _selected.contains(account.id),
            onChanged: _submitted
                ? null
                : (checked) => setState(() {
                    if (checked ?? false) {
                      _selected.add(account.id);
                    } else {
                      _selected.remove(account.id);
                    }
                  }),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Hide notes and descriptions'),
          value: _hideNotes,
          onChanged: _submitted ? null : (hide) => setState(() => _hideNotes = hide),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(onPressed: _submitted ? null : () => widget.choose(null), child: const Text('Decline')),
            FilledButton(
              onPressed: _submitted
                  ? null
                  : () {
                      setState(() => _submitted = true);
                      widget.choose(_selected, hideNotes: _hideNotes);
                    },
              child: Text(_submitted ? 'Approving…' : 'Codes match · Approve'),
            ),
          ],
        ),
      ],
    );
  }
}

class AgentGatewayActivityScreen extends StatefulWidget {
  const AgentGatewayActivityScreen({super.key});

  @override
  State<AgentGatewayActivityScreen> createState() => _AgentGatewayActivityScreenState();
}

class _AgentGatewayActivityScreenState extends State<AgentGatewayActivityScreen> {
  AgentGatewayService? _service;
  Future<List<AgentRemoteActivityRow>>? _activity;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = AgentGatewayService.of(LedgerScope.read(context).runtime);
    if (_service == service) return;
    _service?.removeListener(_changed);
    _service = service;
    _activity = service?.activity();
    service?.addListener(_changed);
  }

  void _changed() {
    final refreshed = _service?.activity();
    setState(() {
      _activity = refreshed;
    });
  }

  @override
  void dispose() {
    _service?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    route: 'agents/gateway/activity',
    child: Column(
      children: [
        const OrbitTopBar(title: 'Read activity', back: true),
        Expanded(
          child: FutureBuilder<List<AgentRemoteActivityRow>>(
            future: _activity,
            builder: (context, snapshot) {
              final rows = snapshot.data;
              if (rows == null || rows.isEmpty || _service?.eligible != true) {
                final text = snapshot.hasError
                    ? 'Activity is unavailable.'
                    : snapshot.connectionState == ConnectionState.waiting
                    ? 'Loading…'
                    : 'No recent read activity.';
                return Center(child: Text(text));
              }
              return ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final local = DateTime.fromMillisecondsSinceEpoch(row.createdAt);
                  final locale = MaterialLocalizations.of(context);
                  final time = locale.formatTimeOfDay(TimeOfDay.fromDateTime(local));
                  return ListTile(
                    title: Text(row.clientLabel),
                    subtitle: Text('${_toolLabel(row.tool)} · ${locale.formatMediumDate(local)} · $time'),
                    trailing: Text(_outcomeLabel(row.outcome)),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );

  static String _toolLabel(String name) => switch (name) {
    'orbit_list_accounts' => 'Accounts',
    'orbit_list_transactions' => 'Entries',
    'orbit_list_categories' => 'Categories',
    'orbit_list_tags' => 'Tags',
    'orbit_list_recurring' => 'Recurring entries',
    _ => 'Request',
  };

  static String _outcomeLabel(String name) => switch (name) {
    'delivered' => 'Read',
    'refused' => 'Refused',
    'invalid' => 'Invalid request',
    'interrupted' => 'Interrupted',
    'limited' => 'Rate limited',
    _ => 'Failed',
  };
}
