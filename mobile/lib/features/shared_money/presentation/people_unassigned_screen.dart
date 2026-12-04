import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// F5 `people/unassigned/{source}` (PLAN D5): older entries in a shared account that no bill explains. You may say
/// which person or group each belongs to; nothing in the ledger changes, the amount only moves from "Unaccounted" to
/// that line. Optional: untagged entries simply stay Unaccounted (assigning an amount is the other way, §18.11).
class PeopleUnassignedScreen extends StatefulWidget {
  const PeopleUnassignedScreen({super.key, required this.source});
  final SourceKind source;
  @override
  State<PeopleUnassignedScreen> createState() => _PeopleUnassignedScreenState();
}

class _PeopleUnassignedScreenState extends State<PeopleUnassignedScreen> {
  static const limit = 200;
  static const none = '';
  bool _busy = false;
  String? _error;

  Future<void> _tag(SourcesUiReady ready, Tx t, String key) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final refused = await SourcesUiActions.tag(
        LedgerScope.read(context),
        ready.generation,
        ready.token,
        t.id,
        key == none ? null : key,
      );
      if (mounted && refused != null) _error = refused;
    } catch (e) {
      if (mounted) _error = peopleMessage(e, 'Could not save. Reload People.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = 'people/unassigned/${widget.source.code}';
    return peopleSourcePage(
      route,
      'Older entries',
      PeopleSourcesBody(
        builder: (context, ready) {
          final s = ready.snapshot;
          final account = ready.account(widget.source)?.account;
          if (account == null) {
            return const EmptyState(
              title: 'This shared account is missing',
              message: 'Add it in People ⋮ Shared accounts first.',
            );
          }
          final value = ready.reconciliations[widget.source];
          final people = [
            for (final p in [...s.groupsIn(widget.source), ...s.people])
              if (!p.archived) (p.id, p.name),
          ];
          final entries = SourcesEngine.unassignedEntries(s, ready.ledger, widget.source, ignore: ready.unavailable);
          final tagged = {for (final t in s.tags) t.txId: t.counterpartyId};
          return peopleSourceList([
            Text(
              'Entries in this account that no bill explains. Say who each one was with, or leave it. '
              'Nothing in your entries changes.',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            if (value != null) MoneyLine('Unaccounted', value.unassigned, account.currency),
            if (_error != null) RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
            if (people.isEmpty) const EmptyState(title: 'No people yet', message: 'Add a person first.', compact: true),
            if (entries.isEmpty) const EmptyState(title: 'Nothing unaccounted', compact: true),
            for (final t in entries.take(limit))
              Column(
                key: ValueKey('unassigned.${t.id}'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${LocalDate.fromEpochMs(t.date)} · ${t.note.trim().isEmpty ? 'No note' : t.note.trim()}',
                    style: OrbitText.on(context, OrbitText.section),
                  ),
                  MoneyLine('Effect on this account', SourcesEngine.entryEffect(t, account.id), account.currency),
                  if (people.isNotEmpty)
                    PeoplePick<String>(
                      'Person or group',
                      [(none, 'No one (Unaccounted)'), ...people],
                      tagged[t.id] ?? none,
                      (v) {
                        if (!_busy) _tag(ready, t, v);
                      },
                    ),
                  const Divider(),
                ],
              ),
            if (entries.length > limit)
              Text('Showing the newest $limit.', style: OrbitText.dim(context, OrbitText.rowSecondary)),
          ]);
        },
      ),
      busy: _busy,
    );
  }
}
