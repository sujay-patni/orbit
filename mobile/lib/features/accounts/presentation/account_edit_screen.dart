import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/goals/goals.dart' show GoalsRepository, GoalsSnapshot;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// Treat blank input and a lone minus as zero. Round half up.
int? parseSignedAccountAmount(String input) {
  final clean = input.replaceAll(',', '').trim();
  if (clean.isEmpty || clean == '-') return 0;
  try {
    return ExactDecimal.parse(clean).movePointRight(2).setScale(0, Rounding.halfUp).toIntExact();
  } catch (_) {
    return null;
  }
}

class AccountEditScreen extends StatefulWidget {
  const AccountEditScreen({super.key, this.id, this.presetKind, this.presetCurrency, this.suggestedName});
  final String? id;

  /// A new account's group kind and currency, from a prerequisite's Create (F8): "Add an investment
  /// account". When no group of that kind exists, one is created on save. A new account pops with its id.
  final String? presetKind, presetCurrency;

  /// An editable initial name for a new account.
  final String? suggestedName;
  @override
  State<AccountEditScreen> createState() => _AccountEditScreenState();
}

class _AccountEditScreenState extends State<AccountEditScreen> {
  OrbitRouteUiState? _ui;
  late LedgerStore _store;
  late GoalsRepository _goals;
  late String _id, _group, _currency, _statement, _payment;
  late int _generation;
  late bool _isNew, _hidden, _include, _asExpense;
  String? _payFrom, _error;
  final _name = TextEditingController(), _amount = TextEditingController(), _note = TextEditingController();
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    _store = LedgerScope.read(context);
    _goals = GoalsRepository.of(_store.runtime);
    final s = _store.state;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final existing = s.accountById[widget.id];
    _isNew = ui.read<bool>('accountEdit.new') ?? (widget.id == null);
    _id = ui.read<String>('accountEdit.id') ?? widget.id ?? const Uuid().v4();
    _generation = ui.read<int>('accountEdit.generation') ?? _store.runtime.datasetGeneration.value;
    _group =
        ui.read<String>('accountEdit.group') ??
        existing?.groupId ??
        _presetGroup(s.groups) ??
        s.groups.firstOrNull?.id ??
        _newGroupPrefix + GroupKind.bank;
    final presetCurrency = s.currencies.any((c) => c.code == widget.presetCurrency) ? widget.presetCurrency : null;
    _currency = ui.read<String>('accountEdit.currency') ?? existing?.currency ?? presetCurrency ?? s.mainCurrency;
    _payFrom = ui.contains('accountEdit.payFrom') ? ui.read<String>('accountEdit.payFrom') : existing?.payFromAccountId;
    _statement = ui.read<String>('accountEdit.statement') ?? '${existing?.statementDay ?? 1}';
    _payment = ui.read<String>('accountEdit.payment') ?? '${existing?.paymentDay ?? 1}';
    _hidden = ui.read<bool>('accountEdit.hidden') ?? existing?.hidden ?? false;
    _include = ui.read<bool>('accountEdit.include') ?? existing?.includeInTotals ?? true;
    _asExpense = ui.read<bool>('accountEdit.asExpense') ?? existing?.transferAsExpense ?? false;
    _error = ui.read<String>('accountEdit.error');
    _name.text =
        ui.read<String>('accountEdit.name') ??
        existing?.name ??
        (widget.id == null ? widget.suggestedName : null) ??
        '';
    final balance = s.balances[existing?.id] ?? 0;
    _amount.text =
        ui.read<String>('accountEdit.amount') ??
        (balance == 0 ? '' : '${balance < 0 ? '-' : ''}${minorToInput(balance.abs())}');
    _note.text = ui.read<String>('accountEdit.note') ?? existing?.note ?? '';
    for (final field in [_name, _amount, _note]) {
      field.addListener(_remember);
    }
    _remember();
  }

  /// A group that does not exist yet: `new:<kind>`. Created just before the account is saved (F8), so
  /// Add account always has a group to choose, even on a fresh install with none.
  static const _newGroupPrefix = 'new:';

  String? _presetGroup(List<AccountGroup> groups) {
    final kind = widget.presetKind;
    if (kind == null || widget.id != null) return null;
    return groups.where((g) => g.kind == kind).firstOrNull?.id ?? _newGroupPrefix + kind;
  }

  /// Existing groups, then a "new" choice for each kind not yet present, so the list is never empty.
  List<(String, String)> _groupChoices() {
    final groups = _store.state.groups;
    final kinds = groups.map((g) => g.kind).toSet();
    final added = <String>{};
    return [
      for (final g in groups) (g.id, g.name),
      for (final (kind, name) in GroupKind.choices)
        if (!kinds.contains(kind) && added.add(kind)) (_newGroupPrefix + kind, name),
    ];
  }

  String _groupName(String id) => id.startsWith(_newGroupPrefix)
      ? GroupKind.choices.where((c) => c.$1 == id.substring(_newGroupPrefix.length)).firstOrNull?.$2 ?? ''
      : _store.state.groupById[id]?.name ?? '';

  String? _kindOf(String id) =>
      id.startsWith(_newGroupPrefix) ? id.substring(_newGroupPrefix.length) : _store.state.groupById[id]?.kind;

  void _remember() {
    final values = <String, Object?>{
      'new': _isNew,
      'id': _id,
      'generation': _generation,
      'group': _group,
      'currency': _currency,
      'payFrom': _payFrom,
      'statement': _statement,
      'payment': _payment,
      'hidden': _hidden,
      'include': _include,
      'asExpense': _asExpense,
      'error': _error,
      'name': _name.text,
      'amount': _amount.text,
      'note': _note.text,
    };
    for (final entry in values.entries) {
      _ui!.write('accountEdit.${entry.key}', entry.value);
    }
  }

  void _change(VoidCallback action) => setState(() {
    action();
    _remember();
  });
  void _fail(String message) => _change(() => _error = message);

  Future<void> _pick<T>(
    String label,
    List<(T, String)> Function() options,
    ValueChanged<T> onPick,
  ) async {
    final result = await showDialog<(T,)>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(label.replaceAll('\n', ' ')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (value, text) in options())
                TextButton(
                  onPressed: () => Navigator.pop(c, (value,)),
                  child: Text(text),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && result != null) _change(() => onPick(result.$1));
  }

  Future<void> _currencyPicker(bool locked) async {
    if (locked) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Currency'),
          content: const Text(
            'Money in this account is reserved for goals. Release those reservations in Goals before changing its currency.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } else {
      await _pick<String>(
        'Currency',
        () => [
          for (final c in _store.state.currencies) (c.code, '${c.symbol}  ${c.code}'),
        ],
        (value) => _currency = value,
      );
    }
  }

  Future<void> _save() async {
    if (_busy || !_goals.ready.value || !_goals.state.value.loaded || _goals.state.value.error != null) {
      return;
    }
    if (_name.text.trim().isEmpty) {
      _fail('Enter a name.');
      return;
    }
    final target = parseSignedAccountAmount(_amount.text);
    if (target == null) {
      _fail("Amount isn't a number.");
      return;
    }
    if (_group.startsWith(_newGroupPrefix)) {
      final kind = _kindOf(_group)!;
      final groups = _store.state.groups;
      final group = AccountGroup(
        id: const Uuid().v4(),
        name: _groupName(_group),
        kind: kind,
        sortOrder: groups.isEmpty ? 0 : groups.map((g) => g.sortOrder).reduce((a, b) => a > b ? a : b) + 1,
      );
      await _store.saveGroup(group);
      if (!mounted) return;
      _group = group.id;
      _remember();
    }
    final s = _store.state, kind = _store.state.groupById[_group]?.kind;
    final card = kind == GroupKind.card;
    final canBeExpense = !{
      GroupKind.cash,
      GroupKind.bank,
      GroupKind.card,
      GroupKind.debit,
    }.contains(kind);
    final current = s.accountById[_id];
    final orders = s.accounts.where((a) => a.groupId == _group).map((a) => a.sortOrder);
    final order = orders.isEmpty ? 1 : orders.reduce((a, b) => a > b ? a : b) + 1;
    final base =
        current ??
        Account(
          id: _id,
          name: '',
          groupId: _group,
          currency: _currency,
          hidden: false,
          sortOrder: order,
        );
    final account = base.copyWith(
      name: _name.text.trim(),
      groupId: _group,
      currency: _currency,
      hidden: _hidden,
      includeInTotals: _include,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      statementDay: card ? (int.tryParse(_statement) ?? 1).clamp(1, 31) : null,
      paymentDay: card ? (int.tryParse(_payment) ?? 1).clamp(1, 31) : null,
      payFromAccountId: card ? _payFrom : null,
      transferAsExpense: canBeExpense && _asExpense,
    );
    setState(() => _busy = true);
    final result = await _store.submitAccount(
      account,
      isNew: _isNew,
      targetBalance: target,
      expectedDatasetGeneration: _generation,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case AccountSaved():
        // A new account returns its id, so a prerequisite's caller can select it (F8).
        Navigator.of(context).pop(_isNew ? _id : null);
      case AccountFailed(:final message):
        _fail(message);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'The account can be restored from Deleted accounts. Its transactions stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Delete',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    if (_generation != _store.runtime.datasetGeneration.value) {
      _fail('Your data was replaced. Review this account before saving.');
      return;
    }
    final current = _store.state.accountById[_id];
    if (current == null || current.deleted) {
      _fail('This account is no longer available. Reopen it before saving.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _store.saveAccount(current.copyWith(deleted: true));
      final rows = await _store.runtime.boundary.read(_store.dao.snapshot);
      if (!mounted) return;
      if (rows.accounts.any((a) => a.id == _id && a.deleted)) {
        Navigator.pop(context);
      } else {
        _fail('Account could not be deleted.');
      }
    } catch (_) {
      if (mounted) _fail('Account could not be deleted.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final field in [_name, _amount, _note]) {
      field.dispose();
    }
    super.dispose();
  }

  Widget _textRow(
    String label,
    TextEditingController field, {
    bool multi = false,
    bool amount = false,
  }) => _row(
    label,
    TextField(
      controller: field,
      enabled: !_busy,
      minLines: 1,
      maxLines: multi ? 3 : 1,
      style: const TextStyle(fontSize: 14, height: 19 / 14),
      keyboardType: amount ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
      inputFormatters: amount ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))] : null,
      onChanged: (_) {
        if (_error != null) _change(() => _error = null);
      },
      decoration: InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.never,
        border: InputBorder.none,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
      ),
    ),
  );
  Widget _row(String label, Widget child, {VoidCallback? onTap}) => InkWell(
    onTap: _busy ? null : onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 17),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 61,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    height: 17 / 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(child: child),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(left: 68),
            child: Divider(height: .5, thickness: .5),
          ),
        ],
      ),
    ),
  );
  Widget _pickerRow(String label, String text, VoidCallback action) => _row(
    label,
    ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: const TextStyle(fontSize: 14, height: 19 / 14),
        ),
      ),
    ),
    onTap: action,
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GoalsSnapshot>(
    valueListenable: _goals.state,
    builder: (context, snapshot, _) => ValueListenableBuilder<bool>(
      valueListenable: _goals.ready,
      builder: (context, ready, _) {
        final s = LedgerScope.of(context).state, kind = _kindOf(_group);
        final card = kind == GroupKind.card;
        final canBeExpense = !{
          GroupKind.cash,
          GroupKind.bank,
          GroupKind.card,
          GroupKind.debit,
        }.contains(kind);
        final currencyLocked =
            !_isNew &&
            snapshot.allocations.any(
              (a) => a.accountId == _id && a.amountMinor != 0,
            );
        final available = ready && snapshot.loaded && snapshot.error == null;
        final cycle = cardCycle(
          LocalDate.today(),
          (int.tryParse(_statement) ?? 1).clamp(1, 31),
        );
        final previous = cardCycle(
          cycle.start.minusDays(1),
          (int.tryParse(_statement) ?? 1).clamp(1, 31),
        );
        String date(LocalDate d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
        Widget cycleRow(String title, Period p) => Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 14))),
            Flexible(
              flex: 2,
              child: Text(
                '${date(p.start)} ~ ${date(p.endInclusive)} (Pay: ${date(cardDueDate(p, (int.tryParse(_payment) ?? 1).clamp(1, 31)))})',
                style: const TextStyle(fontSize: 12),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        );
        return PageFrame(
          route: 'accountEdit/${widget.id ?? 'new'}',
          onBack: _busy ? () {} : null,
          child: Column(
            children: [
              OrbitTopBar(
                title: _isNew ? 'Add Account' : 'Account Info',
                back: true,
                onBack: _busy ? () {} : null,
                actions: [
                  if (!_isNew)
                    IconButton(
                      tooltip: 'Delete account',
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline),
                    ),
                ],
              ),
              Expanded(
                child: ListView(
                  key: const PageStorageKey('money.accountEdit'),
                  padding: const EdgeInsets.only(top: 21),
                  children: [
                    _pickerRow(
                      'Group',
                      _groupName(_group),
                      () => _pick<String>(
                        'Group',
                        _groupChoices,
                        (value) => _group = value,
                      ),
                    ),
                    _textRow('Name', _name),
                    _row(
                      'Amount',
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _amount,
                              enabled: !_busy,
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                                signed: true,
                              ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.\-]'),
                                ),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Amount',
                                floatingLabelBehavior: FloatingLabelBehavior.never,
                                border: InputBorder.none,
                              ),
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                          TextButton(
                            onPressed: !_busy && available ? () => _currencyPicker(currencyLocked) : null,
                            child: Text(symbol(_currency)),
                          ),
                        ],
                      ),
                    ),
                    if (card)
                      _pickerRow(
                        'Payment',
                        s.accountById[_payFrom]?.name ?? '',
                        () => _pick<String?>(
                          'Payment',
                          () => [
                            (null, '—'),
                            for (final a in _store.state.liveAccounts.where(
                              (a) => !a.isCard && !a.hidden,
                            ))
                              (a.id, a.name),
                          ],
                          (value) => _payFrom = value,
                        ),
                      ),
                    _textRow('Description', _note, multi: true),
                    if (card) ...[
                      const SizedBox(height: 37),
                      _pickerRow(
                        'Settlement\nDate',
                        'Every $_statement',
                        () => _pick<String>(
                          'Settlement Date',
                          () => [
                            for (var day = 1; day <= 31; day++) ('$day', 'Every $day'),
                          ],
                          (value) => _statement = value,
                        ),
                      ),
                      _pickerRow(
                        'Payment\nDate',
                        'Every $_payment',
                        () => _pick<String>(
                          'Payment Date',
                          () => [
                            for (var day = 1; day <= 31; day++) ('$day', 'Every $day'),
                          ],
                          (value) => _payment = value,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(21, 28, 21, 20),
                        child: ColoredBox(
                          color: Theme.of(context).colorScheme.surfaceContainerLow,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                cycleRow('Balance Payable', previous),
                                const SizedBox(height: 12),
                                cycleRow('Outst. Balance', cycle),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ] else
                      const SizedBox(height: 20),
                    if (canBeExpense)
                      SwitchListTile(
                        title: const Text(
                          'Transfer-Expense',
                          style: TextStyle(fontSize: 13),
                        ),
                        value: _asExpense,
                        onChanged: _busy ? null : (value) => _change(() => _asExpense = value),
                      ),
                    SwitchListTile(
                      title: const Text(
                        'Include in totals',
                        style: TextStyle(fontSize: 13),
                      ),
                      value: _include,
                      onChanged: _busy ? null : (value) => _change(() => _include = value),
                    ),
                    ListTile(
                      title: const Text(
                        'Show/Hide Setting',
                        style: TextStyle(fontSize: 13),
                      ),
                      trailing: Icon(
                        _hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        semanticLabel: _hidden ? 'Hidden' : 'Shown',
                      ),
                      onTap: _busy ? null : () => _change(() => _hidden = !_hidden),
                    ),
                    if (snapshot.error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 17),
                        child: Text(
                          snapshot.error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 17),
                        child: Text(
                          _error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 10, 15, 18),
                child: SizedBox(
                  width: double.infinity,
                  height: 45,
                  child: FilledButton(
                    onPressed: available && !_busy ? _save : null,
                    child: const Text('Save'),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
