import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart' show RefusedNotice;
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';
import 'package:orbit/features/shared_money/presentation/party_picker.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart' show peopleMinor;
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_amount.dart';
import 'package:orbit/features/shared_money/presentation/shared_bill_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart' show AlreadySaved, AtomicResult, Failed, Refused, Saved;
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// What happened (0.6 F4 PLAN §6.3, ORB-019/020): asked first, before anything else.
enum SharedMode {
  split('split', 'Split a bill', 'Split'),
  lent('lent', 'I lent', 'Lent'),
  borrowed('borrowed', 'I borrowed', 'Borrowed'),
  settle('settle', 'Settle up', 'Settle');

  const SharedMode(this.code, this.label, this.short);

  /// [label] names a saved record without a title; [short] is the segment (four fit at 360 dp).
  final String code, label, short;
}

class _Participant {
  _Participant(this.who, {this.included = true, this.input = ''});
  final String? who;
  bool included;
  String input;
}

/// Record shared money: one screen whose sections appear as you answer. The shared account is chosen first
/// (PLAN §18.3 G; preset from the group, the person's balance or the only account), then what happened, then who:
/// that account's groups or any person. A group bill is between you and the group (§18.3 F). Review shows each
/// share, the entries in plain words and each balance after saving; Save writes everything in one atomic step
/// through the shared-sources repository.
///
/// Query: `mode` (split | lent | borrowed | settle), `person`, `group`, `account` (a shared account key), `tx` (an
/// existing expense to split: it becomes the transfer you paid, so it is never counted twice), `bill` (edit a bill
/// made here).
class RecordSharedMoneyScreen extends StatefulWidget {
  const RecordSharedMoneyScreen({super.key, this.mode, this.person, this.group, this.tx, this.bill, this.account});
  final String? mode, person, group, tx, bill, account;

  @override
  State<RecordSharedMoneyScreen> createState() => _RecordSharedMoneyScreenState();
}

class _RecordSharedMoneyScreenState extends State<RecordSharedMoneyScreen> {
  static const route = 'people/record';
  final _amount = AmountController();
  final _title = TextEditingController();
  late String _id = const Uuid().v4();
  SharedMode _mode = SharedMode.split;
  bool _iPaid = true, _theyPaidMe = true, _seeded = false, _busy = false, _done = false;
  String? _bank, _payer, _withId, _person, _category, _error, _token, _adopt;
  int? _generation, _adoptUpdatedAt;
  int _date = LocalDate.today().epochDay;
  SplitMethod _method = SplitMethod.equal;
  List<_Participant> _people = [];
  SourceBill? _editing;

  /// The shared account the record goes to (§18.3 G).
  SourceKind? _account;

  /// Messages shown next to their field (DESIGN-STANDARDS §7), keyed by field.
  final Map<String, String> _fieldErrors = {};
  final Map<String, GlobalKey> _fieldKeys = {};
  final _scroll = ScrollController();

  GlobalKey _keyOf(String field) => _fieldKeys.putIfAbsent(field, GlobalKey.new);

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ seed

  void _seed(SourcesUiReady ready) {
    if (_seeded) return;
    _seeded = true;
    _generation = ready.generation;
    _token = ready.token;
    final s = ready.snapshot;
    _mode = SharedMode.values.where((m) => m.code == widget.mode).firstOrNull ?? SharedMode.split;
    final manual = manualAccounts(ready);
    SourceKind? given;
    try {
      given = widget.account == null ? null : SourceKind.of(widget.account!);
    } on FormatException {
      given = null;
    }
    _account =
        manual.where((a) => a.kind == given).firstOrNull?.kind ?? (manual.length == 1 ? manual.single.kind : null);
    if (widget.bill case final id?) {
      final bill = s.bill(id), split = s.splitOf(id);
      if (bill != null && split != null && !bill.deleted && bill.source.manual) {
        _editing = bill;
        _account = bill.source;
        _id = bill.id;
        _amount.setMinor(bill.total);
        _title.text = bill.title;
        _iPaid = split.iPaid;
        _payer = split.payer;
        _bank = bill.bankAccountId;
        _category = bill.categoryId;
        _date = bill.date;
        _method = split.method;
        _withId = split.groupId ?? split.participants.firstWhere((p) => !p.isMe).who;
        _people = [
          if (!split.includesMe) _Participant(null, included: false),
          for (final p in split.participants) _Participant(p.who, input: _inputText(split.method, p.input, p.share)),
        ];
        _sortYouFirst();
      }
      return;
    }
    if (widget.group case final id?) {
      final group = s.counterparty(id);
      if (group?.source case final k? when k.manual) _account = k;
      if (_mode == SharedMode.split) {
        _choose(s, id);
      } else {
        _pickPerson(ready, id);
      }
    }
    if (widget.person case final id?) {
      // A person is in every shared account: preset the one where you have a balance with them.
      if (given == null) {
        final withBalance = {for (final b in balancesById(ready)[id] ?? const <CounterpartyBalance>[]) b.source};
        final match = manual.where((a) => withBalance.contains(a.kind)).toList();
        if (match.length == 1) _account = match.single.kind;
      }
      if (_mode == SharedMode.split) {
        _choose(s, id);
      } else {
        _pickPerson(ready, id);
      }
    }
    if (widget.tx case final id?) {
      final t = ready.ledger.txs.where((t) => t.id == id).firstOrNull;
      if (t != null && t.type == TxType.expense && !s.linkedTxIds.contains(t.id) && !ready.unavailable.contains(t.id)) {
        _mode = SharedMode.split;
        _adopt = t.id;
        _adoptUpdatedAt = t.updatedAt;
        _amount.setMinor(t.amount);
        _bank = t.accountId;
        _date = LocalDate.fromEpochMs(t.date).epochDay;
        _category = t.categoryId;
        _title.text = t.note.trim();
        _iPaid = true;
      } else {
        _error = 'This entry is already part of a shared bill or no longer available.';
      }
    }
  }

  static String _inputText(SplitMethod m, int input, int share) => switch (m) {
    SplitMethod.equal => '',
    SplitMethod.exact => minorText(share),
    SplitMethod.percent => SplitEngine.basisPointsText(input),
    SplitMethod.shares => '$input',
  };

  static String minorText(int m) => '${m ~/ 100}.${(m % 100).toString().padLeft(2, '0')}';

  void _sortYouFirst() => _people.sort((a, b) => (a.who == null ? 0 : 1).compareTo(b.who == null ? 0 : 1));

  /// "With": a group pre-ticks its members (each can be unticked); a person adds just them. You are included.
  void _choose(SourcesSnapshot s, String id) {
    final c = s.counterparty(id);
    if (c == null) return;
    _withId = id;
    final keep = {for (final p in _people) p.who: p};
    _people = [
      keep[null] ?? _Participant(null),
      for (final m in c.group ? s.membersOf(c.id) : [c]) keep[m.id] ?? _Participant(m.id),
    ];
    if (_payer != null && !_people.any((p) => p.who == _payer)) _payer = null;
  }

  void _pickPerson(SourcesUiReady ready, String id) {
    _person = id;
    final balance = _balance(ready, id);
    _theyPaidMe = balance >= 0;
    if (_mode == SharedMode.settle && balance != 0) _amount.setMinor(balance.abs());
  }

  /// The balance with [id] in the chosen shared account only (balances are never netted across accounts).
  int _balance(SourcesUiReady ready, String id) =>
      _account == null ? 0 : partyBalance(ready, id, kind: _account).values.fold(0, (a, b) => a + b);

  /// Chooses the shared account. A group of another account no longer fits and is cleared; people stay.
  void _chooseAccount(SourcesUiReady ready, SourceKind kind) {
    if (_account == kind) return;
    _account = kind;
    final s = ready.snapshot;
    final withParty = s.counterparty(_withId ?? '');
    if (withParty != null && withParty.group) {
      _withId = null;
      _people = [];
      _payer = null;
    }
    if (s.counterparty(_person ?? '')?.group ?? false) _person = null;
    if (_person != null) _pickPerson(ready, _person!);
    _fieldErrors.remove('account');
    _error = null;
  }

  // ------------------------------------------------------------------ derived

  SourceKind? _source(SourcesSnapshot s) => _account;

  /// Who paid when "Someone else" is chosen: the person tapped, or the only other person when there is just one.
  String? get _effectivePayer {
    final others = [
      for (final p in _people)
        if (p.who != null) p.who!,
    ];
    if (_payer != null && others.contains(_payer)) return _payer;
    return others.length == 1 ? others.single : null;
  }

  List<_Participant> get _included => [
    for (final p in _people)
      if (p.included) p,
  ];

  /// Inputs for the split engine, in display order. Throws [RuleViolation] with the field's message.
  List<int> _inputs() => [
    for (final p in _included)
      switch (_method) {
        SplitMethod.equal => 1,
        SplitMethod.exact => p.input.trim().isEmpty ? 0 : peopleMinor(p.input, allowZero: true),
        SplitMethod.percent =>
          p.input.trim().isEmpty
              ? 0
              : (SplitEngine.percentToBasisPoints(p.input) ?? (throw RuleViolation('Enter a percentage like 33.33.'))),
        SplitMethod.shares =>
          int.tryParse(p.input.trim().isEmpty ? '1' : p.input.trim()) ??
              (throw RuleViolation('Enter a whole number of shares.')),
      },
  ];

  /// Live shares, or the message to show under the split (left to assign, too much, …).
  (List<int>?, String?) _preview(String currency) {
    final total = _amount.valueMinor;
    if (total == null || total <= 0) return (null, null);
    if (_included.isEmpty) return (null, 'Choose who shares this bill.');
    try {
      final inputs = _inputs();
      if (_method == SplitMethod.exact) {
        final left = SplitEngine.exactLeft(total, inputs);
        if (left != 0) {
          return (
            null,
            left > 0 ? '${_moneyText(currency, left)} left to assign' : '${_moneyText(currency, -left)} too much',
          );
        }
      }
      if (_method == SplitMethod.percent) {
        final left = SplitEngine.percentLeft(inputs);
        if (left != 0) {
          return (
            null,
            left > 0 ? '${SplitEngine.basisPointsText(left)}% left' : '${SplitEngine.basisPointsText(-left)}% too much',
          );
        }
      }
      final shares = SplitEngine.split(total, _method, inputs);
      final zero = _method == SplitMethod.equal && SplitEngine.equalHasZero(total, inputs.length);
      return (shares, zero ? 'Someone gets nothing: the amount is smaller than the number of people.' : null);
    } on RuleViolation catch (e) {
      return (null, e.message);
    }
  }

  /// The record to save, built and checked by the engine. Throws [RuleViolation] with a plain message.
  (SourceBill, BillSplit?) _candidate(SourcesUiReady ready) {
    final s = ready.snapshot;
    final source = _source(s);
    require(source != null, 'Choose a shared account.');
    require(source != SourceKind.splitwise, 'Splitwise bills come from Splitwise. Use Sync now.');
    final currency = appCurrency(ready, source!);
    require(currency != null, 'This shared account is missing.');
    final total = _amount.valueMinor;
    require(total != null && total > 0, 'Enter an amount.');
    final title = _title.text.trim();
    if (_mode == SharedMode.split) {
      require(
        _iPaid ? _bank != null : _effectivePayer != null,
        _iPaid ? 'Choose the account you paid from.' : 'Choose who paid.',
      );
      final inputs = _inputs();
      final (bill, split) = SourcesEngine.splitBill(
        id: _id,
        source: source,
        title: title.isEmpty ? 'Shared bill' : title,
        date: _date,
        currency: currency!,
        total: total!,
        method: _method,
        participants: [for (final (i, p) in _included.indexed) (p.who, inputs[i])],
        payer: _iPaid ? null : _effectivePayer,
        groupId: s.counterparty(_withId ?? '')?.group == true ? _withId : null,
        categoryId: _category,
        bankAccountId: _iPaid ? _bank : null,
        previous: _editing,
      );
      return (bill, split);
    }
    require(_bank != null, 'Choose the account the money went through.');
    final out = switch (_mode) {
      SharedMode.lent => true,
      SharedMode.borrowed => false,
      _ => !_theyPaidMe,
    };
    return (
      SourcesEngine.manual(
        id: _id,
        source: source,
        kind: BillKind.money,
        counterpartyId: _person!,
        title: title.isEmpty ? _mode.label : title,
        date: _date,
        currency: currency!,
        paid: out ? total! : 0,
        owed: out ? 0 : total!,
        bankAccountId: _bank,
      ),
      null,
    );
  }

  // ------------------------------------------------------------------ review and save

  /// Required fields, checked before the engine so each message sits next to its field. Null when complete.
  Map<String, String> _missing(SourcesUiReady ready) {
    final s = ready.snapshot;
    final total = _amount.valueMinor;
    return {
      if (_account == null) 'account': 'Choose a shared account.',
      if (total == null || total <= 0) 'amount': 'Enter an amount.',
      if (_mode == SharedMode.split) ...{
        if (s.counterparty(_withId ?? '') == null) 'with': 'Choose who you shared this with.',
        if (_iPaid && _bank == null) 'bank': 'Choose the account you paid from.',
        if (!_iPaid && _effectivePayer == null) 'payer': 'Choose who paid.',
        if (_category == null) 'category': 'Choose a category for your share.',
      } else ...{
        if (s.counterparty(_person ?? '') == null) 'person': 'Choose a person or group.',
        if (_bank == null) 'bank': 'Choose the account the money went through.',
      },
    };
  }

  /// Brings [field] (or the top of the form) into view.
  void _reveal(String? field) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = field == null ? null : _fieldKeys[field]?.currentContext;
    if (target != null) {
      unawaited(Scrollable.ensureVisible(target, alignment: 0.2, duration: const Duration(milliseconds: 200)));
    } else if (_scroll.hasClients) {
      unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut));
    }
  });

  Widget _fieldError(String field) => _fieldErrors[field] == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, 0, OrbitSpacing.gutter, OrbitSpacing.s),
          child: ValidationMessage(_fieldErrors[field]!),
        );

  Future<void> _review(SourcesUiReady ready) async {
    final missing = _missing(ready);
    if (missing.isNotEmpty) {
      setState(() {
        _fieldErrors
          ..clear()
          ..addAll(missing);
        _error = null;
      });
      _reveal(missing.keys.first);
      return;
    }
    _fieldErrors.clear();
    final (SourceBill, BillSplit?) record;
    try {
      record = _candidate(ready);
      SourcesEngine.plan(ready.snapshot, record.$1, ready.ledger.txs, adopt: _adoption);
    } catch (e) {
      setState(() => _error = sharedMessage(e, 'Review this form.'));
      _reveal(null);
      return;
    }
    setState(() => _error = null);
    final (bill, split) = record;
    final s = ready.snapshot;
    String name(String? id) => id == null ? 'You' : (s.counterparty(id)?.name ?? 'Someone');
    String account(String id) => accountName(ready.ledger, id) ?? 'Account';
    final entries = SourcesEngine.entriesFor(bill, s.accountOf(bill.source)!);
    final effects = split?.balanceEffects() ?? {bill.counterpartyId!: bill.net};
    final previous = _editing == null ? const <String, int>{} : (s.splitOf(_editing!.id)?.balanceEffects() ?? {});
    final c = bill.currency;
    Widget money(int m) => sharedMoney(context, m, c);
    // Coming back from Review must not hand focus back to Title (§3.8).
    final confirmed = await withoutFieldFocus(
      () => Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (context) => ReviewScreen(
            title: 'Review',
            primaryLabel: _editing == null ? 'Save' : 'Save changes',
            onConfirm: () => Navigator.of(context).pop(true),
            sections: [
              if (split != null)
                ReviewSection('Shares', [
                  for (final p in split.participants) ReviewRow(name(p.who), value: money(p.share)),
                ]),
              ReviewSection('Entries', [
                for (final e in entries) ReviewRow(entryWording(e, account), value: money(e.amount)),
                if (entries.isEmpty) const ReviewRow('Nothing moves in your accounts', text: ''),
              ]),
              ReviewSection('Balances after saving', [
                for (final id in {...effects.keys, ...previous.keys})
                  ReviewRow(name(id), value: _after(ready, id, (effects[id] ?? 0) - (previous[id] ?? 0), c)),
              ]),
            ],
            note: _adopt != null ? 'Your entry becomes the transfer you paid, so it is not counted twice.' : null,
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) await _save(ready, bill, split);
  }

  Widget _after(SourcesUiReady ready, String id, int change, String currency) =>
      BalanceTrailing(balances: {if (_balance(ready, id) + change != 0) currency: _balance(ready, id) + change});

  Map<EntryRole, String> get _adoption => _adopt == null ? const {} : {EntryRole.paidTransfer: _adopt!};

  Future<void> _save(SourcesUiReady ready, SourceBill bill, BillSplit? split) async {
    if (_busy || _done) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final store = LedgerScope.read(context);
    AtomicResult result;
    try {
      result = split != null
          ? await SharedMoneyActions.saveSplit(
              store,
              _generation!,
              _token!,
              bill,
              split,
              adopt: _adoption,
              expectedUpdatedAt: {?_adopt: _adoptUpdatedAt ?? 0},
            )
          : await SharedMoneyActions.money(store, _generation!, bill);
    } catch (e) {
      result = Refused(sharedMessage(e, 'Could not save. Review the records and try again.'));
    }
    if (!mounted) return;
    switch (result) {
      case Saved() || AlreadySaved():
        _done = true;
        _busy = false;
        final generation = _generation!;
        final isNew = _editing == null;
        final message = isNew ? 'Saved ${bill.title}' : 'Saved changes';
        if (isNew) {
          OrbitShell.showUndo(context, message, () => SharedMoneyActions.delete(store, generation, bill));
        } else {
          OrbitShell.showMessage(context, message);
        }
        // pop, not maybePop: the page's busy back handler must never keep a saved form open (double-save risk).
        Navigator.of(context).pop();
      case Refused(:final message) || Failed(:final message):
        setState(() {
          _busy = false;
          _error = message;
        });
        _reveal(null);
    }
  }

  // ------------------------------------------------------------------ pickers

  Future<String?> _chooseBank(SourcesUiReady ready, String currency) {
    // Money never moves between two shared accounts here: the other side is always one of your own accounts.
    final sources = {for (final a in ready.accounts) a.account.id, ...ready.snapshot.sourceAccountIds};
    final groups = {for (final g in ready.ledger.groups) g.id: g.name};
    return showAccountSelector(
      context,
      title: _mode == SharedMode.split ? 'Paid from' : 'Account',
      selectedId: _bank,
      accounts: [
        for (final a in ready.ledger.accounts)
          if (!a.deleted && !a.hidden && a.currency == currency && !sources.contains(a.id))
            AccountOption(id: a.id, name: a.name, currency: a.currency, group: groups[a.groupId]),
      ],
      empty: PickerEmpty(title: 'You need an account in $currency first'),
    );
  }

  static PickerEmpty _noPeople(BuildContext context) => PickerEmpty(
    title: 'No people yet',
    actionLabel: 'Add a person',
    onAction: () => peopleOpen(context, 'people/new/person'),
  );

  /// "With": the chosen shared account's groups, or any person (DESIGN-OVERHAUL §3.7, PLAN §18.3 E).
  Future<void> _pickWith(SourcesUiReady ready) async {
    final s = ready.snapshot;
    final picked = await showPartyPicker(
      context,
      selectedId: _withId,
      groups: partyPickerGroups(s, account: _account, groups: true, selectedId: _withId),
      empty: _noPeople(context),
    );
    if (picked != null) setState(() => _choose(s, picked));
  }

  Future<void> _addSomeone(SourcesUiReady ready) async {
    final s = ready.snapshot;
    final picked = await showPartyPicker(
      context,
      title: 'Add someone',
      groups: partyPickerGroups(s, where: (c) => !c.archived && !_people.any((p) => p.who == c.id)),
    );
    if (picked != null) setState(() => _people.add(_Participant(picked)));
  }

  /// Lent, borrowed or settle: a person, or a group of the chosen account (§18.3 F: the whole amount is with the
  /// group).
  Future<void> _pickPersonSheet(SourcesUiReady ready) async {
    final s = ready.snapshot;
    final picked = await showPartyPicker(
      context,
      title: 'With',
      selectedId: _person,
      groups: partyPickerGroups(s, account: _account, groups: true, selectedId: _person),
      empty: _noPeople(context),
    );
    if (picked != null) setState(() => _pickPerson(ready, picked));
  }

  Future<String?> _chooseCategory(SourcesUiReady ready) => showCategoryPicker(
    context,
    selectedId: _category,
    categories: [
      for (final c in ready.ledger.pickableCategories(TxType.expense))
        CategoryOption(id: c.id, name: c.name, groupId: c.parentId, archived: c.archived),
    ],
  );

  /// The date dialog runs without field focus, so closing it never re-opens the keyboard on Title (§3.8).
  Future<int?> _chooseDate() async {
    final current = LocalDate.ofEpochDay(_date);
    final picked = await withoutFieldFocus(
      () => showDatePicker(
        context: context,
        initialDate: DateTime(current.year, current.month, current.day),
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
      ),
    );
    return picked == null ? null : LocalDate(picked.year, picked.month, picked.day).epochDay;
  }

  /// F3's amount pad in a plain sheet ([openSharedAmountPad]).
  Future<void> _openKeypad(String? currency, String symbol) async {
    await openSharedAmountPad(context, _amount, currency: currency, symbol: symbol);
    if (mounted) setState(() => _fieldErrors.remove('amount'));
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) => PeopleSourcesBody(
    fallbackRoute: route,
    fallbackTitle: 'Record shared money',
    fallbackBusy: _busy,
    builder: (context, ready) {
      _seed(ready);
      // A field message goes away as soon as that field is filled in.
      if (_fieldErrors.isNotEmpty) {
        final still = _missing(ready);
        _fieldErrors.removeWhere((k, _) => !still.containsKey(k));
      }
      final s = ready.snapshot;
      final source = _source(s);
      final currency = source == null ? null : appCurrency(ready, source);
      final symbol = ready.ledger.currencies.where((c) => c.code == currency).firstOrNull?.symbol ?? currency ?? '';
      final title = _editing != null ? 'Edit shared bill' : 'Record shared money';
      final asks = _editing == null && _adopt == null;
      final sections = <Widget>[
        // Refusals sit at the top, next to the title, so they are seen without scrolling.
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(OrbitSpacing.gutter),
            child: RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
          ),
        // The shared account comes first (§18.3 G); then what happened (ORB-019), as one flat group.
        if (_editing == null) _accountSection(ready),
        if (asks)
          OrbitSection(
            title: 'What happened?',
            dividers: false,
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
            children: [
              Wrap(
                spacing: OrbitSpacing.s,
                children: [
                  for (final mode in SharedMode.values)
                    ChoiceChip(
                      label: Text(mode.short),
                      selected: _mode == mode,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onSelected: (_) => setState(() {
                        _mode = mode;
                        _error = null;
                        _fieldErrors.clear();
                      }),
                    ),
                ],
              ),
            ],
          ),
        ...(_mode == SharedMode.split
            ? _splitSections(ready, source, currency, symbol)
            : _moneySections(ready, source, currency, symbol)),
        const SizedBox(height: OrbitSpacing.gutter),
      ];
      return sharedPage(
        route: route,
        title: title,
        onBack: _busy && !_done ? () {} : null,
        bottomBar: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          child: OrbitButton.primary(
            label: _busy ? 'Saving…' : 'Review',
            onPressed: _busy || _done ? null : () => _review(ready),
          ),
        ),
        body: AbsorbPointer(
          absorbing: _busy,
          child: ListView(controller: _scroll, children: sections),
        ),
      );
    },
  );

  /// "Shared account" (§18.3 G, §18.13): a selector row like "Paid from" that opens F1's account picker with the
  /// shared accounts you record in by hand (Splitwise's bills come from Sync).
  Widget _accountSection(SourcesUiReady ready) {
    final accounts = manualAccounts(ready);
    final groups = {for (final g in ready.ledger.groups) g.id: g.name};
    return OrbitSection(
      key: _keyOf('account'),
      first: true,
      children: [
        if (accounts.isEmpty)
          OrbitListRow(
            leading: const Icon(Icons.add),
            headline: 'Create a shared account first',
            chevron: true,
            onTap: () => peopleOpen(context, newSharedAccountRoute),
          )
        else
          SelectorField<String>(
            key: const ValueKey('account-picker'),
            label: 'Shared account',
            value: _account?.code,
            display: (code) => accounts.where((a) => a.kind.code == code).firstOrNull?.name ?? 'Shared account',
            pick: (_) => showAccountSelector(
              context,
              title: 'Shared account',
              selectedId: _account?.code,
              accounts: [
                for (final a in accounts)
                  AccountOption(
                    id: a.kind.code,
                    name: a.name,
                    currency: a.currency,
                    group: groups[a.account.groupId],
                  ),
              ],
            ),
            onChanged: (code) => setState(() => _chooseAccount(ready, SourceKind.of(code))),
            error: _fieldErrors['account'],
          ),
      ],
    );
  }

  /// The screen's hero (DESIGN-OVERHAUL §3.4): the amount, centred at 28 sp; a tap opens the keypad.
  Widget _amountHero(String? currency, String symbol) => SharedAmountHero(
    key: _keyOf('amount'),
    controller: _amount,
    currency: currency,
    symbol: symbol,
    error: _fieldErrors['amount'],
    onTap: () => _openKeypad(currency, symbol),
  );

  /// Title (or note) under the hero: a plain underlined field, centred, never focused by itself (§3.4, §3.8).
  Widget _titleField(String hint) {
    final scheme = Theme.of(context).colorScheme;
    UnderlineInputBorder line(Color color) => UnderlineInputBorder(borderSide: BorderSide(color: color));
    return Padding(
      padding: const EdgeInsets.fromLTRB(OrbitSpacing.xl, 0, OrbitSpacing.xl, OrbitSpacing.s),
      child: TextField(
        key: const ValueKey('title-field'),
        controller: _title,
        autofocus: false,
        textAlign: TextAlign.center,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        style: OrbitText.row.copyWith(color: scheme.onSurface),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: OrbitText.row.copyWith(color: scheme.onSurfaceVariant),
          filled: false,
          isDense: true,
          border: line(scheme.outlineVariant),
          enabledBorder: line(scheme.outlineVariant),
          focusedBorder: line(scheme.primary),
        ),
      ),
    );
  }

  Widget _bankRow(SourcesUiReady ready, String? currency, String label) => SelectorField<String>(
    key: _keyOf('bank'),
    label: label,
    value: _bank,
    display: (id) => accountName(ready.ledger, id) ?? 'Account',
    enabled: currency != null,
    pick: (_) => _chooseBank(ready, currency!),
    onChanged: (id) => setState(() => _bank = id),
    error: _fieldErrors['bank'],
  );

  /// "₹300.00" for messages: the ledger's symbol and the user's digit grouping.
  String _moneyText(String currency, int minor) =>
      '${currencySymbolOf(context, currency) ?? '$currency '}${sharedNumbers(context, currency).formatMinor(minor)}';

  Widget _dateRow() => SelectorField<int>(
    label: 'Date',
    value: _date,
    display: (day) => '${LocalDate.ofEpochDay(day)}',
    pick: (_) => _chooseDate(),
    onChanged: (day) => setState(() => _date = day),
  );

  /// One person in the split (§3.5): the name always gets the free width on one line. Exact, % and Shares add a
  /// compact 88 dp field; % and Shares show the computed share under the name; Equal shows it on the right.
  Widget _splitRow(SourcesSnapshot s, _Participant p, int? share, String? currency, String symbol) {
    final scheme = Theme.of(context).colorScheme;
    final name = p.who == null ? 'You' : (s.counterparty(p.who!)?.name ?? 'Someone');
    final input = p.included && _method != SplitMethod.equal;
    final shareText = share == null || currency == null ? null : _moneyText(currency, share);
    final under = _method == SplitMethod.percent || _method == SplitMethod.shares;
    void toggle() => setState(() => p.included = !p.included);
    final dim = scheme.onSurfaceVariant;
    return ConstrainedBox(
      key: ValueKey('split-row-${p.who ?? 'me'}'),
      constraints: const BoxConstraints(minHeight: OrbitDimensions.listRow),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: InkWell(
                onTap: toggle,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: OrbitSpacing.xs),
                  child: Row(
                    children: [
                      Checkbox(value: p.included, onChanged: (_) => toggle()),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              name,
                              key: ValueKey('split-name-${p.who ?? 'me'}'),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: OrbitText.row.copyWith(color: scheme.onSurface),
                            ),
                            if (under && shareText != null)
                              Text(
                                shareText,
                                key: ValueKey('split-share-${p.who ?? 'me'}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: OrbitText.rowSecondary.copyWith(color: dim),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (input)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: OrbitSpacing.s, end: OrbitSpacing.gutter),
              child: SizedBox(
                width: 88,
                child: Semantics(
                  label: 'Share for $name',
                  child: TextFormField(
                    key: ValueKey('input-${p.who}-${_method.code}'),
                    initialValue: p.input,
                    keyboardType: TextInputType.numberWithOptions(decimal: _method != SplitMethod.shares),
                    textAlign: TextAlign.end,
                    style: OrbitText.amount.copyWith(color: scheme.onSurface),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: scheme.surfaceContainer,
                      contentPadding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.s, vertical: OrbitSpacing.m),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(OrbitRadius.small),
                        borderSide: BorderSide.none,
                      ),
                      hintText: switch (_method) {
                        SplitMethod.exact => '0.00',
                        SplitMethod.percent => '0',
                        _ => '1',
                      },
                      hintStyle: OrbitText.amount.copyWith(color: dim),
                      prefixText: _method == SplitMethod.exact ? symbol : null,
                      prefixStyle: OrbitText.amount.copyWith(color: dim),
                      suffixText: switch (_method) {
                        SplitMethod.percent => '%',
                        SplitMethod.shares => '×',
                        _ => null,
                      },
                      suffixStyle: OrbitText.amount.copyWith(color: dim),
                    ),
                    onChanged: (v) => setState(() => p.input = v),
                  ),
                ),
              ),
            )
          else if (_method == SplitMethod.equal && shareText != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: OrbitSpacing.s, end: OrbitSpacing.gutter),
              child: Text(
                shareText,
                key: ValueKey('split-share-${p.who ?? 'me'}'),
                style: OrbitText.amount.copyWith(color: scheme.onSurface),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _splitSections(SourcesUiReady ready, SourceKind? source, String? currency, String symbol) {
    final s = ready.snapshot;
    final withParty = s.counterparty(_withId ?? '');
    final (shares, message) = _preview(currency ?? '');
    final categories = ready.ledger.categories;
    String categoryText(String id) {
      final category = categories.where((c) => c.id == id).firstOrNull;
      final parent = categories.where((c) => c.id == category?.parentId).firstOrNull;
      if (category == null) return 'Category';
      return parent == null ? category.name : '${parent.name} › ${category.name}';
    }

    final others = [
      for (final p in _people)
        if (p.who != null) p,
    ];
    var shareIndex = 0;
    return [
      _amountHero(currency, symbol),
      _titleField('Title'),
      OrbitSection(
        key: _keyOf('with'),
        title: 'With',
        dividers: false,
        children: [
          _fieldError('with'),
          OrbitListRow(
            leading: withParty == null ? const Icon(Icons.people_outline) : partyAvatar(context, withParty),
            headline: withParty?.name ?? 'Choose people or a group',
            supporting: withParty?.group ?? false
                ? 'Between you and the group · shares are shown only'
                : (source == null ? null : 'In ${sharedName(ready, source)}'),
            chevron: true,
            onTap: source == null ? null : () => _pickWith(ready),
          ),
          if (withParty != null) ...[
            for (final p in _people)
              _splitRow(s, p, p.included && shares != null ? shares[shareIndex++] : null, currency, symbol),
            if (source != null)
              OrbitListRow(
                leading: const Icon(Icons.person_add_alt_outlined),
                headline: 'Add someone',
                onTap: () => _addSomeone(ready),
              ),
          ],
        ],
      ),
      if (ready.account(SourceKind.splitwise) != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
          child: Text('Splitwise bills come from Sync.', style: OrbitText.dim(context, OrbitText.caption)),
        ),
      OrbitSection(
        title: 'Split',
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
        dividers: false,
        children: [
          OrbitSegmentedControl<SplitMethod>(
            segments: const [
              OrbitSegment(SplitMethod.equal, 'Equal'),
              OrbitSegment(SplitMethod.exact, 'Exact'),
              OrbitSegment(SplitMethod.percent, '%'),
              OrbitSegment(SplitMethod.shares, 'Shares'),
            ],
            selected: _method,
            onChanged: (m) => setState(() {
              _method = m;
              for (final p in _people) {
                p.input = '';
              }
            }),
          ),
          if (message != null) ...[const SizedBox(height: OrbitSpacing.s), ValidationMessage(message)],
        ],
      ),
      OrbitSection(
        key: _keyOf('payer'),
        title: 'Who paid',
        dividers: false,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
            child: OrbitSegmentedControl<bool>(
              segments: [
                const OrbitSegment(true, 'Me'),
                OrbitSegment(false, 'Someone else', enabled: _adopt == null),
              ],
              selected: _iPaid,
              onChanged: (v) => setState(() => _iPaid = v),
            ),
          ),
          const SizedBox(height: OrbitSpacing.xs),
          if (_iPaid)
            _bankRow(ready, currency, 'From')
          else ...[
            if (others.isEmpty) const OrbitListRow(headline: 'Choose who you shared this with first'),
            for (final p in others)
              OrbitListRow(
                headline: s.counterparty(p.who!)?.name ?? 'Someone',
                selected: _effectivePayer == p.who,
                onTap: () => setState(() => _payer = p.who),
              ),
            _fieldError('payer'),
          ],
        ],
      ),
      OrbitSection(
        children: [
          SelectorField<String>(
            key: _keyOf('category'),
            label: 'Category',
            value: _category,
            display: categoryText,
            pick: (_) => _chooseCategory(ready),
            onChanged: (id) => setState(() => _category = id),
            error: _fieldErrors['category'],
          ),
          _dateRow(),
        ],
      ),
    ];
  }

  List<Widget> _moneySections(SourcesUiReady ready, SourceKind? source, String? currency, String symbol) {
    final s = ready.snapshot;
    final person = s.counterparty(_person ?? '');
    final balance = person == null ? 0 : _balance(ready, person.id);
    final amount = _amount.valueMinor ?? 0;
    final flips = _mode == SharedMode.settle && person != null && amount > balance.abs();
    return [
      _amountHero(currency, symbol),
      if (flips)
        const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
            child: ValidationMessage('This is more than the balance, so the balance flips.'),
          ),
        ),
      _titleField('Note (optional)'),
      OrbitSection(
        key: _keyOf('person'),
        title: 'With',
        dividers: false,
        children: [
          OrbitListRow(
            leading: person == null ? const Icon(Icons.person_outline) : partyAvatar(context, person),
            headline: person?.name ?? 'Choose a person or group',
            supporting: source == null ? null : 'In ${sharedName(ready, source)}',
            trailing: person == null || currency == null
                ? null
                : BalanceTrailing(balances: {if (balance != 0) currency: balance}),
            chevron: true,
            onTap: source == null ? null : () => _pickPersonSheet(ready),
          ),
          _fieldError('person'),
          if (_mode == SharedMode.settle)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.xs),
              child: OrbitSegmentedControl<bool>(
                segments: const [OrbitSegment(true, 'They paid you'), OrbitSegment(false, 'You paid them')],
                selected: _theyPaidMe,
                onChanged: (v) => setState(() => _theyPaidMe = v),
              ),
            ),
        ],
      ),
      OrbitSection(
        children: [
          _bankRow(ready, currency, switch (_mode) {
            SharedMode.lent => 'Paid from',
            SharedMode.borrowed => 'Received into',
            _ => _theyPaidMe ? 'Received into' : 'Paid from',
          }),
          _dateRow(),
        ],
      ),
    ];
  }
}
