import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart' show OrbitButton;
import 'package:orbit/core/design_system/feedback/orbit_snack_bar.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/features/shared_money/presentation/people_review_screen.dart'
    show privateMonthOptions, privateMonthKey, privateMonthDay;
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart' show Refused, Failed;
import 'package:orbit/shared/ledger/domain/models.dart' show Account;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// The default's name ("Splitwise", "Splitkaro", "Borrow"), or "Shared account" for any other shared account.
/// Screens with the read model use `sharedName`, which shows the account's own name.
String peopleSourceLabel(SourceKind source) => source.defaultName ?? 'Shared account';

/// Add account with the type preset to Shared (PLAN §18.3 H): the existing Add account screen, no new form.
const newSharedAccountRoute = 'accountEdit/new?kind=shared';

void peopleOpen(BuildContext context, String route) => OrbitShell.of(context).nav.push<void>(route);

/// Existing F9 page/state components; the model is the sole source of validated display data.
class PeopleSourcesBody extends StatelessWidget {
  const PeopleSourcesBody({
    super.key,
    required this.builder,
    this.fallbackRoute,
    this.fallbackTitle,
    this.fallbackBusy = false,
  });
  final bool fallbackBusy;
  final String? fallbackRoute, fallbackTitle;
  final Widget Function(BuildContext, SourcesUiReady) builder;
  @override
  Widget build(BuildContext context) {
    final adapter = SourcesUiAdapter.of(LedgerScope.read(context).runtime);
    return ValueListenableBuilder<SourcesLoadState>(
      valueListenable: adapter.state,
      builder: (context, state, _) {
        if (state is SourcesUiReady) return builder(context, state);
        final child = state is SourcesUnavailable
            ? ErrorState(message: state.reason, onRetry: state.retryable ? adapter.refresh : null)
            : const LoadingState(label: 'Loading shared records…');
        return fallbackRoute == null
            ? child
            : peopleSourcePage(fallbackRoute!, fallbackTitle!, child, busy: fallbackBusy);
      },
    );
  }
}

Widget peopleSourcePage(String route, String title, Widget child, {bool busy = false}) => PageFrame(
  route: route,
  ownsBar: false,
  onBack: busy ? () {} : null,
  child: Column(
    children: [
      OrbitTopBar(title: title, back: true, onBack: busy ? () {} : null),
      Expanded(child: child),
    ],
  ),
);
Widget peopleSourceList(List<Widget> rows) => ListView(
  padding: const EdgeInsets.all(16),
  children: rows.expand((row) => [row, const SizedBox(height: 12)]).toList(),
);

class PeopleSourceScreen extends StatefulWidget {
  const PeopleSourceScreen({super.key, required this.source});
  final SourceKind source;
  @override
  State<PeopleSourceScreen> createState() => _PeopleSourceScreenState();
}

class _PeopleSourceScreenState extends State<PeopleSourceScreen> {
  OrbitRouteUiState? _saved;
  Map<String, Object?> _draft = {};
  bool _busy = false;
  String? _error;
  void remember() => _saved!.write('people.setup', Map<String, Object?>.from(_draft));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved != null) return;
    _saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _draft = Map<String, Object?>.from(_saved!.read<Map<String, Object?>>('people.setup') ?? {});
    _error = _draft['error'] as String?;
  }

  void edit(SourcesUiReady ready, String key, Object? value) => setState(() {
    _draft.putIfAbsent('generation', () => ready.generation);
    _draft.putIfAbsent('token', () => ready.token);
    _draft[key] = value;
    remember();
  });
  Future<void> save(SourcesUiReady ready) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final account = _draft['account'] as String? ?? ready.snapshot.accountOf(widget.source);
      if (account == null) {
        review('Choose the existing account for this app.');
      }
      final name = (_draft['name'] as String? ?? '').trim();
      final id = _draft.putIfAbsent('personId', () => const Uuid().v4()) as String;
      remember();
      final result = await SourcesUiActions.setup(
        LedgerScope.read(context),
        _draft['generation'] as int? ?? ready.generation,
        _draft['token'] as String? ?? ready.token,
        widget.source,
        account,
        person: name.isEmpty
            ? null
            : Counterparty(
                id: id,
                source: _draft['group'] == true ? widget.source : null,
                name: name,
                group: _draft['group'] == true,
              ),
      );
      if (!mounted) return;
      if (result != null) {
        _error = result;
      } else {
        _draft = {};
        _error = null;
        OrbitShell.showMessage(context, 'Setup saved');
      }
    } catch (e) {
      if (mounted) _error = peopleMessage(e, 'Could not save setup. Review the account and person.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _draft['error'] = _error;
          remember();
        });
      }
    }
  }

  Future<void> createAccount(SourcesUiReady ready, String currency) async {
    final source = widget.source;
    final name = peopleSourceLabel(source);
    final repository = SourcesRepository(LedgerScope.read(context));
    final previous = ready.snapshot.accountOf(source);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(previous == null ? 'Create $name account?' : 'Repair $name account?'),
        content: Text('$name · Shared · $currency\nOpening balance: 0'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create and link')),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final (result, account) = await repository.createSourceAccount(
      ready.generation,
      source,
      currency: currency,
      expectedBinding: previous,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      switch (result) {
        case Failed(:final message) || Refused(:final message):
          _error = message;
        default:
          _draft = {};
      }
      remember();
    });
    if (_error != null) return;
    final messenger = ScaffoldMessenger.of(context);
    if (account != null) {
      OrbitSnackBar.showWithAction(
        messenger,
        content: Text('$name account linked'),
        actionLabel: 'Undo',
        onAction: () async {
          final undo = await repository.undoSourceAccount(ready.generation, source, account);
          if (!messenger.mounted) return;
          final message = switch (undo) {
            Failed(:final message) || Refused(:final message) => message,
            _ => 'Account setup undone',
          };
          messenger.showSnackBar(SnackBar(content: Text(message)));
        },
      );
    }
    if (source == SourceKind.splitwise) peopleOpen(context, 'people/splitwise');
  }

  Future<void> chooseExisting(SourcesUiReady ready, List<Account> accounts, Account? suggested) async {
    final choice = await showModalBottomSheet<Account>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final account in [?suggested, ...accounts.where((a) => a.id != suggested?.id)])
              ListTile(
                title: Text('${account.name} (${account.currency})'),
                subtitle: account.id == suggested?.id ? const Text('Suggested') : null,
                onTap: () => Navigator.pop(context, account),
              ),
            if (accounts.isEmpty) const ListTile(title: Text('No eligible accounts yet')),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      edit(ready, 'account', choice.id);
      await save(ready);
      if (mounted && _error == null && widget.source == SourceKind.splitwise) peopleOpen(context, 'people/splitwise');
    }
  }

  @override
  Widget build(BuildContext context) => peopleSourcePage(
    'people/source/${widget.source.code}',
    peopleSourceLabel(widget.source),
    PeopleSourcesBody(
      builder: (context, ready) {
        final s = ready.snapshot;
        final shared = ready.account(widget.source);
        final accountId = _draft['account'] as String? ?? shared?.account.id;
        final bound = shared?.account;
        final value = ready.reconciliations[widget.source];
        // This account's groups, and the people with a balance in it (people are global).
        final inAccount = {
          for (final b in ready.balances)
            if (b.source == widget.source) ?b.counterpartyId,
        };
        final parties = [
          ...s.groupsIn(widget.source).where((p) => !p.archived),
          ...s.people.where((p) => !p.archived && inAccount.contains(p.id)),
        ];
        final others = {
          for (final a in ready.accounts)
            if (a.kind != widget.source) a.account.id,
        };
        final accounts = ready.ledger.accounts
            .where((a) => !a.deleted && !a.transferAsExpense && !others.contains(a.id))
            .toList();
        final offersSetup = widget.source.isDefault;
        final currency = ready.ledger.currencies.where((c) => c.main).firstOrNull?.code;
        final name = bound?.name ?? peopleSourceLabel(widget.source);
        final suggested = accounts
            .where((a) => a.currency == currency && a.name.trim().toLowerCase() == name.toLowerCase())
            .firstOrNull;
        return peopleSourceList([
          Text('All recorded dates', style: OrbitText.dim(context, OrbitText.rowSecondary)),
          if (bound != null && value != null) ...[
            Text(bound.name, style: OrbitText.on(context, OrbitText.section)),
            MoneyLine('Recorded balance', value.accountBalance, bound.currency),
            MoneyLine('Unaccounted', value.unassigned, bound.currency),
            // §18.14: any amount may be assigned, so Assign is offered even when Unaccounted is zero.
            OrbitButton.primary(
              label: 'Assign to a person or group',
              onPressed: _busy ? null : () => peopleOpen(context, 'people/assign/${widget.source.code}'),
            ),
            TextButton(
              onPressed: _busy ? null : () => peopleOpen(context, 'people/unassigned/${widget.source.code}'),
              child: const Text('Assign older entries to people'),
            ),
          ] else if (offersSetup) ...[
            Text(
              s.accountOf(widget.source) == null ? 'Set up the $name account' : 'The linked $name account is missing.',
            ),
            if (suggested != null)
              TextButton(
                onPressed: _busy ? null : () => chooseExisting(ready, accounts, suggested),
                child: Text('Suggested account: ${suggested.name}'),
              )
            else if (currency != null)
              FilledButton(
                onPressed: _busy ? null : () => createAccount(ready, currency),
                child: Text(s.accountOf(widget.source) == null ? 'Create $name account' : 'Repair source account'),
              ),
            OutlinedButton(
              onPressed: _busy ? null : () => chooseExisting(ready, accounts, suggested),
              child: const Text('Use an existing account'),
            ),
          ] else
            const EmptyState(
              title: 'Choose a source account',
              message: 'Select the account you already use for this app.',
              compact: true,
            ),
          if (widget.source == SourceKind.splitwise && bound != null)
            OutlinedButton(
              onPressed: _busy ? null : () => peopleOpen(context, 'people/splitwise'),
              child: const Text('API key and Sync now'),
            ),
          if (widget.source == SourceKind.splitwise && bound != null)
            FilledButton(
              onPressed: _busy ? null : () => peopleOpen(context, 'people/review'),
              child: Text('Review changes (${s.reviews.where((r) => r.state == ReviewState.open).length})'),
            ),
          if (widget.source != SourceKind.splitwise)
            FilledButton(
              onPressed: bound == null || _busy
                  ? null
                  : () => peopleOpen(
                      context,
                      'people/record?account=${Uri.encodeQueryComponent(widget.source.code)}',
                    ),
              child: const Text('Record shared money'),
            ),
          Text('People and groups', style: OrbitText.on(context, OrbitText.section)),
          if (parties.isEmpty)
            EmptyState(
              title: 'No people yet',
              message: widget.source == SourceKind.splitwise
                  ? 'No Splitwise people are stored.'
                  : 'Add a person below.',
              compact: true,
            ),
          for (final person in parties)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(person.name),
              trailing: const Icon(Icons.chevron_right),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (person.group) Text('Group', style: OrbitText.dim(context, OrbitText.rowSecondary)),
                  for (final balance in ready.balances.where(
                    (b) => b.source == widget.source && b.counterpartyId == person.id,
                  ))
                    MoneyLine(balance.amount > 0 ? 'Owes you' : 'You owe', balance.amount.abs(), balance.currency),
                ],
              ),
              onTap: () => peopleOpen(context, 'people/counterparty/${Uri.encodeComponent(person.id)}'),
            ),
          for (final bill in s.bills.where((b) => b.source == widget.source && b.counterpartyId == null))
            ListTile(
              title: Text(bill.title),
              subtitle: const Text('No person assigned'),
              onTap: () => peopleOpen(context, 'people?item=${Uri.encodeQueryComponent(bill.id)}'),
            ),
          const Divider(),
          Text('Account and people', style: OrbitText.on(context, OrbitText.section)),
          PeoplePick<String>(
            'Source account',
            [for (final a in accounts) (a.id, '${a.name} (${a.currency})')],
            accountId,
            (id) => edit(ready, 'account', id),
          ),
          if (widget.source != SourceKind.splitwise) ...[
            PeopleField(
              'New person or group (optional)',
              _draft['name'] as String? ?? '',
              (v) => edit(ready, 'name', v),
            ),
            PeopleToggle('Group', _draft['group'] == true, (v) => edit(ready, 'group', v)),
          ],
          if (_error != null) RefusedNotice(message: _error!),
          FilledButton(onPressed: _busy ? null : () => save(ready), child: Text(_busy ? 'Saving…' : 'Save setup')),
        ]);
      },
    ),
    busy: _busy,
  );
}

/// D6 on an accepted bill: move only your own share to another month. Saves at once; a refusal is shown.
class PrivateMonthPicker extends StatefulWidget {
  const PrivateMonthPicker({super.key, required this.ready, required this.bill});
  final SourcesUiReady ready;
  final SourceBill bill;
  @override
  State<PrivateMonthPicker> createState() => _PrivateMonthPickerState();
}

class _PrivateMonthPickerState extends State<PrivateMonthPicker> {
  bool _busy = false;
  String? _error;

  Future<void> _choose(String key) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await SourcesUiActions.privateMonth(
        LedgerScope.read(context),
        widget.ready.generation,
        widget.bill,
        privateMonthDay(key) ?? widget.bill.date,
      );
      if (!mounted) return;
      switch (r) {
        case Refused(:final message) || Failed(:final message):
          _error = message;
        default:
          OrbitShell.showMessage(context, 'Month saved');
      }
    } catch (e) {
      if (mounted) _error = peopleMessage(e, 'Could not move your share. Reload People.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PeoplePick<String>(
        'Count my share in',
        privateMonthOptions(widget.bill.date),
        privateMonthKey(widget.bill),
        _choose,
      ),
      if (widget.bill.privateDate != null)
        Text(
          'Splitwise date stays ${LocalDate.ofEpochDay(widget.bill.date)}.',
          style: OrbitText.dim(context, OrbitText.rowSecondary),
        ),
      if (_error != null) RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
    ],
  );
}
