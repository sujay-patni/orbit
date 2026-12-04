import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// F5 `people/splitwise` (PLAN D1 = A, D2): save the owner's own Splitwise API key and "Sync now". The key text lives
/// only in this widget while typed (never in route state, logs or the database); what sync finds waits in the review
/// list.
class PeopleSplitwiseScreen extends StatefulWidget {
  const PeopleSplitwiseScreen({super.key});
  @override
  State<PeopleSplitwiseScreen> createState() => _PeopleSplitwiseScreenState();
}

class _PeopleSplitwiseScreenState extends State<PeopleSplitwiseScreen> {
  static const route = 'people/splitwise';
  final _field = TextEditingController();
  bool? _hasKey;
  bool _busy = false;
  String? _error, _done;
  SplitwiseSync? _sync;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sync != null) return;
    _sync = SplitwiseSync.of(LedgerScope.read(context).runtime);
    _refreshKey();
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _refreshKey() async {
    bool has;
    try {
      has = await _sync!.keys.hasKey();
    } on Object {
      has = false;
    }
    if (mounted) setState(() => _hasKey = has);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      await action();
    } on Object {
      if (mounted) _error = 'Could not store the key on this phone.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveKey() => _run(() async {
    final key = _field.text.trim();
    if (key.isEmpty || key.contains(RegExp(r'\s'))) {
      _error = 'Paste the API key exactly as Splitwise shows it.';
      return;
    }
    await _sync!.keys.save(key);
    _field.clear();
    _done = 'Key saved on this phone.';
    await _refreshKey();
  });

  Future<void> _removeKey() => _run(() async {
    await _sync!.keys.clear();
    _done = 'Key removed.';
    await _refreshKey();
  });

  Future<void> _syncNow(SourcesUiReady ready) => _run(() async {
    final r = await _sync!.syncNow(LedgerScope.read(context), ready.generation);
    if (!mounted) return;
    if (!r.ok) {
      _error = r.message;
      return;
    }
    _done = [
      r.added == 0 ? 'No new Splitwise changes.' : '${r.added} ${r.added == 1 ? 'change' : 'changes'} to review.',
      if (r.problems > 0) '${r.problems} could not be read and will be tried again next sync.',
    ].join(' ');
  });

  @override
  Widget build(BuildContext context) => peopleSourcePage(
    route,
    'Splitwise',
    PeopleSourcesBody(
      builder: (context, ready) {
        final bound = ready.snapshot.accountOf(SourceKind.splitwise) != null;
        final open = ready.snapshot.reviews.where((r) => r.state == ReviewState.open).length;
        return peopleSourceList([
          if (!bound)
            EmptyState(
              title: 'Choose the Splitwise account first',
              message: 'Sync starts once Splitwise has an account in Orbit.',
              actionLabel: 'Set up Splitwise',
              onAction: () => peopleOpen(context, 'people/source/splitwise'),
              compact: true,
            ),
          Text('Your Splitwise API key', style: OrbitText.on(context, OrbitText.section)),
          Text(
            'Create a personal API key on Splitwise\'s developer page and paste it here. It is stored encrypted on '
            'this phone only and is never in backups. Orbit only reads from Splitwise.',
            style: OrbitText.dim(context, OrbitText.rowSecondary),
          ),
          Text(switch (_hasKey) {
            null => 'Checking…',
            true => 'A key is saved.',
            false => 'No key saved.',
          }, style: OrbitText.dim(context, OrbitText.rowSecondary)),
          TextField(
            controller: _field,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enabled: !_busy,
            decoration: InputDecoration(labelText: _hasKey == true ? 'Replace API key' : 'API key'),
          ),
          Row(
            children: [
              if (_hasKey == true) TextButton(onPressed: _busy ? null : _removeKey, child: const Text('Remove key')),
              const Spacer(),
              OutlinedButton(onPressed: _busy ? null : _saveKey, child: const Text('Save key')),
            ],
          ),
          if (_error != null) RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
          if (_done != null) Text(_done!, style: OrbitText.dim(context, OrbitText.rowSecondary)),
          FilledButton(
            onPressed: _busy || !bound || _hasKey != true ? null : () => _syncNow(ready),
            child: Text(_busy ? 'Working…' : 'Sync now'),
          ),
          TextButton(onPressed: () => peopleOpen(context, 'people/review'), child: Text('Review changes ($open)')),
          TextButton(
            onPressed: () => peopleOpen(context, 'people/cutover'),
            child: const Text('Start date and balance check'),
          ),
        ]);
      },
    ),
    busy: _busy,
  );
}
