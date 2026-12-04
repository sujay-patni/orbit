import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:orbit/core/design_system/components.dart' show showOrbitDatePicker;
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_keypad.dart' show CurrencyOption;
import 'package:orbit/core/design_system/inputs/amount/money_field.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/inputs/validation_message.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:uuid/uuid.dart';

String goalError(Object error) => switch (error) {
  final StateError e => e.message,
  final FormatException e => e.message,
  _ => '$error',
};

/// UI labels only; persisted goal kinds and their rules remain in the Goals engine.
String goalKindLabel(String kind) => switch (kind) {
  Goal.saving => 'Savings goal',
  Goal.sinking => 'Recurring cost',
  Goal.planned => 'One-off purchase',
  Goal.emergency => 'Emergency fund',
  _ => 'Goal',
};

/// Retain scalar draft fields and version tokens when the widget is recreated.
class GoalForm extends StatefulWidget {
  const GoalForm({
    super.key,
    required this.original,
    required this.renew,
    required this.busy,
    required this.token,
    required this.mainCurrency,
    required this.currencies,
    this.snapshot,
    required this.save,
    this.options = GoalOptions.none,
    this.categories = const [],
    this.tags = const [],
    this.saveError,
  });
  final String? saveError;
  final GoalOptions options;
  final List<Category> categories;
  final List<Tag> tags;
  final Goal? original;
  final bool renew, busy;
  final String token, mainCurrency;
  final List<Currency> currencies;
  final GoalsSnapshot? snapshot;

  /// The last argument is the D4 renewal choice: carry the leftover reservations (true) or release them.
  final void Function(Goal, String, int?, GoalOptions, bool) save;
  @override
  State<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<GoalForm> {
  final name = TextEditingController(),
      due = TextEditingController(),
      next = TextEditingController(),
      note = TextEditingController(),
      from = TextEditingController(),
      to = TextEditingController(),
      refill = TextEditingController();
  List<TextEditingController> get fields => [
    name,
    due,
    next,
    note,
    from,
    to,
    refill,
  ];
  final target = AmountController();
  late List<String> categoryIds, tagIds;
  late bool carry;
  late String id, generation, kind, currency;
  late int? revision;
  late final seed = widget.original;
  OrbitRouteUiState? saved;
  String? error;
  String? errorField;
  bool suggestionsOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final data = saved!.read<Map<String, Object?>>('goal-form') ?? const {};
    id = data['id'] as String? ?? seed?.id ?? const Uuid().v4();
    generation = data['generation'] as String? ?? widget.token;
    revision = data.containsKey('revision') ? data['revision'] as int? : seed?.revision;
    kind = data['kind'] as String? ?? seed?.kind ?? Goal.saving;
    currency = data['currency'] as String? ?? seed?.currency ?? widget.mainCurrency;
    name.text = data['name'] as String? ?? seed?.name ?? '';
    target.setExpression(data['target'] as String? ?? (seed == null ? '' : GoalEngine.input(seed!.targetMinor)));
    due.text = data['due'] as String? ?? (widget.renew ? '' : seed?.dueDate ?? '');
    next.text =
        data['next'] as String? ??
        (widget.renew ? '${LocalDate.today()}' : seed?.nextContributionDate ?? '${LocalDate.today()}');
    note.text = data['note'] as String? ?? widget.options.note;
    from.text = data['from'] as String? ?? widget.options.from ?? '';
    to.text = data['to'] as String? ?? widget.options.to ?? '';
    refill.text = data['refill'] as String? ?? widget.options.refillBy ?? '';
    categoryIds = List<String>.from(
      data['categoryIds'] as List<String>? ?? widget.options.categoryIds,
    );
    tagIds = List<String>.from(
      data['tagIds'] as List<String>? ?? widget.options.tagIds,
    );
    carry = data['carry'] as bool? ?? true;
    suggestionsOpen = data['suggestionsOpen'] as bool? ?? false;
    target.addListener(_remember);
    for (final field in fields) {
      field.addListener(_remember);
    }
    _remember();
  }

  void _remember() => saved!.write('goal-form', <String, Object?>{
    'id': id,
    'generation': generation,
    'revision': revision,
    'kind': kind,
    'currency': currency,
    'name': name.text,
    'target': target.text,
    'due': due.text,
    'next': next.text,
    'note': note.text,
    'from': from.text,
    'to': to.text,
    'refill': refill.text,
    'categoryIds': List<String>.from(categoryIds),
    'tagIds': List<String>.from(tagIds),
    'carry': carry,
    'suggestionsOpen': suggestionsOpen,
  });

  @override
  void dispose() {
    target.dispose();
    for (final field in fields) {
      field.dispose();
    }
    super.dispose();
  }

  String? _date(TextEditingController field) => field.text.trim().isEmpty ? null : field.text.trim();

  GoalOptions _options() => GoalOptions(
    note: note.text,
    categoryIds: List.of(categoryIds),
    tagIds: List.of(tagIds),
    from: _date(from),
    to: _date(to),
    refillBy: _date(refill),
  );

  void _select(List<String> ids, String id, bool selected) => setState(() {
    if (selected) {
      if (!ids.contains(id)) ids.add(id);
    } else {
      ids.removeWhere((v) => v == id);
    }
    _remember();
  });

  List<Widget> _optionFields() {
    final categories = {for (final c in widget.categories) c.id: c};
    final tags = {for (final t in widget.tags) t.id: t};
    final categoryChoices = {
      for (final c in widget.categories)
        if (c.type == TxType.expense && !c.archived) c.id,
      ...categoryIds,
    };
    final tagChoices = {...tags.keys, ...tagIds};
    String categoryLabel(String id) {
      final c = categories[id];
      if (c == null) return 'Unavailable category ($id)';
      if (c.archived) return '${c.name} (archived)';
      if (c.type != TxType.expense) return '${c.name} (unavailable)';
      return c.name;
    }

    return [
      const Text('Categories'),
      if (categoryChoices.isEmpty) const Text('No expense categories available.'),
      Wrap(
        spacing: 8,
        children: [
          for (final id in categoryChoices)
            FilterChip(
              key: ValueKey('goal-category-$id'),
              selected: categoryIds.contains(id),
              label: Text(categoryLabel(id)),
              onSelected: widget.busy ? null : (v) => _select(categoryIds, id, v),
            ),
        ],
      ),
      const Text('Tags'),
      if (tagChoices.isEmpty) const Text('No tags available.'),
      Wrap(
        spacing: 8,
        children: [
          for (final id in tagChoices)
            FilterChip(
              key: ValueKey('goal-tag-$id'),
              selected: tagIds.contains(id),
              label: Text(tags[id]?.name ?? 'Unavailable tag ($id)'),
              onSelected: widget.busy ? null : (v) => _select(tagIds, id, v),
            ),
        ],
      ),
      dateField(from, 'Suggest from', optional: true),
      dateField(to, 'Suggest through', optional: true),
    ];
  }

  Widget field(
    TextEditingController controller,
    String label, {
    bool enabled = true,
    int maxLines = 1,
    int? maxLength,
    String? errorText,
  }) => TextField(
    controller: controller,
    maxLength: maxLength,
    maxLengthEnforcement: MaxLengthEnforcement.none,
    maxLines: maxLines,
    enabled: enabled && !widget.busy,
    keyboardType: maxLines > 1 ? TextInputType.multiline : TextInputType.text,
    decoration: InputDecoration(labelText: label, errorText: errorText, border: const OutlineInputBorder()),
  );

  Widget dateField(TextEditingController controller, String label, {bool optional = false, String? errorText}) {
    final value = controller.text.isEmpty ? null : LocalDate.parse(controller.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OrbitListRow(
          headline: label,
          trailing: Text(
            value == null
                ? 'Optional'
                : MaterialLocalizations.of(context).formatMediumDate(DateTime(value.year, value.month, value.day)),
          ),
          onTap: widget.busy
              ? null
              : () async {
                  final chosen = await showOrbitDatePicker(context, value ?? LocalDate.today());
                  if (chosen != null && mounted) setState(() => controller.text = '$chosen');
                },
          actions: [
            if (optional && value != null && !widget.busy)
              OrbitRowAction(label: 'Clear date', onSelected: () => setState(controller.clear)),
          ],
        ),
        if (errorText != null) ValidationMessage(errorText),
      ],
    );
  }

  Future<String?> pickKind(BuildContext context) => showOrbitSheet<String>(
    context,
    title: 'Goal type',
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final choice in Goal.kinds)
          OrbitListRow(
            headline: goalKindLabel(choice),
            supporting: switch (choice) {
              Goal.saving => 'Set money aside for a savings target.',
              Goal.sinking => 'Plan for a cost that repeats.',
              Goal.planned => 'Save for a single purchase.',
              _ => 'Keep money ready for unexpected costs.',
            },
            selected: choice == kind,
            onTap: () => Navigator.pop(sheet, choice),
          ),
      ],
    ),
  );

  Future<String?> pickCurrency(BuildContext context) => showOrbitSheet<String>(
    context,
    title: 'Currency',
    height: OrbitSheetHeight.half,
    builder: (sheet) => ListView(
      children: [
        for (final item in widget.currencies)
          OrbitListRow(
            headline: item.name,
            supporting: item.code,
            selected: item.code == currency,
            onTap: () => Navigator.pop(sheet, item.code),
          ),
      ],
    ),
  );

  Goal _draft(int amount) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return Goal(
      id: id,
      name: name.text.trim(),
      kind: kind,
      currency: currency,
      targetMinor: amount,
      cycle: seed?.cycle ?? 1,
      dueDate: _date(due),
      nextContributionDate: next.text.trim(),
      createdAt: seed?.createdAt ?? now,
      updatedAt: now,
    );
  }

  Contribution? _preview() {
    final amount = GoalEngine.parseAmount(target.text);
    if (amount == null) return null;
    final draft = _draft(amount);
    final snapshot = widget.snapshot;
    final progress = snapshot == null ? null : GoalLinkEngine.progress(snapshot, draft);
    final funded = widget.renew ? (carry ? progress?.reserved ?? 0 : 0) : progress?.funded ?? 0;
    final last = kind == Goal.emergency ? _date(refill) : draft.dueDate;
    return GoalEngine.contribution(
      amount,
      funded < 0 ? 0 : funded,
      LocalDate.parse(draft.nextContributionDate),
      last == null ? null : LocalDate.parse(last),
      LocalDate.today(),
    );
  }

  void _submit() {
    var field = 'amount';
    try {
      final amount = GoalEngine.parseAmount(target.text);
      require(amount != null, 'Enter a positive amount with at most two decimal places.');
      final draft = _draft(amount!);
      field = draft.name.isEmpty ? 'name' : 'dates';
      GoalEngine.validate(draft);
      field = 'options';
      final options = widget.renew ? widget.options : _options();
      if (!widget.renew) GoalsModule.validateOptions(options);
      setState(() {
        error = null;
        errorField = null;
      });
      widget.save(draft, generation, revision, options, carry);
    } catch (e) {
      setState(() {
        error = goalError(e);
        errorField = field;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.currencies.where((item) => item.code == currency).firstOrNull;
    final contribution = _preview();
    final original = seed;
    final snapshot = widget.snapshot;
    return AbsorbPointer(
      absorbing: widget.busy,
      child: Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.renew && original != null && snapshot != null)
            OrbitSection(
              children: [
                OrbitListRow(
                  headline: 'Leftover from cycle ${original.cycle}',
                  trailing: Text(
                    money(
                      GoalEngine.sum(snapshot.allocations.where((a) => a.goalId == id).map((a) => a.amountMinor)),
                      currency,
                    ),
                  ),
                ),
                SwitchListTile(
                  value: carry,
                  onChanged: (value) => setState(() {
                    carry = value;
                    _remember();
                  }),
                  title: const Text('Carry it into the next cycle'),
                ),
              ],
            ),
          OrbitSection(
            children: [
              if (original == null)
                SelectorField<String>(
                  label: 'Type',
                  value: kind,
                  display: goalKindLabel,
                  pick: pickKind,
                  enabled: !widget.busy,
                  onChanged: (value) => setState(() {
                    kind = value;
                    _remember();
                  }),
                )
              else
                OrbitListRow(headline: 'Type', trailing: Text(goalKindLabel(kind))),
              Padding(
                padding: const EdgeInsets.all(16),
                child: field(name, 'Name', enabled: !widget.renew, errorText: errorField == 'name' ? error : null),
              ),
              if (original == null && widget.currencies.length > 1)
                SelectorField<String>(
                  label: 'Currency',
                  value: currency,
                  display: (value) => value,
                  pick: pickCurrency,
                  enabled: !widget.busy,
                  onChanged: (value) => setState(() {
                    currency = value;
                    _remember();
                  }),
                ),
            ],
          ),
          OrbitSection(
            title: 'Target',
            children: [
              MoneyField(
                controller: target,
                label: 'Target amount ($currency)',
                currency: CurrencyOption(currency, c?.symbol ?? '$currency '),
                format:
                    OrbitFormat.maybeOf(context)?.numbers ??
                    OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(currency)),
                error: errorField == 'amount' ? error : null,
                onChanged: (_) => setState(() {}),
              ),
              if (kind == Goal.emergency)
                dateField(refill, 'Refill by', optional: true)
              else
                dateField(due, 'By', optional: true),
              dateField(next, 'Monthly from', errorText: errorField == 'dates' ? error : null),
              if (contribution?.monthly case final monthly?)
                OrbitListRow(headline: 'Suggested monthly', trailing: Text(money(monthly, currency))),
            ],
          ),
          if (!widget.renew)
            OrbitSection(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: field(note, 'Note (optional)', maxLines: 3, maxLength: 500),
                ),
                OrbitListRow(
                  headline: 'Suggest purchases',
                  supporting: categoryIds.isEmpty && tagIds.isEmpty ? 'Off' : 'On',
                  trailing: Icon(suggestionsOpen ? Icons.expand_less : Icons.expand_more),
                  onTap: widget.busy
                      ? null
                      : () => setState(() {
                          suggestionsOpen = !suggestionsOpen;
                          _remember();
                        }),
                ),
                if (suggestionsOpen)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _optionFields()),
                  ),
                if (errorField == 'options' && error != null) ValidationMessage(error!),
              ],
            ),
          if (widget.saveError case final message?) ValidationMessage(message),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OrbitButton.primary(
              label: widget.busy
                  ? 'Saving…'
                  : widget.renew
                  ? (carry ? 'Renew' : 'Renew and release')
                  : 'Save goal',
              onPressed: widget.busy ? null : _submit,
            ),
          ),
        ],
      ),
    );
  }
}

class AllocationForm extends StatefulWidget {
  const AllocationForm({
    super.key,
    required this.goal,
    required this.snapshot,
    required this.token,
    required this.busy,
    required this.amountText,
    required this.save,
  });
  final Goal goal;
  final GoalsSnapshot snapshot;
  final String token;
  final bool busy;
  final Widget Function(String, int, String) amountText;
  final void Function(Map<String, int>, String, int) save;
  @override
  State<AllocationForm> createState() => _AllocationFormState();
}

class _AllocationFormState extends State<AllocationForm> {
  OrbitRouteUiState? saved;
  late String generation;
  late int revision;
  late List<Account> accounts;
  final fields = <String, AmountController>{};
  String? error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final data = saved!.read<Map<String, Object?>>('goal-allocation') ?? const {};
    generation = data['generation'] as String? ?? widget.token;
    revision = data['revision'] as int? ?? widget.goal.revision;
    final original = {
      for (final a in widget.snapshot.allocations.where(
        (a) => a.goalId == widget.goal.id,
      ))
        a.accountId: a.amountMinor,
    };
    accounts = widget.snapshot.accounts
        .where(
          (a) =>
              GoalEngine.eligible(
                a,
                widget.snapshot.groups,
                widget.goal.currency,
              ) ||
              original.containsKey(a.id),
        )
        .toList();
    final values = data['fields'] as Map<String, String>? ?? const {};
    for (final a in accounts) {
      fields[a.id] = AmountController(initialMinor: original[a.id] ?? 0)
        ..setExpression(values[a.id] ?? GoalEngine.input(original[a.id] ?? 0))
        ..addListener(_remember);
    }
    _remember();
  }

  void _remember() => saved!.write('goal-allocation', <String, Object?>{
    'generation': generation,
    'revision': revision,
    'fields': <String, String>{
      for (final e in fields.entries) e.key: e.value.text,
    },
  });

  @override
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _submit() {
    try {
      final values = <String, int>{};
      for (final field in fields.entries) {
        final value = GoalEngine.parseAmount(field.value.text, allowZero: true);
        require(value != null, 'Use non-negative amounts with at most two decimal places.');
        values[field.key] = value!;
      }
      setState(() => error = null);
      widget.save(values, generation, revision);
    } catch (e) {
      setState(() => error = goalError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final progress = GoalLinkEngine.progress(widget.snapshot, goal);
    final numbers =
        OrbitFormat.maybeOf(context)?.numbers ??
        OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(goal.currency));
    return AbsorbPointer(
      absorbing: widget.busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          OrbitSection(
            title: 'Reservations',
            children: [
              widget.amountText('Reserved', progress.reserved, goal.currency),
              widget.amountText('Target', progress.target, goal.currency),
            ],
          ),
          for (final account in accounts)
            OrbitSection(
              title: account.name,
              children: [
                widget.amountText('Free', _funding(account).unreserved, account.currency),
                if (_funding(account).shortfall > 0)
                  widget.amountText('Shortage', _funding(account).shortfall, account.currency),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: MoneyField(
                    controller: fields[account.id]!,
                    label: 'Reserve from ${account.name} (${goal.currency})',
                    currency: CurrencyOption(goal.currency, symbol(goal.currency)),
                    format: numbers,
                  ),
                ),
                const Padding(padding: EdgeInsets.all(16), child: Text('Enter 0 to release')),
                if (!GoalEngine.eligible(account, widget.snapshot.groups, goal.currency))
                  const OrbitListRow(headline: 'This account can only release reservations.'),
              ],
            ),
          if (error != null) ValidationMessage(error!),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OrbitButton.primary(
              label: widget.busy ? 'Saving…' : 'Save reservations',
              onPressed: widget.busy || fields.isEmpty ? null : _submit,
            ),
          ),
        ],
      ),
    );
  }

  Funding _funding(Account account) => GoalEngine.funding(
    widget.snapshot.balances[account.id] ?? 0,
    GoalEngine.sum(
      widget.snapshot.allocations.where((a) => a.accountId == account.id).map((a) => a.amountMinor),
    ),
  );
}
