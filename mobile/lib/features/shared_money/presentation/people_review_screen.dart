import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/cards.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/sources_review.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Short label for a review item's kind (PLAN §3 example A: "New: Dinner").
String reviewKindLabel(ReviewKind kind) => switch (kind) {
  ReviewKind.newBill => 'New',
  ReviewKind.edited => 'Edited',
  ReviewKind.deleted => 'Deleted',
  ReviewKind.settlement => 'Settlement',
  ReviewKind.needsAmount => 'Needs amount',
  ReviewKind.beforeCutover => 'Before start date',
};

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// D6 choices for a bill dated [day]: its own month ('own'), or the 1st of a month from two before to three after.
List<(String, String)> privateMonthOptions(int day) {
  final d = LocalDate.ofEpochDay(day);
  return [
    ('own', 'Bill month (${_months[d.month - 1]} ${d.year})'),
    for (final shift in [-2, -1, 1, 2, 3])
      if (d.year * 12 + d.month - 1 + shift case final n)
        if (LocalDate(n ~/ 12, n % 12 + 1, 1) case final m) ('${m.epochDay}', '${_months[m.month - 1]} ${m.year}'),
  ];
}

/// The draft value of a private-month picker as a day (null = the bill's own date).
int? privateMonthDay(Object? value) => value is String && value != 'own' ? int.tryParse(value) : null;

/// The picker's current key for a stored bill.
String privateMonthKey(SourceBill bill) => bill.privateDate == null ? 'own' : '${bill.privateDate}';

/// The parts of a before-cutover bill that need a typed entry to match (D4).
List<EntryRole> reviewMatchRoles(ImportedBill b) => [
  if (b.paid > 0) b.kind == BillKind.bill ? EntryRole.paidTransfer : EntryRole.moneyOut,
  if (b.owed > 0) b.kind == BillKind.bill ? EntryRole.ownShare : EntryRole.moneyIn,
];

String reviewRoleLabel(EntryRole role) => switch (role) {
  EntryRole.ownShare => 'Your share entry',
  EntryRole.paidTransfer => 'Payment entry',
  EntryRole.moneyOut => 'Money sent entry',
  EntryRole.moneyIn => 'Money received entry',
};

/// D4 match: the chosen typed entries become the bill's entries; the bank account and category come from them, so
/// matching changes nothing you typed except linking it (and Splitwise's amount/date when they differ by a day).
AcceptChoices reviewMatchChoice(SourcesUiReady ready, ReviewItem item, Map<String, Object?> draft) {
  final adopt = <EntryRole, String>{
    for (final role in reviewMatchRoles(item.incoming))
      if (draft['match.${role.code}'] case final String id) role: id,
  };
  final byId = {for (final t in ready.ledger.txs) t.id: t};
  String? bank, category;
  for (final MapEntry(key: role, value: id) in adopt.entries) {
    final t = byId[id];
    if (t == null) continue;
    if (role.intoSource) bank = t.accountId;
    if (role == EntryRole.moneyIn) bank = t.toAccountId;
    if (role == EntryRole.ownShare) category = t.categoryId;
  }
  return AcceptChoices(
    bankAccountId: bank,
    categoryId: category,
    counterpartyId: draft['person'] as String?,
    adopt: adopt,
  );
}

String? _refusal(AtomicResult r) => switch (r) {
  Saved() || AlreadySaved() => null,
  Refused(:final message) || Failed(:final message) => message,
};

/// F5 Splitwise review list (PLAN §5.4, D3), route `people/review`. Offline: shows what the last sync or file import
/// recorded; nothing here fetches. Every open change waits for Accept or Skip; "Apply the simple ones" first runs the
/// whole batch as a dry run and says how many cannot be saved before anything is written.
class PeopleReviewScreen extends StatefulWidget {
  const PeopleReviewScreen({super.key});
  @override
  State<PeopleReviewScreen> createState() => _PeopleReviewScreenState();
}

class _PeopleReviewScreenState extends State<PeopleReviewScreen> {
  static const route = 'people/review';
  OrbitRouteUiState? _saved;

  /// Scalar draft of the item being accepted (id, account, person, category, amounts, choice). No runtime objects.
  Map<String, Object?> _draft = {};
  bool _busy = false;
  String? _error;

  /// The D3 dry run waiting for confirmation: (item id, refusal or null). Never written until confirmed.
  List<(String, String?)>? _preview;

  /// F2 category invariant (F4 owns any redesign): the own-share category for the simple batch.
  String? _simpleCategory;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved != null) return;
    _saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _draft = Map<String, Object?>.from(_saved!.read<Map<String, Object?>>('people.review') ?? {});
  }

  void _remember() => _saved!.write('people.review', Map<String, Object?>.from(_draft));
  void _edit(String key, Object? value) => setState(() {
    _draft[key] = value;
    _remember();
  });

  SourcesReview _review() => SourcesReview(SourcesRepository(LedgerScope.read(context)));

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) _error = peopleMessage(e, 'Could not save this change. Reload the review list.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip(SourcesUiReady ready, ReviewItem item) => _run(() async {
    final review = _review();
    final refused = await review.skip(ready.generation, item);
    if (!mounted) return;
    if (refused != null) {
      _error = refused;
      return;
    }
    if (_draft['id'] == item.id) {
      _draft = {};
      _remember();
    }
    final skipped = item.withState(ReviewState.skipped);
    OrbitShell.showUndo(context, 'Skipped ${item.incoming.title}', () async {
      final current = SourcesUiAdapter.of(LedgerScope.read(context).runtime).state.value;
      final generation = current is SourcesUiReady ? current.generation : ready.generation;
      final again = await review.reopen(generation, skipped);
      if (again != null && mounted) setState(() => _error = again);
    });
  });

  Future<void> _accept(SourcesUiReady ready, ReviewItem item) => _run(() async {
    final foreign = _foreign(ready, item);
    final adopt = item.kind == ReviewKind.beforeCutover ? reviewMatchChoice(ready, item, _draft) : null;
    final choices =
        adopt ??
        AcceptChoices(
          bankAccountId: _draft['bank'] as String?,
          categoryId: _draft['category'] as String?,
          counterpartyId: _draft['person'] as String?,
          paid: foreign ? peopleMinor(_draft['paid'] as String? ?? '0', allowZero: true) : null,
          owed: foreign ? peopleMinor(_draft['owed'] as String? ?? '0', allowZero: true) : null,
          paidTransferChoice: PaidTransferChoice.values.where((c) => c.name == _draft['transfer']).firstOrNull,
          privateDate: privateMonthDay(_draft['month']),
        );
    final refused = _refusal(
      await _review().accept(
        ready.generation,
        item,
        choices,
        expectedUpdatedAt: {
          for (final id in choices.adopt.values)
            if (ready.ledger.txs.where((t) => t.id == id).firstOrNull case final t?) id: t.updatedAt,
        },
      ),
    );
    if (!mounted) return;
    if (refused != null) {
      _error = refused;
      return;
    }
    _draft = {};
    _remember();
    OrbitShell.showMessage(context, 'Accepted ${item.incoming.title}');
  });

  Future<void> _previewSimple(SourcesUiReady ready) => _run(() async {
    final outcomes = await _review().previewSimple(ready.generation, categoryId: _simpleCategory);
    if (!mounted) return;
    _preview = [for (final o in outcomes) (o.item.id, _refusal(o.result))];
    if (_preview!.isEmpty) {
      _preview = null;
      OrbitShell.showMessage(context, 'No simple changes to apply.');
    }
  });

  Future<void> _applySimple(SourcesUiReady ready) => _run(() async {
    final outcomes = await _review().applySimple(ready.generation, categoryId: _simpleCategory);
    if (!mounted) return;
    _preview = null;
    final applied = outcomes.where((o) => _refusal(o.result) == null).length;
    OrbitShell.showMessage(context, 'Applied $applied of ${outcomes.length}');
  });

  bool _foreign(SourcesUiReady ready, ReviewItem item) {
    final account = ready.ledger.accounts
        .where((a) => a.id == ready.snapshot.accountOf(SourceKind.splitwise))
        .firstOrNull;
    return account != null && item.incoming.currency != account.currency;
  }

  @override
  Widget build(BuildContext context) =>
      peopleSourcePage(route, 'Splitwise review', PeopleSourcesBody(builder: _body), busy: _busy);

  Widget _body(BuildContext context, SourcesUiReady ready) {
    final s = ready.snapshot;
    final account = ready.ledger.accounts
        .where((a) => a.id == s.accountOf(SourceKind.splitwise) && !a.deleted)
        .firstOrNull;
    if (account == null) {
      return EmptyState(
        title: 'Choose the Splitwise account first',
        message: 'Review starts once Splitwise has an account in Orbit.',
        actionLabel: 'Set up Splitwise',
        onAction: () => peopleOpen(context, 'people/source/splitwise'),
      );
    }
    final open = s.reviews.where((r) => r.state == ReviewState.open).toList()
      ..sort((a, b) => a.incoming.date.compareTo(b.incoming.date));
    if (open.isEmpty) {
      return const EmptyState(title: 'Nothing to review', message: 'New Splitwise changes appear here after a sync.');
    }
    final simple = open.where((r) => SourcesEngine.isSimple(s, r)).length;
    final preview = _preview;
    final blocked = preview?.where((p) => p.$2 != null).toList() ?? const [];
    return Column(
      children: [
        Expanded(
          child: peopleSourceList([
            Text(
              '${open.length} open ${open.length == 1 ? 'change' : 'changes'}',
              style: OrbitText.on(context, OrbitText.section),
            ),
            Text(
              'Nothing reaches a bank account without your tap.',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            if (_error != null) RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
            if (simple > 0)
              PeoplePick<String>(
                'Category for the simple ones',
                [for (final c in ready.ledger.pickableCategories(TxType.expense)) (c.id, c.name)],
                _simpleCategory,
                (v) => setState(() {
                  _simpleCategory = v;
                  _preview = null;
                }),
              ),
            if (preview != null) ...[
              Text(
                blocked.isEmpty
                    ? 'All ${preview.length} simple changes can be saved.'
                    : '${blocked.length} of ${preview.length} cannot be saved',
                style: OrbitText.on(context, OrbitText.section),
              ),
              for (final (id, why) in blocked)
                Text(
                  '${s.reviews.where((r) => r.id == id).firstOrNull?.incoming.title ?? id}: $why',
                  style: OrbitText.dim(context, OrbitText.rowSecondary),
                ),
            ],
            for (final item in open)
              _ItemCard(
                key: ValueKey('review.${item.id}'),
                ready: ready,
                item: item,
                currency: account.currency,
                simple: SourcesEngine.isSimple(s, item),
                expanded: _draft['id'] == item.id,
                draft: _draft,
                busy: _busy,
                foreign: _foreign(ready, item),
                onExpand: () => setState(() {
                  _draft = {'id': item.id};
                  _error = null;
                  _remember();
                }),
                onEdit: _edit,
                onAccept: () => _accept(ready, item),
                onSkip: () => _skip(ready, item),
              ),
          ]),
        ),
        if (preview != null)
          ActionBar(
            secondaryLabel: 'Cancel',
            onSecondary: _busy ? null : () => setState(() => _preview = null),
            primaryLabel: 'Apply ${preview.length - blocked.length}',
            onPrimary: _busy || preview.length == blocked.length ? null : () => _applySimple(ready),
          )
        else if (simple > 0)
          ActionBar(
            primaryLabel: 'Apply the simple ones ($simple)',
            onPrimary: _busy ? null : () => _previewSimple(ready),
          ),
      ],
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    super.key,
    required this.ready,
    required this.item,
    required this.currency,
    required this.simple,
    required this.expanded,
    required this.draft,
    required this.busy,
    required this.foreign,
    required this.onExpand,
    required this.onEdit,
    required this.onAccept,
    required this.onSkip,
  });
  final SourcesUiReady ready;
  final ReviewItem item;
  final String currency;
  final bool simple, expanded, busy, foreign;
  final Map<String, Object?> draft;
  final VoidCallback onExpand, onAccept, onSkip;
  final void Function(String key, Object? value) onEdit;

  @override
  Widget build(BuildContext context) {
    final s = ready.snapshot;
    final b = item.incoming;
    final have = s.billByExternal(SourceKind.splitwise, b.externalId);
    final party = b.counterpartyExternalId == null
        ? null
        : s.counterpartyByExternal(SourceKind.splitwise, b.counterpartyExternalId!);
    final personId = have?.counterpartyId ?? party?.id;
    final person = personId == null ? null : s.counterparty(personId);
    final needsPerson = person == null && item.kind != ReviewKind.deleted;
    final needsBank = item.kind != ReviewKind.deleted && (b.paid > 0 || b.kind == BillKind.money);
    final needsChoice = item.kind == ReviewKind.deleted && have != null && have.kind == BillKind.bill && have.paid > 0;
    final cutover = item.kind == ReviewKind.beforeCutover;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${reviewKindLabel(item.kind)}: ${b.title}', style: OrbitText.on(context, OrbitText.section)),
            Text(
              [
                LocalDate.ofEpochDay(b.date).toString(),
                person?.name ?? 'No person yet',
                if (simple) 'Simple',
              ].join(' · '),
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            if (b.currency != currency) Text('In ${b.currency}', style: OrbitText.dim(context, OrbitText.rowSecondary)),
            MoneyLine('You paid', b.paid, b.currency),
            MoneyLine(b.kind == BillKind.bill ? 'Your share' : 'You received', b.owed, b.currency),
            if (cutover)
              Text(
                'Before your start date: match it to entries you already typed, or skip it.',
                style: OrbitText.dim(context, OrbitText.rowSecondary),
              ),
            if (expanded && cutover) ...[
              if (needsPerson)
                PeoplePick<String>(
                  'Person or group',
                  [
                    // Splitwise groups and any person (people are global, §18.3 E).
                    for (final p in s.counterparties.where(
                      (p) => !p.archived && (p.group ? p.source == SourceKind.splitwise : true),
                    ))
                      (p.id, p.name),
                  ],
                  draft['person'] as String?,
                  (v) => onEdit('person', v),
                ),
              for (final role in reviewMatchRoles(b))
                if (SourcesEngine.matchCandidates(s, ready.ledger.txs, b, role, accountCurrency: currency)
                    case final found)
                  found.isEmpty
                      ? Text(
                          'No typed ${reviewRoleLabel(role).toLowerCase()} found. Skip it if it was never typed.',
                          style: OrbitText.dim(context, OrbitText.rowSecondary),
                        )
                      : PeoplePick<String>(
                          reviewRoleLabel(role),
                          [
                            for (final t in found)
                              (
                                t.id,
                                '${LocalDate.fromEpochMs(t.date)} · ${t.note.trim().isEmpty ? 'No note' : t.note.trim()}',
                              ),
                          ],
                          draft['match.${role.code}'] as String?,
                          (v) => onEdit('match.${role.code}', v),
                        ),
            ],
            if (expanded && !cutover) ...[
              if (needsPerson)
                PeoplePick<String>(
                  'Person or group',
                  [
                    // Splitwise groups and any person (people are global, §18.3 E).
                    for (final p in s.counterparties.where(
                      (p) => !p.archived && (p.group ? p.source == SourceKind.splitwise : true),
                    ))
                      (p.id, p.name),
                  ],
                  draft['person'] as String?,
                  (v) => onEdit('person', v),
                ),
              if (needsBank)
                PeoplePick<String>(
                  'Paid or received account',
                  [
                    for (final a in ready.ledger.accounts.where(
                      (a) =>
                          !a.deleted &&
                          !a.transferAsExpense &&
                          !ready.accounts.any((x) => x.account.id == a.id) &&
                          !s.sourceAccountIds.contains(a.id),
                    ))
                      (a.id, '${a.name} (${a.currency})'),
                  ],
                  draft['bank'] as String?,
                  (v) => onEdit('bank', v),
                ),
              if (foreign && item.kind != ReviewKind.deleted) ...[
                PeopleField('You paid in $currency', draft['paid'] as String? ?? '', (v) => onEdit('paid', v)),
                PeopleField('Your share in $currency', draft['owed'] as String? ?? '', (v) => onEdit('owed', v)),
              ],
              if (needsChoice)
                PeoplePick<String>(
                  'Money you paid',
                  const [
                    ('turnBackIntoExpense', 'Turn back into an expense'),
                    ('keepAsOwed', 'Keep as owed to you'),
                    ('delete', 'Delete the transfer'),
                  ],
                  draft['transfer'] as String?,
                  (v) => onEdit('transfer', v),
                ),
              if (item.kind != ReviewKind.deleted && b.kind == BillKind.bill && (b.owed > 0 || foreign))
                PeoplePick<String>(
                  'Category',
                  [
                    for (final c in ready.ledger.pickableCategories(TxType.expense)) (c.id, c.name),
                  ],
                  draft['category'] as String?,
                  (v) => onEdit('category', v),
                ),
              if (item.kind != ReviewKind.deleted && b.kind == BillKind.bill && (b.owed > 0 || foreign))
                PeoplePick<String>(
                  'Count my share in',
                  privateMonthOptions(b.date),
                  draft['month'] as String? ?? 'own',
                  (v) => onEdit('month', v),
                ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(onPressed: busy ? null : onSkip, child: const Text('Skip')),
                const Spacer(),
                FilledButton(
                  onPressed: busy ? null : (expanded ? onAccept : onExpand),
                  child: Text(cutover ? (expanded ? 'Save match' : 'Match') : (expanded ? 'Save' : 'Accept')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
