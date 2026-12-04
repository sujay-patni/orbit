import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/sources_review.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// F5 `people/cutover` (PLAN D4, D5, D10): the Splitwise start date, "Orbit's Splitwise account ₹X vs Splitwise says
/// ₹Y", what waits to be matched, and repeats that still post into the Splitwise account (opened in the repeat
/// editor, where you end them yourself). Nothing here resets a balance or invents opening debts.
class PeopleCutoverScreen extends StatefulWidget {
  const PeopleCutoverScreen({super.key});
  @override
  State<PeopleCutoverScreen> createState() => _PeopleCutoverScreenState();
}

class _PeopleCutoverScreenState extends State<PeopleCutoverScreen> {
  static const route = 'people/cutover';
  OrbitRouteUiState? _saved;
  String _date = '';
  bool _busy = false;
  String? _error;
  int? _remote;
  String? _remoteFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved != null) return;
    _saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _date = _saved!.read<String>('people.cutover') ?? '';
  }

  Future<void> _loadRemote(String currency) async {
    if (_remoteFor == currency) return;
    _remoteFor = currency;
    int? value;
    try {
      value = await SplitwiseSync.of(LedgerScope.read(context).runtime).keys.remoteBalance(currency);
    } on Object {
      value = null;
    }
    if (mounted) setState(() => _remote = value);
  }

  Future<void> _save(SourcesUiReady ready, int? day) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final refused = await SourcesReview(SourcesRepository(LedgerScope.read(context)))
          .setCutover(ready.generation, day);
      if (!mounted) return;
      if (refused != null) {
        _error = refused;
      } else {
        _date = '';
        _saved!.write('people.cutover', null);
        OrbitShell.showMessage(context, day == null ? 'Start date removed' : 'Start date saved');
      }
    } catch (e) {
      if (mounted) _error = peopleMessage(e, 'Could not save the start date.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _saveTyped(SourcesUiReady ready) {
    final int day;
    try {
      day = LocalDate.fromEpochMs(peopleDate(_date.trim())).epochDay;
    } catch (e) {
      setState(() => _error = 'Enter the start date as YYYY-MM-DD.');
      return;
    }
    _save(ready, day);
  }

  @override
  Widget build(BuildContext context) => peopleSourcePage(
    route,
    'Splitwise start date',
    PeopleSourcesBody(
      builder: (context, ready) {
        final s = ready.snapshot;
        final account = ready.ledger.accounts
            .where((a) => a.id == s.accountOf(SourceKind.splitwise) && !a.deleted)
            .firstOrNull;
        if (account == null) {
          return EmptyState(
            title: 'Choose the Splitwise account first',
            message: 'The start date applies to the Splitwise account in Orbit.',
            actionLabel: 'Set up Splitwise',
            onAction: () => peopleOpen(context, 'people/source/splitwise'),
          );
        }
        _loadRemote(account.currency);
        final cutover = s.cutovers.where((c) => c.source == SourceKind.splitwise).firstOrNull;
        final value = ready.reconciliations[SourceKind.splitwise];
        final waiting = s.reviews
            .where((r) => r.state == ReviewState.open && r.kind == ReviewKind.beforeCutover)
            .length;
        final repeats = SourcesEngine.repeatsIntoSource(s, ready.ledger.recurring, SourceKind.splitwise);
        return peopleSourceList([
          Text(
            'Bills before the start date are only matched to entries you already typed. Bills from it onwards are '
            'entered. Your Splitwise account balance is never reset.',
            style: OrbitText.dim(context, OrbitText.rowSecondary),
          ),
          Text(
            cutover == null ? 'No start date yet' : 'Start date: ${LocalDate.ofEpochDay(cutover.date)}',
            style: OrbitText.on(context, OrbitText.section),
          ),
          PeopleField('Start date (YYYY-MM-DD)', _date, (v) {
            _date = v;
            _saved!.write('people.cutover', v);
          }),
          Row(
            children: [
              if (cutover != null)
                TextButton(onPressed: _busy ? null : () => _save(ready, null), child: const Text('Remove start date')),
              const Spacer(),
              FilledButton(
                onPressed: _busy ? null : () => _saveTyped(ready),
                child: Text(_busy ? 'Saving…' : 'Save start date'),
              ),
            ],
          ),
          if (_error != null) RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
          const Divider(),
          Text('Balance check', style: OrbitText.on(context, OrbitText.section)),
          if (value != null) ...[
            MoneyLine("Orbit's Splitwise account", value.accountBalance, account.currency),
            if (_remote != null) ...[
              MoneyLine('Splitwise says', _remote!, account.currency),
              MoneyLine('Difference', value.accountBalance - _remote!, account.currency),
            ] else
              Text('Sync now to see what Splitwise says.', style: OrbitText.dim(context, OrbitText.rowSecondary)),
            MoneyLine('Unassigned', value.unassigned, account.currency),
          ],
          const Divider(),
          Text(
            waiting == 0 ? 'Nothing waits to be matched' : '$waiting before the start date to match',
            style: OrbitText.on(context, OrbitText.section),
          ),
          if (waiting > 0)
            TextButton(onPressed: () => peopleOpen(context, 'people/review'), child: const Text('Match in review')),
          const Divider(),
          Text('Repeats into the Splitwise account', style: OrbitText.on(context, OrbitText.section)),
          if (repeats.isEmpty)
            Text('None.', style: OrbitText.dim(context, OrbitText.rowSecondary))
          else ...[
            Text(
              'Splitwise bills now come through review, so these may count twice. Open one to end it.',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            for (final r in repeats)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r.note.trim().isEmpty ? 'Repeat' : r.note),
                subtitle: Text('Next ${LocalDate.fromEpochMs(r.nextDate)}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => OrbitShell.of(context).nav.newTx<void>(preset: 'rec:${r.id}'),
              ),
          ],
        ]);
      },
    ),
    busy: _busy,
  );
}
