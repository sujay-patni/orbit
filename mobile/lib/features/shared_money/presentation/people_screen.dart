import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/rules/rules.dart' show RuleDialogOverlay;
import 'package:orbit/features/shared_money/data/shared_drift_adapter.dart';
import 'package:orbit/features/shared_money/data/shared_repository.dart';
import 'package:orbit/features/shared_money/domain/shared_commands.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// 0.3 People records (shared bills, claims, repayments), shown as **Older records** from 0.6 (F4 D4).
/// Reads the runtime's coherent SharedDriftAdapter state and submits every change atomically
/// through it; never writes the DAO directly and never shows a fabricated empty Ready state.
///
/// With [readOnly] (how 0.6 opens it) nothing new can be made: no people, bills, claims or repayments, no
/// edits. The only actions left free an entry: "Remove shared details" (the bill's report effect ends; the bank
/// entry counts in full again, as its dialog previews) and "Review unlink" for a repayment.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({
    super.key,
    this.initialItemId,
    this.initialCurrency,
    this.initialDirection,
    this.onOpenPersonalSpending,
    this.sourceFilter,
    this.readOnly = false,
  });
  final String? initialItemId, initialCurrency;
  final DebtDirection? initialDirection;
  final VoidCallback? onOpenPersonalSpending;
  final Widget? sourceFilter;
  final bool readOnly;
  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  OrbitRouteUiState? saved;
  String? dialog, selectedItem, selectedParty, currencyFilter, error;
  DebtDirection? directionFilter;
  bool busy = false;

  /// The form owns the exact observed state; it is never silently rebased across restore/edit.
  SharedReady? observed;

  SharedDriftAdapter get adapter => SharedDriftAdapter.of(LedgerScope.read(context).runtime);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    T? restore<T>(String key, T? initial) => saved!.contains(key) ? saved!.read<T>(key) : initial;
    selectedItem = restore('item', widget.initialItemId);
    selectedParty = restore<String>('party', null);
    currencyFilter = restore('currency', widget.initialCurrency);
    final direction = restore<String>(
      'direction',
      widget.initialDirection?.code,
    );
    directionFilter = direction == null ? null : enumFromCode(DebtDirection.values, direction, (d) => d.code);
  }

  void update(VoidCallback change) => setState(() {
    change();
    saved!.write('item', selectedItem);
    saved!.write('party', selectedParty);
    saved!.write('currency', currencyFilter);
    saved!.write('direction', directionFilter?.code);
  });

  void open(SharedReady ready, String kind) => setState(() {
    observed = ready;
    error = null;
    dialog = kind;
  });

  void close() => setState(() => dialog = null);

  Future<void> save(SharedChange change) async {
    final expected = observed;
    if (expected == null || busy) return;
    setState(() => busy = true);
    try {
      final result = await adapter.submit(expected, change);
      if (!mounted) return;
      setState(() {
        switch (result) {
          case SharedSaved():
            dialog = null;
            error = null;
          case SharedStale():
            error = 'Data changed. Close this form and review the latest records before saving.';
          case SharedFailed(:final message):
            error = message;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not save. Review the latest records before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void trySave(SharedChange Function() build) {
    try {
      save(build());
    } catch (e) {
      setState(() => error = peopleMessage(e, 'Review this form.'));
    }
  }

  /// Back unwinds item, then person filter.
  VoidCallback? backHandler() {
    if (dialog != null && observed != null) return busy ? () {} : close;
    if (selectedItem != null) return () => update(() => selectedItem = null);
    if (selectedParty != null) return () => update(() => selectedParty = null);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final ledger = LedgerScope.of(context).state;
    return ValueListenableBuilder<SharedLoadState>(
      valueListenable: adapter.repository.state,
      builder: (context, load, _) {
        final ready = load is SharedReady ? load : null;
        final item = ready?.snapshot.items.where((i) => i.id == selectedItem).firstOrNull;
        if (ready != null && selectedItem != null && item == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || selectedItem == null) return;
            if (adapter.repository.state.value case SharedReady(:final snapshot)
                when !snapshot.items.any((i) => i.id == selectedItem)) {
              update(() {
                selectedItem = null;
                error = 'This shared item is no longer available.';
              });
            }
          });
        }
        final back = backHandler();
        final body = Column(
          children: [
            OrbitTopBar(
              title: item?.title ?? (widget.readOnly ? 'Older records' : 'People & reimbursements'),
              back: true,
              onBack: back,
            ),
            if (widget.sourceFilter != null) widget.sourceFilter!,
            Expanded(
              child: ListView(
                key: const PageStorageKey('people'),
                padding: const EdgeInsets.all(16),
                children: [
                  ...switch (load) {
                    SharedLoading() => [
                      const Text('Loading people and repayments…'),
                    ],
                    SharedInvalid(:final message) => [
                      Text(
                        message,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    SharedReady() =>
                      item == null ? overview(context, load, ledger) : detail(context, load, ledger, item),
                  },
                  if (dialog == null && error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ].expand((w) => [w, const SizedBox(height: 10)]).toList(),
              ),
            ),
          ],
        );
        final form = dialog == null || observed == null ? null : this.form(ledger, observed!, dialog!);
        return PageFrame(
          route: widget.readOnly ? 'people/older' : 'people',
          onBack: back,
          child: form == null
              ? body
              : RuleDialogOverlay(
                  busy: busy,
                  dismiss: close,
                  dialog: form,
                  child: body,
                ),
        );
      },
    );
  }

  int get through => LocalDate.today().plusDays(1).startOfDayEpochMs - 1;

  List<Widget> overview(
    BuildContext context,
    SharedReady ready,
    LedgerView ledger,
  ) {
    final data = ready.snapshot;
    final owed = SharedEngine.outstanding(data, through: through);
    final groups = <(String, DebtDirection), List<SharedOutstanding>>{};
    for (final o in owed) {
      if ((selectedParty == null || o.partyId == selectedParty) &&
          (currencyFilter == null || o.currency == currencyFilter) &&
          (directionFilter == null || o.direction == directionFilter)) {
        groups.putIfAbsent((o.currency, o.direction), () => []).add(o);
      }
    }
    int? total(
      List<SharedOutstanding> rows,
      int Function(SharedOutstanding) f,
    ) {
      try {
        return rows.fold<int>(0, (a, r) => addExact(a, f(r)));
      } catch (_) {
        return null;
      }
    }

    final items =
        [
          for (final (index, i) in data.items.indexed)
            if ((currencyFilter == null || i.currency == currencyFilter) &&
                data.debts.any(
                  (d) =>
                      d.itemId == i.id &&
                      (selectedParty == null || d.partyId == selectedParty) &&
                      (directionFilter == null || d.direction == directionFilter),
                ))
              (index, i),
        ]..sort((a, b) {
          final byDate = b.$2.date.compareTo(a.$2.date);
          return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
        });
    return [
      Text(
        "As of ${LocalDate.today()} · amounts in each item's currency",
        style: Theme.of(context).textTheme.bodySmall,
      ),
      for (final MapEntry(key: (currency, direction), value: rows) in groups.entries) ...[
        if (total(rows, (r) => r.recoverable) case final recognised?)
          MoneyLine(
            direction == DebtDirection.receive ? 'To receive' : 'To pay',
            recognised,
            currency,
          )
        else
          Text('$currency total unavailable: exceeds supported range.'),
        if (total(rows, (r) => r.pending) case final pending?)
          if (pending > 0) MoneyLine('Pending claims · excluded above', pending, currency) else const SizedBox.shrink()
        else
          const Text('Pending claims total unavailable.'),
      ],
      if (widget.readOnly)
        Text(
          'Records made before Orbit 0.6. They keep their effect on Personal spending.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      if (data.items.isEmpty)
        Text(
          widget.readOnly
              ? 'No older records.'
              : 'No shared expenses yet. Add a person, then split a bill or track a claim.',
        ),
      if (!widget.readOnly) ...[
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => open(ready, 'party'),
              child: const Text('Add person / organisation'),
            ),
            if (widget.onOpenPersonalSpending != null)
              TextButton(
                onPressed: widget.onOpenPersonalSpending,
                child: const Text('Personal spending'),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => open(ready, 'bill'),
              child: const Text('Share expense'),
            ),
            TextButton(
              onPressed: () => open(ready, 'claim'),
              child: const Text('New claim'),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => open(ready, 'repay'),
            child: const Text('Record / link repayment'),
          ),
        ),
      ],
      if (currencyFilter != null || directionFilter != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => update(() {
              currencyFilter = null;
              directionFilter = null;
            }),
            child: const Text('Clear currency / direction filter'),
          ),
        ),
      if (selectedParty != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => update(() => selectedParty = null),
            child: const Text('Show everyone'),
          ),
        ),
      for (final person in data.parties)
        InkWell(
          onTap: () => update(() => selectedParty = person.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    person.name + (person.archived ? ' · archived' : ''),
                  ),
                ),
                // Buttons wrap under each other at large text sizes rather than overflowing.
                if (!widget.readOnly)
                  Flexible(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => open(ready, 'party:${person.id}'),
                          child: const Text('Edit'),
                        ),
                        TextButton(
                          onPressed: () {
                            observed = ready;
                            trySave(
                              () => SharedChange(
                                data.copyWith(
                                  parties: [
                                    for (final p in data.parties)
                                      p.id == person.id ? p.copyWith(archived: !p.archived) : p,
                                  ],
                                ),
                              ),
                            );
                          },
                          child: Text(person.archived ? 'Reopen' : 'Archive'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      for (final (_, i) in items)
        Card.outlined(
          margin: EdgeInsets.zero,
          child: InkWell(
            onTap: () => update(() => selectedItem = i.id),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(i.title),
                  MoneyLine('Your share', i.ownShare, i.currency),
                  Text(
                    i.kind == SharedKind.claim ? 'Claim · ${i.claimStatus.code.toLowerCase()}' : 'Shared bill',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
  }

  List<Widget> detail(
    BuildContext context,
    SharedReady ready,
    LedgerView ledger,
    SharedItem item,
  ) {
    final data = ready.snapshot;
    final owed = SharedEngine.outstanding(data, through: through);
    final debts = data.debts.where((d) => d.itemId == item.id).toList();
    int? cost;
    if (item.kind == SharedKind.claim) {
      try {
        cost = SharedEngine.personalProjection(data, ledger.txs).extraExpenses
            .where((e) => e.itemId == item.id && e.date <= through)
            .fold<int>(item.total, (a, e) => addExact(a, e.amount));
      } catch (_) {}
    }
    final paymentIds = {
      for (final a in data.applications)
        if (debts.any((d) => d.id == a.debtId)) a.settlementId,
    };
    final adjustments = [
      for (final a in data.adjustments)
        if (debts.any((d) => d.id == a.debtId)) a,
    ];
    // Equal sort keys retain their input order.
    final ordered = [...adjustments.indexed]
      ..sort((a, b) {
        final c = a.$2.date.compareTo(b.$2.date);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    return [
      MoneyLine('Full bill', item.total, item.currency),
      MoneyLine(
        item.kind == SharedKind.claim ? 'Own cost if full claim is recovered' : 'Your share',
        item.ownShare,
        item.currency,
      ),
      if (item.kind == SharedKind.claim)
        if (cost != null)
          MoneyLine('Personal cost recognised to date', cost, item.currency)
        else
          const Text('Personal cost is unavailable.'),
      Text(
        item.sourceTxId == null
            ? 'Paid by ${data.parties.where((p) => p.id == item.payerPartyId).firstOrNull?.name}. No movement in your bank.'
            : 'Actual expense remains in your account history.',
      ),
      for (final d in debts) ...[
        Text(
          data.parties.where((p) => p.id == d.partyId).firstOrNull?.name ?? '',
        ),
        if (owed.where((o) => o.debtId == d.id).firstOrNull case final o?) ...[
          MoneyLine(
            d.direction == DebtDirection.receive ? 'Still to receive' : 'Still to pay',
            o.recoverable,
            item.currency,
          ),
          if (o.pending > 0) MoneyLine('Pending recognition', o.pending, item.currency),
          MoneyLine('Settled', o.paid, item.currency),
        ] else
          const Text("Future dated · excluded from today's totals"),
        if (!widget.readOnly)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => open(ready, 'adjust:${d.id}'),
              child: const Text('Recovery / write-off / correction'),
            ),
          ),
      ],
      if (item.kind == SharedKind.claim && !widget.readOnly)
        Wrap(
          spacing: 8,
          children: [
            for (final status in ClaimStatus.values)
              TextButton(
                onPressed: () {
                  observed = ready;
                  trySave(
                    () => SharedChange(
                      data.copyWith(
                        items: [
                          for (final i in data.items) i.id == item.id ? i.copyWith(claimStatus: status) : i,
                        ],
                      ),
                    ),
                  );
                },
                child: Text('Mark ${status.code.toLowerCase()}'),
              ),
          ],
        ),
      Wrap(
        spacing: 8,
        children: [
          if (!widget.readOnly)
            TextButton(
              onPressed: () => open(ready, 'edit'),
              child: const Text('Edit title / note'),
            ),
          TextButton(
            onPressed: () => open(ready, 'remove'),
            child: const Text('Remove shared details'),
          ),
        ],
      ),
      Text('Payment history', style: Theme.of(context).textTheme.titleMedium),
      for (final p in data.settlements)
        if (paymentIds.contains(p.id)) ...[
          MoneyLine(
            '${peopleDay(p.date)} · repayment',
            data.applications.where((a) => a.settlementId == p.id).fold<int>(0, (a, v) => addExact(a, v.amount)),
            p.currency,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => open(ready, 'unlink:${p.id}'),
              child: const Text('Review unlink / undo'),
            ),
          ),
        ],
      for (final (_, a) in ordered)
        MoneyLine(
          '${peopleDay(a.date)} · ${enumLabel(a.kind.code)}',
          a.amount,
          item.currency,
        ),
    ];
  }

  Widget? form(LedgerView ledger, SharedReady base, String kind) {
    final data = base.snapshot;
    if (kind == 'party' || kind.startsWith('party:')) {
      final editing = kind == 'party' ? null : data.parties.where((p) => p.id == kind.substring(6)).firstOrNull;
      return PartyForm(
        key: ValueKey(kind),
        busy: busy,
        error: error,
        close: close,
        initial: editing,
        save: (name, type) => trySave(() {
          final person = SharedParty(
            id: editing?.id ?? const Uuid().v4(),
            name: name.trim(),
            kind: type,
            archived: editing?.archived ?? false,
          );
          return SharedChange(
            data.copyWith(
              parties: [
                ...data.parties.where((p) => p.id != person.id),
                person,
              ],
            ),
          );
        }),
      );
    }
    if (kind == 'bill' || kind == 'claim') {
      return AmountEditorReveal(
        child: BillForm(
          key: ValueKey(kind),
          ledger: ledger,
          data: data,
          claim: kind == 'claim',
          busy: busy,
          error: error,
          close: close,
          save: (c) => trySave(() => c),
        ),
      );
    }
    if (kind == 'repay') {
      return AmountEditorReveal(
        child: RepaymentForm(
          ledger: ledger,
          data: data,
          busy: busy,
          error: error,
          close: close,
          save: (c) => trySave(() => c),
        ),
      );
    }
    if (kind.startsWith('adjust:')) {
      return AmountEditorReveal(
        child: AdjustmentForm(
          key: ValueKey(kind),
          data: data,
          debt: kind.substring(7),
          busy: busy,
          error: error,
          close: close,
          save: (c) => trySave(() => c),
        ),
      );
    }
    if (kind == 'edit') {
      final editing = data.items.where((i) => i.id == selectedItem).firstOrNull;
      if (editing == null) return null;
      return _EditForm(
        key: ValueKey('edit:${editing.id}'),
        item: editing,
        busy: busy,
        error: error,
        close: close,
        save: (title, note) => trySave(
          () => SharedChange(
            data.copyWith(
              items: [
                for (final i in data.items) i.id == editing.id ? i.copyWith(title: title.trim(), note: note) : i,
              ],
            ),
          ),
        ),
      );
    }
    if (kind == 'remove') {
      return PeopleFormShell(
        title: 'Remove shared details?',
        busy: busy,
        error: error,
        close: close,
        save: () => trySave(() => SharedCommands.removeItem(data, selectedItem!)),
        children: const [
          Text(
            'This removes sharing and adjustment history. The original bank expense stays and counts in full again. Repayments must be unlinked first.',
          ),
        ],
      );
    }
    if (kind.startsWith('unlink:')) {
      final p = data.settlements.singleWhere((s) => s.id == kind.substring(7));
      return _UnlinkForm(
        key: ValueKey(kind),
        payment: p,
        busy: busy,
        error: error,
        close: close,
        save: (delete) => trySave(
          () => SharedCommands.unlinkPayment(
            data,
            p.id,
            deleteCreatedPayment: delete,
          ),
        ),
      );
    }
    return null;
  }
}

class _EditForm extends StatefulWidget {
  const _EditForm({
    super.key,
    required this.item,
    required this.busy,
    required this.error,
    required this.close,
    required this.save,
  });
  final SharedItem item;
  final bool busy;
  final String? error;
  final VoidCallback close;
  final void Function(String title, String note) save;
  @override
  State<_EditForm> createState() => _EditFormState();
}

class _EditFormState extends State<_EditForm> {
  late String title = widget.item.title, note = widget.item.note;
  @override
  Widget build(BuildContext context) => PeopleFormShell(
    title: 'Edit shared details',
    busy: widget.busy,
    error: widget.error,
    close: widget.close,
    save: () => widget.save(title, note),
    children: [
      PeopleField('Title', title, (v) => setState(() => title = v)),
      PeopleField('Note', note, (v) => setState(() => note = v)),
      const Text(
        'To correct shares, unlink repayments and remove the shared details, then attach corrected shares. Actual bank entries are retained.',
      ),
    ],
  );
}

class _UnlinkForm extends StatefulWidget {
  const _UnlinkForm({
    super.key,
    required this.payment,
    required this.busy,
    required this.error,
    required this.close,
    required this.save,
  });
  final SharedSettlement payment;
  final bool busy;
  final String? error;
  final VoidCallback close;
  final ValueChanged<bool> save;
  @override
  State<_UnlinkForm> createState() => _UnlinkFormState();
}

class _UnlinkFormState extends State<_UnlinkForm> {
  bool delete = false;
  @override
  Widget build(BuildContext context) => PeopleFormShell(
    title: 'Unlink repayment',
    busy: widget.busy,
    error: widget.error,
    close: widget.close,
    save: () => widget.save(delete),
    children: [
      const Text(
        'The selected bill amounts become outstanding again. Keeping the bank entry makes it ordinary income or spending again.',
      ),
      if (widget.payment.createdHere)
        PeopleToggle(
          'Also delete the bank entry created here',
          delete,
          (v) => setState(() => delete = v),
        ),
    ],
  );
}
