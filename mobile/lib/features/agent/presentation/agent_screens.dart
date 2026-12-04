import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_gateway_service.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/presentation/agent_desktop_service.dart';
import 'package:orbit/features/agent/presentation/agent_gateway_screen.dart';
import 'package:orbit/features/security/security.dart' show SecurityHostState;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class AgentsScreen extends StatefulWidget {
  const AgentsScreen({super.key, this.service});
  final AgentDesktopService? service;
  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends State<AgentsScreen> {
  AgentDesktopService? _service;
  List<AgentConnection>? _connections;
  String? _error;
  bool _busy = false;
  int? _generation;
  AgentConnectionStore get _store => AgentConnectionStore.forRuntime(LedgerScope.read(context).runtime);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service == null) {
      final runtime = LedgerScope.read(context).runtime;
      _generation = runtime.datasetGeneration.value;
      _service = widget.service ?? AgentDesktopService.of(runtime);
      _service!.addListener(_changed);
      unawaited(AgentGatewayService.of(runtime)?.loadSaved());
      unawaited(_load());
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final runtime = LedgerScope.read(context).runtime;
      final generation = runtime.datasetGeneration.value;
      final rows = await _store.all(expectedGeneration: generation);
      if (mounted) {
        setState(() {
          _generation = generation;
          _connections = rows;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Connections are unavailable. Reopen Agents.');
    }
  }

  Future<void> _toggle(bool enabled) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (enabled) {
        final unlocked = context.findAncestorStateOfType<SecurityHostState>()?.contentAllowed == true;
        final ok = await _service!.enable(unlocked: unlocked);
        if (!ok && mounted) setState(() => _error = _service!.message ?? 'Unlock Orbit before enabling access.');
      } else {
        await _service!.disable();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(String route) async {
    await OrbitShell.of(context).nav.push<void>(route);
    if (mounted) await _load();
  }

  static String _access(AgentConnection c) => c.scopes.contains(AgentScope.trash)
      ? 'Read, write and Trash'
      : c.scopes.contains(AgentScope.write)
      ? 'Read and write'
      : 'Read access';

  @override
  void dispose() {
    _service?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = _service!;
    final runtime = LedgerScope.read(context).runtime;
    final stale = _generation != runtime.datasetGeneration.value;
    final theme = Theme.of(context);
    final supporting = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return PageFrame(
      route: 'agents',
      child: Column(
        children: [
          const OrbitTopBar(title: 'Agents', back: true),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.s),
              children: [
                if (AgentGatewayService.of(runtime) case final gateway?)
                  OrbitSection(
                    title: 'Through a gateway',
                    children: [
                      ListenableBuilder(
                        listenable: gateway,
                        builder: (context, _) => OrbitListRow(
                          headline: 'Connect through a gateway',
                          supporting: agentGatewayStatusLabel(gateway.status),
                          leading: const Icon(Icons.cloud_outlined),
                          chevron: true,
                          onTap: stale ? null : () => _open('agents/gateway'),
                        ),
                      ),
                    ],
                  ),
                OrbitSection(
                  title: 'On this computer',
                  children: [
                    SwitchListTile(
                      title: const Text('Agent access'),
                      subtitle: Text(
                        service.enabled
                            ? 'On · stops after 30 minutes or when Orbit goes to the background'
                            : 'Off · only starts when you enable it',
                      ),
                      value: service.enabled,
                      onChanged: _busy || service.busy || stale ? null : _toggle,
                    ),
                    if (service.port case final port?)
                      Padding(
                        padding: const EdgeInsets.all(OrbitSpacing.gutter),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: OrbitSpacing.xs,
                          children: [
                            SelectableText('http://127.0.0.1:$port/mcp', style: theme.textTheme.bodyMedium),
                            SelectableText('adb forward tcp:$port tcp:$port', style: supporting),
                            SelectableText(
                              'claude mcp add --transport http orbit http://127.0.0.1:$port/mcp --header "Authorization: Bearer \${ORBIT_AGENT_KEY}"',
                              style: supporting,
                            ),
                            SelectableText(
                              '[mcp_servers.orbit]\nurl = "http://127.0.0.1:$port/mcp"\nbearer_token_env_var = "ORBIT_AGENT_KEY"',
                              style: supporting,
                            ),
                            Text(
                              'USB access can continue while Orbit is locked on screen.',
                              style: supporting,
                            ),
                          ],
                        ),
                      ),
                    if (_error ?? service.message case final error?)
                      Padding(
                        padding: const EdgeInsets.all(OrbitSpacing.gutter),
                        child: Text(error, style: supporting),
                      ),
                    if (stale)
                      Padding(
                        padding: const EdgeInsets.all(OrbitSpacing.gutter),
                        child: Text('Data changed. Reopen Agents before editing connections.', style: supporting),
                      ),
                    OrbitListRow(
                      headline: 'History',
                      supporting: 'Review and undo changes',
                      leading: const Icon(Icons.history),
                      chevron: true,
                      onTap: () => _open('agents/history'),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(OrbitSpacing.gutter),
                      child: FilledButton(
                        onPressed: stale ? null : () => _open('agents/connect'),
                        child: const Text('Connect an agent'),
                      ),
                    ),
                  ],
                ),
                OrbitSection(
                  title: 'Connections',
                  children: [
                    if (_connections == null)
                      const OrbitListRow(headline: 'Loading…')
                    else if (_connections!.isEmpty)
                      const OrbitListRow(headline: 'No agents connected.')
                    else
                      for (final connection in _connections!)
                        OrbitListRow(
                          headline: connection.name,
                          supporting: connection.revokedAt == null ? '${_access(connection)} · device only' : 'Revoked',
                          chevron: true,
                          onTap: stale ? null : () => _open('agents/${Uri.encodeComponent(connection.id)}'),
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AgentConnectionScreen extends StatefulWidget {
  const AgentConnectionScreen({super.key, this.connectionId});
  final String? connectionId;
  @override
  State<AgentConnectionScreen> createState() => _AgentConnectionScreenState();
}

class _AgentConnectionScreenState extends State<AgentConnectionScreen> with WidgetsBindingObserver {
  VoidCallback? _removeGenerationListener;
  SecurityHostState? _security;
  final _name = TextEditingController();
  final _hidden = <String>{};
  bool _write = false, _trash = false, _hideNotes = false, _ask = false, _busy = false, _loaded = false;
  String? _error, _key;
  AgentConnection? _original;
  int? _generation;
  int _keyEpoch = 0;
  bool _foreground = true;
  AgentConnectionStore get _store => AgentConnectionStore.forRuntime(LedgerScope.read(context).runtime);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_generation == null) {
      final r = LedgerScope.read(context).runtime;
      _generation = r.datasetGeneration.value;
      r.datasetGeneration.addListener(_replaced);
      r.startup.addListener(_startupChanged);
      _removeGenerationListener = () {
        r.datasetGeneration.removeListener(_replaced);
        r.startup.removeListener(_startupChanged);
      };
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      _foreground =
          lifecycle == null || lifecycle == AppLifecycleState.resumed || lifecycle == AppLifecycleState.inactive;
      WidgetsBinding.instance.addObserver(this);
      _security = context.findAncestorStateOfType<SecurityHostState>();
      _security?.changes.addListener(_securityChanged);
      if (widget.connectionId == null) {
        _loaded = true;
      } else {
        unawaited(_load());
      }
    }
  }

  void _securityChanged() {
    if (_security?.contentAllowed != true) _hideKey();
  }

  void _hideKey() {
    _keyEpoch++;
    if (mounted) setState(() => _key = null);
  }

  void _startupChanged() {
    if (LedgerScope.read(context).runtime.startup.value is! StartupReady) _hideKey();
  }

  void _replaced() {
    _keyEpoch++;
    if (mounted) {
      setState(() {
        _key = null;
        _loaded = false;
        _error = 'Data changed. Close this page and reconnect.';
      });
    }
  }

  Future<void> _load() async {
    try {
      final all = await _store.all(expectedGeneration: _generation!);
      final c = all.where((c) => c.id == widget.connectionId).firstOrNull;
      if (!mounted) return;
      setState(() {
        _original = c;
        _loaded = c != null;
        if (c == null) {
          _error = 'Connection no longer exists.';
          return;
        }
        _name.text = c.name;
        _hidden.addAll(c.hiddenAccountIds);
        _write = c.scopes.contains(AgentScope.write);
        _trash = c.scopes.contains(AgentScope.trash);
        _hideNotes = c.hideNotes;
        _ask = c.askOnPhone;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Connection is unavailable. Reopen it.');
    }
  }

  Future<void> _save() async {
    if (_busy || !_loaded || _key != null || (widget.connectionId == null && _original != null)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final keyEpoch = _keyEpoch;
    final runtime = LedgerScope.read(context).runtime;
    final mayReveal = _foreground && _security?.contentAllowed == true && runtime.startup.value is StartupReady;
    try {
      final scopes = {AgentScope.read, if (_write) AgentScope.write, if (_trash) AgentScope.trash};
      if (widget.connectionId == null) {
        final issued = await _store.create(
          name: _name.text,
          scopes: scopes,
          hiddenAccountIds: _hidden,
          hideNotes: _hideNotes,
          askOnPhone: _ask,
          expectedGeneration: _generation!,
        );
        if (mounted) {
          setState(() {
            _original = issued.connection;
            if (mayReveal &&
                keyEpoch == _keyEpoch &&
                _foreground &&
                _security?.contentAllowed == true &&
                runtime.startup.value is StartupReady &&
                runtime.datasetGeneration.value == _generation) {
              _key = issued.key;
            }
          });
        }
      } else {
        await _store.updateOptions(
          widget.connectionId!,
          name: _name.text,
          scopes: scopes,
          hiddenAccountIds: _hidden,
          hideNotes: _hideNotes,
          askOnPhone: _ask,
          expectedGeneration: _generation!,
        );
        if (mounted) await Navigator.of(context).maybePop();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save. Use a name and reopen if data changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke() async {
    if (_busy || _original == null) return;
    setState(() => _busy = true);
    try {
      await _store.revoke(_original!.id, expectedGeneration: _generation!);
      if (mounted) {
        setState(() => _key = null);
        await Navigator.of(context).maybePop();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not revoke. Reopen the connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (!_foreground) _hideKey();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _removeGenerationListener?.call();
    _security?.changes.removeListener(_securityChanged);
    _key = null;
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = LedgerScope.of(context).state.accounts;
    final editable =
        _loaded &&
        !_busy &&
        _key == null &&
        _original?.revokedAt == null &&
        (widget.connectionId != null || _original == null);
    return PageFrame(
      route: widget.connectionId == null ? 'agents/connect' : 'agents/${widget.connectionId}',
      child: Column(
        children: [
          OrbitTopBar(title: widget.connectionId == null ? 'Connect an agent' : 'Connection', back: true),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.connectionId == null && _original != null && _key == null)
                  Text(
                    'Key hidden. Close this page. Revoke this connection and create another if you did not copy it.',
                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                  ),
                if (_key case final key?) ...[
                  Text(
                    'Copy this key now. It will not be shown again.',
                    style: OrbitText.on(context, OrbitText.section),
                  ),
                  SelectableText(
                    key,
                    key: const ValueKey('agent-one-time-key'),
                    style: OrbitText.on(context, OrbitText.row),
                  ),
                  TextButton(
                    onPressed: () => Clipboard.setData(ClipboardData(text: key)),
                    child: const Text('Copy key'),
                  ),
                  Text(
                    'Set ORBIT_AGENT_KEY in your computer terminal. Do not put it in a shared file.',
                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                  ),
                  FilledButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Done')),
                ] else ...[
                  TextField(
                    controller: _name,
                    autofocus: widget.connectionId == null,
                    enabled: editable,
                    decoration: const InputDecoration(labelText: 'Agent name'),
                  ),
                  const CheckboxListTile(value: true, onChanged: null, title: Text('Read')),
                  Text(
                    'Only read tools are available now. Extra permissions are saved for future tools.',
                    style: OrbitText.dim(context, OrbitText.caption),
                  ),
                  CheckboxListTile(
                    value: _write,
                    onChanged: editable ? (v) => setState(() => _write = v!) : null,
                    title: const Text('Write permission'),
                  ),
                  CheckboxListTile(
                    value: _trash,
                    onChanged: editable ? (v) => setState(() => _trash = v!) : null,
                    title: const Text('May move entries to Trash'),
                  ),
                  SwitchListTile(
                    value: _hideNotes,
                    onChanged: editable ? (v) => setState(() => _hideNotes = v) : null,
                    title: const Text('Hide notes and descriptions'),
                  ),
                  SwitchListTile(
                    value: _ask,
                    onChanged: editable ? (v) => setState(() => _ask = v) : null,
                    title: const Text('Ask on phone before writes'),
                  ),
                  Text('Hide accounts from this agent', style: OrbitText.on(context, OrbitText.section)),
                  for (final a in accounts.where((a) => !a.deleted))
                    CheckboxListTile(
                      value: _hidden.contains(a.id),
                      onChanged: editable
                          ? (v) => setState(() {
                              if (v!) {
                                _hidden.add(a.id);
                              } else {
                                _hidden.remove(a.id);
                              }
                            })
                          : null,
                      title: Text(a.name),
                    ),
                  FilledButton(
                    onPressed: editable ? _save : null,
                    child: Text(widget.connectionId == null ? 'Create key' : 'Save options'),
                  ),
                ],
                if (_original != null && _original!.revokedAt == null)
                  TextButton(onPressed: _busy ? null : _revoke, child: const Text('Revoke connection')),
                if (_original?.revokedAt != null)
                  Text('This connection was revoked.', style: OrbitText.dim(context, OrbitText.rowSecondary)),
                if (_error case final error?) Text(error, style: OrbitText.dim(context, OrbitText.rowSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
