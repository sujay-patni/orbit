import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart' show OrbitButton;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// `people/link` "Merge people" (0.6 F4 PLAN §18.3 E): people are global, so two records of the same person (for
/// example a Splitwise friend and someone you added by hand) become one. Never guessed from names: you choose. Each
/// shared account's balance with them stays on its own line.
class PeopleLinkScreen extends StatefulWidget {
  const PeopleLinkScreen({super.key});
  @override
  State<PeopleLinkScreen> createState() => _PeopleLinkScreenState();
}

class _PeopleLinkScreenState extends State<PeopleLinkScreen> {
  static const route = 'people/link';
  OrbitRouteUiState? _saved;

  /// Scalar draft: name, chosen counterparty ids, original generation/token and the link id (stable across retries).
  Map<String, Object?> _draft = {};
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved != null) return;
    _saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _draft = Map<String, Object?>.from(_saved!.read<Map<String, Object?>>('people.link') ?? {});
  }

  void _remember() => _saved!.write('people.link', Map<String, Object?>.from(_draft));
  List<String> get _chosen => [...(_draft['chosen'] as List? ?? const []).cast<String>()];

  void _edit(SourcesUiReady ready, String key, Object? value) => setState(() {
    _draft.putIfAbsent('generation', () => ready.generation);
    _draft.putIfAbsent('token', () => ready.token);
    _draft[key] = value;
    _remember();
  });

  Future<void> _run(Future<String?> Function() action, String done) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final refused = await action();
      if (!mounted) return;
      if (refused != null) {
        _error = refused;
      } else {
        _draft = {};
        _remember();
        OrbitShell.showMessage(context, done);
      }
    } catch (e) {
      if (mounted) _error = peopleMessage(e, 'Could not save. Reload People and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(SourcesUiReady ready) => _run(
    () => SourcesUiActions.merge(
      LedgerScope.read(context),
      _draft['generation'] as int? ?? ready.generation,
      _draft['token'] as String? ?? ready.token,
      _chosen,
      (_draft['name'] as String? ?? '').trim(),
    ),
    'People merged',
  );

  @override
  Widget build(BuildContext context) => peopleSourcePage(
    route,
    'Merge people',
    PeopleSourcesBody(
      builder: (context, ready) {
        final s = ready.snapshot;
        final free = s.people.where((p) => !p.archived).toList()..sort((a, b) => a.name.compareTo(b.name));
        final chosen = _chosen;
        String label(Counterparty p) => p.externalId == null ? p.name : '${p.name} · Splitwise';
        return peopleSourceList([
          Text(
            'Choose two or more records of the same person to make them one. Orbit never guesses from names. '
            'Balances stay separate for each shared account.',
            style: OrbitText.dim(context, OrbitText.rowSecondary),
          ),
          if (free.length < 2)
            const EmptyState(
              title: 'Not enough people',
              message: 'Add at least two people before merging them.',
              compact: true,
            )
          else ...[
            PeopleField('Name for this person', _draft['name'] as String? ?? '', (v) => _edit(ready, 'name', v)),
            // Labelled 48 dp rows (§18.13), like the group form's members.
            for (final p in free)
              CheckboxListTile(
                key: ValueKey('link.${p.id}'),
                value: chosen.contains(p.id),
                title: Text(label(p)),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                onChanged: (on) => _edit(ready, 'chosen', on == true ? [...chosen, p.id] : (chosen..remove(p.id))),
              ),
            if (_error != null) RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
            OrbitButton.primary(
              label: _busy ? 'Saving…' : 'Merge ${chosen.length} people',
              onPressed: _busy || chosen.length < 2 ? null : () => _save(ready),
            ),
          ],
          if (free.length < 2 && _error != null)
            RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
        ]);
      },
    ),
    busy: _busy,
  );
}
