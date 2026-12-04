import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_entry_writes.dart';
import 'package:orbit/features/agent/data/agent_history.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Agents → History: every change an agent made, newest first, with Undo (F11 PLAN "History with Undo").
/// Undo reuses the agent undo checks ([AgentEntryWrites.undoFromPhone]); nothing here writes on its own.
class AgentHistoryScreen extends StatefulWidget {
  const AgentHistoryScreen({super.key});
  static const pageSize = 50;
  @override
  State<AgentHistoryScreen> createState() => _AgentHistoryScreenState();
}

class _AgentHistoryScreenState extends State<AgentHistoryScreen> {
  final _rows = <AgentChange>[];
  bool _loading = true, _more = false, _busy = false;
  String? _error;
  int? _generation;
  bool _started = false;

  LedgerStore get _store => LedgerScope.read(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      unawaited(_load(reset: true));
    }
  }

  Future<void> _load({required bool reset}) async {
    final runtime = _store.runtime;
    final generation = runtime.datasetGeneration.value;
    final last = reset || _rows.isEmpty ? null : _rows.last;
    setState(() => _loading = true);
    try {
      final page = await runtime.boundary.read(
        () =>
            AgentHistoryStore(runtime.db)
                .page(limit: AgentHistoryScreen.pageSize, beforeCreatedAt: last?.createdAt, beforeId: last?.id),
      );
      if (!mounted) return;
      setState(() {
        if (reset || generation != _generation) _rows.clear();
        _generation = generation;
        _rows.addAll(page);
        _more = page.length == AgentHistoryScreen.pageSize;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'History is unavailable. Reopen it.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _undo(AgentChange change) async {
    if (_busy) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Undo this change?'),
        content: Text(change.summary),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Undo')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    final store = _store;
    String? message;
    try {
      final writes = AgentEntryWrites(store, AgentConnectionStore.forRuntime(store.runtime));
      message = await writes.undoFromPhone(change.id, expectedGeneration: _generation ?? -1);
    } catch (_) {
      message = 'Orbit could not complete this change.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    OrbitShell.showMessage(context, message ?? 'Undone');
    await _load(reset: true);
  }

  static String _when(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.day} ${months[t.month - 1]} ${t.year}, ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final stale = _generation != null && _generation != _store.runtime.datasetGeneration.value;
    return PageFrame(
      route: 'agents/history',
      child: Column(
        children: [
          const OrbitTopBar(title: 'Agent history', back: true),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error case final error?) Text(error, style: OrbitText.dim(context, OrbitText.rowSecondary)),
                if (stale)
                  Text(
                    'Data changed. Reopen History before undoing.',
                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                  ),
                if (_rows.isEmpty && !_loading && _error == null)
                  Text('No agent changes yet.', style: OrbitText.dim(context, OrbitText.rowSecondary)),
                for (final change in _rows)
                  ListTile(
                    key: ValueKey('agent-history-${change.id}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(change.summary),
                    subtitle: Text(
                      '${change.connectionName} · ${_when(change.createdAt)}'
                      '${change.undone ? ' · Undone' : ''}',
                    ),
                    trailing: change.undoOf != null || change.undone
                        ? null
                        : TextButton(onPressed: _busy || stale ? null : () => _undo(change), child: const Text('Undo')),
                  ),
                if (_loading) Text('Loading…', style: OrbitText.dim(context, OrbitText.rowSecondary)),
                if (_more && !_loading)
                  TextButton(onPressed: () => _load(reset: false), child: const Text('Show older changes')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
