import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/shared_commands.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

/// People screen helpers and the four amount forms (PartyForm, BillForm, RepaymentForm,
/// AdjustmentForm). Forms only build a candidate SharedChange; the page submits it atomically.

/// A form-level refusal with a message suitable for display.
class PeopleReview implements Exception {
  const PeopleReview(this.message);
  final String message;
  @override
  String toString() => message;
}

Never review(String message) => throw PeopleReview(message);

/// Return the form or command error message, falling back when needed.
String peopleMessage(Object e, String fallback) => switch (e) {
  final PeopleReview e => e.message,
  final RuleViolation e => e.message,
  final StateError e => e.message,
  final FormatException e => e.message,
  final ArgumentError e => '${e.message ?? fallback}',
  _ => fallback,
};

final _decimal = RegExp(r'^[+-]?(\d+(\.\d*)?|\.\d+)$');
final _maxLong = BigInt.parse('9223372036854775807');

/// Parse exact two-decimal minor units. Require a positive amount unless [allowZero] is true.
int peopleMinor(String text, {bool allowZero = false}) {
  final t = text.trim();
  if (t.length > 40) review('The amount is too large.');
  if (!_decimal.hasMatch(t)) {
    review('Enter an amount with at most two decimal places.');
  }
  // The decimal is digits / 10^scale.
  final negative = t.startsWith('-');
  final parts = t.replaceFirst(RegExp(r'^[+-]'), '').split('.');
  final fraction = parts.length > 1 ? parts[1] : '';
  var digits = BigInt.parse(
    '${parts[0]}$fraction'.isEmpty ? '0' : '${parts[0]}$fraction',
  );
  if (negative) digits = -digits;
  final scale = BigInt.from(10).pow(fraction.length);
  // 0 <= decimal <= Long.MAX_VALUE / 100
  if (digits < BigInt.zero || digits * BigInt.from(100) > _maxLong * scale) {
    review('Enter an amount within the supported range.');
  }
  final scaled = digits * BigInt.from(100);
  if (scaled % scale != BigInt.zero) review('Use at most two decimal places.');
  final n = scaled ~/ scale;
  if (n > _maxLong || !(allowZero ? n >= BigInt.zero : n > BigInt.zero)) {
    review('Enter a valid positive amount.');
  }
  return n.toInt();
}

/// Local midnight for an ISO date.
int peopleDate(String text) {
  try {
    return LocalDate.parse(text).startOfDayEpochMs;
  } on FormatException {
    review("Text '$text' could not be parsed.");
  }
}

String peopleDay(int ms) => LocalDate.fromEpochMs(ms).toString();

String enumLabel(String code) => code.toLowerCase().replaceAll('_', ' ');

class MoneyLine extends StatelessWidget {
  const MoneyLine(this.label, this.amount, this.currency, {super.key});
  final String label, currency;
  final int amount;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          AmountPrivacy.of(context).show(money(amount, currency)),
          textAlign: TextAlign.end,
        ),
      ),
    ],
  );
}

class PeopleField extends StatefulWidget {
  const PeopleField(
    this.label,
    this.value,
    this.onChanged, {
    super.key,
    this.numeric = false,
    this.upperCase = false,
  });
  final String label, value;
  final bool numeric, upperCase;
  final ValueChanged<String> onChanged;
  @override
  State<PeopleField> createState() => _PeopleFieldState();
}

class _PeopleFieldState extends State<PeopleField> {
  late final controller = TextEditingController(text: widget.value);
  @override
  void didUpdateWidget(PeopleField old) {
    super.didUpdateWidget(old);
    if (controller.text != widget.value) {
      controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    maxLines: 1,
    keyboardType: widget.numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
    decoration: InputDecoration(
      labelText: widget.label,
      border: const OutlineInputBorder(),
    ),
    onChanged: (v) => widget.onChanged(widget.upperCase ? v.toUpperCase() : v),
  );
}

class PeopleToggle extends StatelessWidget {
  const PeopleToggle(this.label, this.checked, this.onChanged, {super.key});
  final String label;
  final bool checked;
  final ValueChanged<bool> onChanged;
  @override
  // One labelled 48 dp target (§18.13): the label is the checkbox's own name for screen readers.
  Widget build(BuildContext context) => CheckboxListTile(
    value: checked,
    title: Text(label),
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    onChanged: (v) => onChanged(v ?? false),
  );
}

/// A selection button that opens a menu capped at 300dp.
class PeoplePick<T> extends StatelessWidget {
  const PeoplePick(
    this.label,
    this.options,
    this.selected,
    this.choose, {
    super.key,
  });
  final String label;
  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T> choose;
  @override
  Widget build(BuildContext context) => MenuAnchor(
    style: const MenuStyle(
      maximumSize: WidgetStatePropertyAll(Size(double.infinity, 300)),
    ),
    menuChildren: [
      for (final o in options) MenuItemButton(onPressed: () => choose(o.$1), child: Text(o.$2)),
    ],
    builder: (_, controller, _) => SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        child: Text(
          '$label: ${options.where((o) => o.$1 == selected).firstOrNull?.$2 ?? 'Choose'}',
        ),
      ),
    ),
  );
}

/// Near-full-screen dialog with scrolling content, an error message, and Cancel and Save actions.
class PeopleFormShell extends StatelessWidget {
  const PeopleFormShell({
    super.key,
    required this.title,
    required this.busy,
    required this.error,
    required this.close,
    required this.save,
    required this.children,
  });
  final String title;
  final bool busy;
  final String? error;
  final VoidCallback close, save;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: 1,
    heightFactor: .94,
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final c in children) ...[c, const SizedBox(height: 10)],
                ],
              ),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: busy ? null : close,
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: busy ? null : save,
                  child: Text(busy ? 'Saving…' : 'Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class PartyForm extends StatefulWidget {
  const PartyForm({
    super.key,
    required this.busy,
    required this.error,
    required this.close,
    required this.save,
    this.initial,
  });
  final bool busy;
  final String? error;
  final VoidCallback close;
  final SharedParty? initial;
  final void Function(String name, PartyKind kind) save;
  @override
  State<PartyForm> createState() => _PartyFormState();
}

class _PartyFormState extends State<PartyForm> {
  late String name = widget.initial?.name ?? '';
  late PartyKind type = widget.initial?.kind ?? PartyKind.person;
  @override
  Widget build(BuildContext context) => PeopleFormShell(
    title: 'Person or organisation',
    busy: widget.busy,
    error: widget.error,
    close: widget.close,
    save: () => widget.save(name, type),
    children: [
      PeopleField('Name', name, (v) => setState(() => name = v)),
      PeoplePick<PartyKind>(
        'Kind',
        [for (final k in PartyKind.values) (k, enumLabel(k.code))],
        type,
        (v) => setState(() => type = v),
      ),
    ],
  );
}

bool _plainActual(Tx t) => t.splitId == null && t.feeId == null && t.recurringId == null;

class BillForm extends StatefulWidget {
  const BillForm({
    super.key,
    required this.ledger,
    required this.data,
    required this.claim,
    required this.busy,
    required this.error,
    required this.close,
    required this.save,
  });
  final LedgerView ledger;
  final SharedSnapshot data;
  final bool claim, busy;
  final String? error;
  final VoidCallback close;
  final ValueChanged<SharedChange> save;
  @override
  State<BillForm> createState() => _BillFormState();
}

class _BillFormState extends State<BillForm> {
  String title = '', total = '', own = '', requested = '', due = '';
  String dateText = LocalDate.today().toString();
  bool otherPaid = false, useExisting = true, equal = true;
  String? sourceId, payer, account, category, localError;
  late String otherCurrency = widget.ledger.mainCurrency;
  Set<String> participants = {};
  Map<String, String> shares = {};

  LedgerView get s => widget.ledger;
  SharedSnapshot get data => widget.data;
  List<SharedParty> get people => data.parties
      .where(
        (p) => !p.archived && (!widget.claim || p.kind == PartyKind.organisation),
      )
      .toList();
  late final List<Tx> sources = () {
    final owned = SharedEngine.ownedTxIds(data);
    return s.txs
        .where(
          (t) => t.type == TxType.expense && t.amount > 0 && !owned.contains(t.id) && _plainActual(t),
        )
        .toList();
  }();

  void submit() {
    try {
      final selectedAccount = s.accountById[account];
      final source = useExisting && !otherPaid
          ? sources.where((t) => t.id == sourceId).firstOrNull ?? review('Choose the original expense.')
          : null;
      final currency = otherPaid
          ? otherCurrency
          : (source != null ? s.accountById[source.accountId]?.currency : selectedAccount?.currency) ??
                review('Choose an account.');
      final amount = source?.amount ?? peopleMinor(total);
      final dt = source?.date ?? peopleDate(dateText);
      final actual =
          source ??
          (!otherPaid
              ? SharedCommands.actualPayment(
                  selectedAccount!.id,
                  amount,
                  DebtDirection.pay,
                  dt,
                  title,
                ).copyWith(categoryId: category)
              : null);
      SharedChange change;
      if (widget.claim) {
        change = SharedCommands.claim(
          data,
          actual!,
          title,
          payer ?? review('Choose the organisation.'),
          peopleMinor(requested),
          currency,
          dueDate: due.trim().isNotEmpty ? peopleDate(due) : null,
        );
      } else if (otherPaid) {
        change = SharedCommands.otherPaid(
          data,
          title,
          payer ?? review('Choose who paid.'),
          amount,
          peopleMinor(own),
          currency,
          dt,
          category,
        );
      } else {
        final ordered = [
          for (final p in people)
            if (participants.contains(p.id)) p.id,
        ];
        require(ordered.isNotEmpty, 'Choose participants.');
        final amounts = equal
            ? SharedEngine.equalShares(amount, ordered.length + 1)
            : [
                peopleMinor(own, allowZero: true),
                for (final id in ordered) peopleMinor(shares[id] ?? ''),
              ];
        change = SharedCommands.attachBill(data, actual!, currency, title, {
          for (var i = 0; i < ordered.length; i++) ordered[i]: amounts[i + 1],
        }, amounts.first);
      }
      if (source == null && actual != null) {
        final items = change.snapshot.items;
        change = SharedChange(
          change.snapshot.copyWith(
            items: [
              ...items.take(items.length - 1),
              items.last.copyWith(sourceCreatedHere: true),
            ],
          ),
          newActual: [actual],
          deleteActual: change.deleteActual,
        );
      }
      widget.save(change);
    } catch (e) {
      setState(() => localError = peopleMessage(e, 'Review the bill.'));
    }
  }

  List<int>? preview(int amount, int count) {
    try {
      return equal
          ? SharedEngine.equalShares(amount, count + 1)
          : [
              peopleMinor(own, allowZero: true),
              for (final p in people)
                if (participants.contains(p.id)) peopleMinor(shares[p.id] ?? ''),
            ];
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      PeopleField('Title', title, (v) => setState(() => title = v)),
      if (!widget.claim)
        PeopleToggle(
          'Someone else paid',
          otherPaid,
          (v) => setState(() => otherPaid = v),
        ),
      if (!otherPaid) ...[
        PeopleToggle(
          'Link an existing expense',
          useExisting,
          (v) => setState(() => useExisting = v),
        ),
        if (useExisting)
          PeoplePick<String>(
            'Expense',
            [
              for (final t in sources)
                (
                  t.id,
                  '${peopleDay(t.date)} · ${t.note.trim().isEmpty ? s.categoryLabel(t.categoryId) : t.note} · ${money(t.amount, s.accountById[t.accountId]?.currency ?? s.mainCurrency)}',
                ),
            ],
            sourceId,
            (v) => setState(() => sourceId = v),
          ),
      ],
      if (!useExisting || otherPaid) ...[
        if (otherPaid)
          PeoplePick<String>(
            'Currency',
            [
              for (final c in {
                ...s.currencies.map((c) => c.code),
                ...s.accounts.map((a) => a.currency),
              })
                (c, c),
            ],
            otherCurrency,
            (v) => setState(() => otherCurrency = v),
          )
        else
          PeoplePick<String>(
            'Account',
            [
              for (final a in s.liveAccounts.where((a) => !a.hidden)) (a.id, '${a.name} · ${a.currency}'),
            ],
            account,
            (v) => setState(() => account = v),
          ),
        PeopleField(
          'Full bill amount',
          total,
          (v) => setState(() => total = v),
          numeric: true,
        ),
        PeopleField(
          'Date (YYYY-MM-DD)',
          dateText,
          (v) => setState(() => dateText = v),
        ),
        PeoplePick<String>(
          'Category',
          [
            for (final c in s.pickableCategories(TxType.expense)) (c.id, s.categoryLabel(c.id)),
          ],
          category,
          (v) => setState(() => category = v),
        ),
      ],
      if (widget.claim || otherPaid) ...[
        PeoplePick<String>(
          widget.claim ? 'Organisation' : 'Who paid',
          [for (final p in people) (p.id, p.name)],
          payer,
          (v) => setState(() => payer = v),
        ),
        if (widget.claim) ...[
          PeopleField(
            'Amount requested back',
            requested,
            (v) => setState(() => requested = v),
            numeric: true,
          ),
          PeopleField(
            'Due date (optional YYYY-MM-DD)',
            due,
            (v) => setState(() => due = v),
          ),
          const Text(
            'Starts pending. Mark recoverable explicitly after saving; claim status does not change money.',
          ),
        ] else
          PeopleField(
            'Your share owed to payer',
            own,
            (v) => setState(() => own = v),
            numeric: true,
          ),
      ] else ...[
        PeopleToggle(
          'Split equally, including me',
          equal,
          (v) => setState(() => equal = v),
        ),
        if (!equal)
          PeopleField(
            'My share',
            own,
            (v) => setState(() => own = v),
            numeric: true,
          ),
        for (final p in people) ...[
          PeopleToggle(
            p.name,
            participants.contains(p.id),
            (v) => setState(
              () => participants = v ? {...participants, p.id} : ({...participants}..remove(p.id)),
            ),
          ),
          if (!equal && participants.contains(p.id))
            PeopleField(
              "${p.name}'s share",
              shares[p.id] ?? '',
              (v) => setState(() => shares = {...shares, p.id: v}),
              numeric: true,
            ),
        ],
        const Text(
          'Equal split: any extra minor units go to me, then participants in displayed order.',
        ),
        ..._preview(context),
      ],
      const Text(
        'Your bank records the full payment; personal spending and outstanding shares are shown separately.',
      ),
    ];
    return PeopleFormShell(
      title: widget.claim ? 'Reimbursement claim' : 'Share expense',
      busy: widget.busy,
      error: widget.error ?? localError,
      close: widget.close,
      save: submit,
      children: children,
    );
  }

  List<Widget> _preview(BuildContext context) {
    int? previewAmount;
    if (useExisting) {
      previewAmount = sources.where((t) => t.id == sourceId).firstOrNull?.amount;
    } else {
      try {
        previewAmount = peopleMinor(total);
      } catch (_) {}
    }
    final ordered = [
      for (final p in people)
        if (participants.contains(p.id)) p,
    ];
    if (previewAmount == null || ordered.isEmpty) return const [];
    final values = preview(previewAmount, ordered.length);
    if (values == null) return const [];
    final code =
        (useExisting
            ? sources.where((t) => t.id == sourceId).map((t) => s.accountById[t.accountId]?.currency).firstOrNull
            : s.accountById[account]?.currency) ??
        s.mainCurrency;
    int? sum;
    try {
      sum = values.fold<int>(0, addExact);
    } catch (_) {}
    return [
      MoneyLine('Your spending', values.first, code),
      for (var i = 0; i < ordered.length && i + 1 < values.length; i++)
        MoneyLine('${ordered[i].name} owes', values[i + 1], code),
      MoneyLine('Full bank payment', previewAmount, code),
      if (sum != previewAmount)
        Text(
          'Shares must equal the full bill.',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ];
  }
}

class RepaymentForm extends StatefulWidget {
  const RepaymentForm({
    super.key,
    required this.ledger,
    required this.data,
    required this.busy,
    required this.error,
    required this.close,
    required this.save,
  });
  final LedgerView ledger;
  final SharedSnapshot data;
  final bool busy;
  final String? error;
  final VoidCallback close;
  final ValueChanged<SharedChange> save;
  @override
  State<RepaymentForm> createState() => _RepaymentFormState();
}

class _RepaymentFormState extends State<RepaymentForm> {
  String? party, account, txId, categoryId, localError;
  DebtDirection direction = DebtDirection.receive;
  late String currency = widget.ledger.mainCurrency;
  bool existing = true;
  Map<String, String> values = {};
  String dateText = LocalDate.today().toString();

  LedgerView get s => widget.ledger;
  SharedSnapshot get data => widget.data;
  List<SharedOutstanding> get owed => SharedEngine.outstanding(data)
      .where(
        (o) => o.partyId == party && o.direction == direction && o.currency == currency && o.recoverable > 0,
      )
      .toList();
  String get paymentType => direction == DebtDirection.receive ? TxType.income : TxType.expense;
  List<Tx> get payments {
    return s.txs
        .where(
          (t) =>
              t.type == paymentType &&
              t.amount > 0 &&
              s.accountById[t.accountId]?.currency == currency &&
              _plainActual(t) &&
              !data.items.any((i) => i.sourceTxId == t.id),
        )
        .toList();
  }

  void submit() {
    try {
      final owed = this.owed;
      final allocations = <String, int>{};
      for (final o in owed) {
        final v = values[o.debtId];
        if (v == null || v.trim().isEmpty) continue;
        final amount = peopleMinor(v, allowZero: true);
        if (amount > 0) allocations[o.debtId] = amount;
      }
      require(
        allocations.isNotEmpty,
        'Allocate an amount to at least one bill.',
      );
      final sum = allocations.values.fold<int>(0, addExact);
      final actual = existing
          ? payments.where((t) => t.id == txId).firstOrNull ?? review('Choose the payment.')
          : SharedCommands.actualPayment(
              account ?? review('Choose an account.'),
              sum,
              direction,
              peopleDate(dateText),
              'Shared repayment',
            ).copyWith(categoryId: categoryId ?? review('Choose a category.'));
      widget.save(
        SharedCommands.repay(
          data,
          party ?? review('Choose a person.'),
          direction,
          currency,
          actual,
          allocations,
          createdHere: !existing,
        ),
      );
    } catch (e) {
      setState(() => localError = peopleMessage(e, 'Review the repayment.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final owed = this.owed, payments = this.payments;
    int? allocated;
    try {
      allocated = values.entries
          .where(
            (e) => owed.any((o) => o.debtId == e.key) && e.value.trim().isNotEmpty,
          )
          .fold<int>(
            0,
            (a, e) => addExact(a, peopleMinor(e.value, allowZero: true)),
          );
    } catch (_) {}
    final payment = payments.where((t) => t.id == txId).firstOrNull;
    return PeopleFormShell(
      title: 'Repayment',
      busy: widget.busy,
      error: widget.error ?? localError,
      close: widget.close,
      save: submit,
      children: [
        PeoplePick<String>(
          'Person / organisation',
          [for (final p in data.parties) (p.id, p.name)],
          party,
          (v) => setState(() {
            party = v;
            values = {};
          }),
        ),
        PeoplePick<DebtDirection>(
          'Direction',
          const [
            (DebtDirection.receive, 'Receiving'),
            (DebtDirection.pay, 'Paying'),
          ],
          direction,
          (v) => setState(() {
            direction = v;
            values = {};
            txId = null;
            categoryId = null;
          }),
        ),
        PeopleField(
          'Currency',
          currency,
          (v) => setState(() {
            currency = v;
            values = {};
            txId = null;
          }),
          upperCase: true,
        ),
        PeopleToggle(
          'Link existing bank entry',
          existing,
          (v) => setState(() => existing = v),
        ),
        if (existing)
          PeoplePick<String>(
            'Payment',
            [
              for (final t in payments)
                (
                  t.id,
                  '${peopleDay(t.date)} · ${t.note} · ${money(t.amount, currency)}',
                ),
            ],
            txId,
            (v) => setState(() => txId = v),
          )
        else ...[
          PeoplePick<String>(
            'Account',
            [
              for (final a in s.liveAccounts.where(
                (a) => !a.hidden && a.currency == currency,
              ))
                (a.id, a.name),
            ],
            account,
            (v) => setState(() => account = v),
          ),
          PeoplePick<String>(
            'Category',
            [for (final category in s.pickableCategories(paymentType)) (category.id, s.categoryLabel(category.id))],
            categoryId,
            (value) => setState(() => categoryId = value),
          ),
          PeopleField(
            'Date (YYYY-MM-DD)',
            dateText,
            (v) => setState(() => dateText = v),
          ),
        ],
        for (final o in owed) ...[
          Text(
            '${data.items.where((i) => data.debts.any((d) => d.id == o.debtId && d.itemId == i.id)).firstOrNull?.title ?? ''} · available ${money(o.recoverable, currency)}',
          ),
          PeopleField(
            'Amount allocated',
            values[o.debtId] ?? '',
            (v) => setState(() => values = {...values, o.debtId: v}),
            numeric: true,
            key: ValueKey('allocate:${o.debtId}'),
          ),
        ],
        if (owed.isEmpty)
          const Text(
            'No recognised unpaid amounts for this selection. Pending claims need explicit recovery recognition first.',
          ),
        if (allocated != null) ...[
          MoneyLine('Allocated', allocated, currency),
          if (existing && payment != null)
            MoneyLine(
              'Unallocated · retains ordinary meaning',
              payment.amount - allocated,
              currency,
            ),
        ],
        const Text(
          'Linking creates no second transaction. Saving a new repayment creates one bank entry for the allocated total.',
        ),
      ],
    );
  }
}

class AdjustmentForm extends StatefulWidget {
  const AdjustmentForm({
    super.key,
    required this.data,
    required this.debt,
    required this.busy,
    required this.error,
    required this.close,
    required this.save,
  });
  final SharedSnapshot data;
  final String debt;
  final bool busy;
  final String? error;
  final VoidCallback close;
  final ValueChanged<SharedChange> save;
  @override
  State<AdjustmentForm> createState() => _AdjustmentFormState();
}

class _AdjustmentFormState extends State<AdjustmentForm> {
  AdjustmentKind kind = AdjustmentKind.recognise;
  String amount = '', dateText = LocalDate.today().toString();
  String? reverse, localError;

  SharedSnapshot get data => widget.data;
  bool get isReverse => kind == AdjustmentKind.reverseRecognition || kind == AdjustmentKind.reverseWriteOff;

  @override
  Widget build(BuildContext context) {
    final item = data.items.singleWhere(
      (i) => data.debts.any((d) => d.id == widget.debt && d.itemId == i.id),
    );
    final kinds = [
      for (final k in AdjustmentKind.values)
        if (item.kind == SharedKind.claim || k == AdjustmentKind.writeOff || k == AdjustmentKind.reverseWriteOff) k,
    ];
    final target = kind == AdjustmentKind.reverseRecognition ? AdjustmentKind.recognise : AdjustmentKind.writeOff;
    return PeopleFormShell(
      title: 'Recovery and corrections',
      busy: widget.busy,
      error: widget.error ?? localError,
      close: widget.close,
      save: () {
        try {
          final original = isReverse
              ? data.adjustments.where((a) => a.id == reverse).firstOrNull ??
                    review('Choose the adjustment to reverse.')
              : null;
          widget.save(
            SharedCommands.adjustment(
              data,
              widget.debt,
              kind,
              original?.amount ?? peopleMinor(amount),
              peopleDate(dateText),
              reversesId: original?.id,
            ),
          );
        } catch (e) {
          setState(
            () => localError = peopleMessage(e, 'Review the adjustment.'),
          );
        }
      },
      children: [
        PeoplePick<AdjustmentKind>(
          'Action',
          [for (final k in kinds) (k, enumLabel(k.code))],
          kind,
          (v) => setState(() => kind = v),
        ),
        PeopleField(
          'Effective date (YYYY-MM-DD)',
          dateText,
          (v) => setState(() => dateText = v),
        ),
        if (isReverse)
          PeoplePick<String>(
            'Original adjustment',
            [
              for (final a in data.adjustments)
                if (a.debtId == widget.debt && a.kind == target && !data.adjustments.any((r) => r.reversesId == a.id))
                  (
                    a.id,
                    '${peopleDay(a.date)} · ${money(a.amount, item.currency)}',
                  ),
            ],
            reverse,
            (v) => setState(() => reverse = v),
          )
        else
          PeopleField(
            'Amount',
            amount,
            (v) => setState(() => amount = v),
            numeric: true,
          ),
        const Text(
          'No bank transaction is created. Recovery changes personal spending and recognised money owed on this date. Write-off removes an unpaid recognised amount; corrections reverse a previous action in full.',
        ),
      ],
    );
  }
}
