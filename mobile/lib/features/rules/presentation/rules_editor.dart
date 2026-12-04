import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/capture/capture.dart' show CaptureProviders;
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';

class RuleEditorOptions {
  RuleEditorOptions(LedgerView s)
    : targets = RuleTargets(
        accounts: {
          for (final a in s.accounts) a.id: RuleAccount(a.currency, available: !a.deleted && !a.hidden),
        },
        categories: {
          for (final c in s.categories) c.id: RuleCategory(c.type, available: !c.archived && !c.isSystem),
        },
        tags: {for (final t in s.tags) t.id},
      ),
      accountNames = {for (final a in s.accounts) a.id: a.name},
      categoryNames = {for (final c in s.categories) c.id: c.name},
      tagNames = {for (final t in s.tags) t.id: t.name},
      currencies = sortedStable(
        s.currencies,
        (a, b) => (b.main ? 1 : 0).compareTo(a.main ? 1 : 0),
      ).map((c) => c.code).toList();
  final RuleTargets targets;
  final Map<String, String> accountNames, categoryNames, tagNames;
  final List<String> currencies;
  final sources = {
    'manual': 'Manual entry',
    RuleEvaluator.captureSource: 'Automatic capture (any app)',
    for (final p in CaptureProviders.active) '${RuleEvaluator.captureSource}:${p.id}': 'Capture: ${p.label}',
  };
}

int? ruleAmount(String text) {
  try {
    return ExactDecimal.parse(text.trim()).movePointRight(2).setScale(0, Rounding.unnecessary).toIntExact();
  } catch (_) {
    return null;
  }
}

String _decimal(int? value) =>
    value == null ? '' : ExactDecimal.of(BigInt.from(value), 2).stripTrailingZeros().toPlainString();
String ruleError(Object error) => switch (error) {
  final StateError e => e.message,
  final FormatException e => e.message,
  _ => '$error',
};

/// A nullable choice uses menu callbacks directly, preserving an explicit None selection.
class RuleChoice extends StatelessWidget {
  const RuleChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.choices,
    required this.choose,
    this.enabled = true,
  });
  final String label;
  final String? selected;
  final List<(String?, String)> choices;
  final bool enabled;
  final ValueChanged<String?> choose;
  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final option in choices)
        MenuItemButton(
          onPressed: () => choose(option.$1),
          child: Text(option.$2),
        ),
    ],
    builder: (_, controller, _) => OutlinedButton(
      onPressed: !enabled ? null : () => controller.isOpen ? controller.close() : controller.open(),
      child: Text(
        '$label: ${choices.where((c) => c.$1 == selected).firstOrNull?.$2 ?? 'Unavailable — choose again'}',
      ),
    ),
  );
}

/// A page-owned transient dialog is discarded with its generation-scoped page.
class RuleDialogOverlay extends StatelessWidget {
  const RuleDialogOverlay({
    super.key,
    required this.child,
    required this.dialog,
    required this.dismiss,
    required this.busy,
  });
  final Widget child, dialog;
  final VoidCallback dismiss;
  final bool busy;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      Positioned.fill(
        child: Stack(
          children: [
            ModalBarrier(
              color: Colors.black54,
              dismissible: !busy,
              onDismiss: dismiss,
            ),
            Center(child: SafeArea(child: dialog)),
          ],
        ),
      ),
    ],
  );
}

class RuleEditor extends StatefulWidget {
  const RuleEditor({
    super.key,
    required this.original,
    required this.all,
    required this.options,
    required this.busy,
    required this.canSave,
    required this.error,
    required this.cancel,
    required this.save,
  });
  final CategorisationRule original;
  final List<CategorisationRule> all;
  final RuleEditorOptions options;
  final bool busy, canSave;
  final String? error;
  final VoidCallback cancel;
  final ValueChanged<CategorisationRule> save;
  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  late final name = TextEditingController(text: widget.original.name),
      text = TextEditingController(text: widget.original.conditions.text),
      minimum = TextEditingController(
        text: _decimal(widget.original.conditions.amount?.minimum),
      ),
      maximum = TextEditingController(
        text: _decimal(widget.original.conditions.amount?.maximum),
      );
  final sample = TextEditingController(), sampleAmount = TextEditingController();
  late String type = widget.original.conditions.type,
      currency = widget.original.conditions.amount?.currency ?? widget.options.currencies.firstOrNull ?? '',
      sampleCurrency = widget.options.currencies.firstOrNull ?? '';
  late RuleTextField field = widget.original.conditions.textField;
  late String? source = widget.original.conditions.source,
      matchingAccount = widget.original.conditions.accountId,
      category = widget.original.actions.categoryId,
      account = widget.original.actions.accountId;
  late Set<String> tags = {...widget.original.actions.tagIds};
  String? sampleAccount, sampleSource;
  bool discard = false;
  List<TextEditingController> get controllers => [
    name,
    text,
    minimum,
    maximum,
    sample,
    sampleAmount,
  ];
  @override
  void initState() {
    super.initState();
    for (final c in controllers) {
      c.addListener(_changed);
    }
  }

  void _changed() => setState(() {});
  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void requestCancel() {
    if (!widget.busy) setState(() => discard = !discard);
  }

  CategorisationRule candidate() {
    final low = minimum.text.trim().isEmpty ? null : ruleAmount(minimum.text);
    final high = maximum.text.trim().isEmpty ? null : ruleAmount(maximum.text);
    require(
      minimum.text.trim().isEmpty || low != null,
      'Enter a valid minimum with up to two decimals.',
    );
    require(
      maximum.text.trim().isEmpty || high != null,
      'Enter a valid maximum with up to two decimals.',
    );
    final value = widget.original.copyWith(
      name: name.text.trim(),
      conditions: RuleConditions(
        type: type,
        text: text.text.trim(),
        textField: field,
        accountId: matchingAccount,
        source: source,
        amount: low == null && high == null ? null : RuleAmountRange(currency: currency, minimum: low, maximum: high),
      ),
      actions: RuleActions(
        categoryId: category,
        accountId: account,
        tagIds: tags,
      ),
    );
    RuleValidation.validate(value);
    return value;
  }

  Widget input(
    TextEditingController controller,
    String label, {
    String? hint,
    bool sampleField = false,
  }) => TextField(
    controller: controller,
    enabled: sampleField || !widget.busy,
    decoration: InputDecoration(
      labelText: label,
      helperText: hint,
      helperMaxLines: 3,
      border: const OutlineInputBorder(),
    ),
  );
  Widget choice(
    String label,
    String? value,
    List<(String?, String)> choices,
    ValueChanged<String?> change, {
    bool sampleField = false,
  }) => Align(
    alignment: Alignment.centerLeft,
    child: RuleChoice(
      label: label,
      selected: value,
      choices: choices,
      enabled: sampleField || !widget.busy,
      choose: (v) => setState(() => change(v)),
    ),
  );

  String actions(RuleActions a) => [
    if (a.categoryId != null) 'Category: ${widget.options.categoryNames[a.categoryId] ?? 'Unavailable'}',
    if (a.accountId != null) 'Account: ${widget.options.accountNames[a.accountId] ?? 'Unavailable'}',
    if (a.tagIds.isNotEmpty) 'Tags: ${a.tagIds.map((id) => widget.options.tagNames[id] ?? 'Unavailable').join(', ')}',
  ].join('. ');

  @override
  Widget build(BuildContext context) {
    CategorisationRule? value;
    String? validation;
    try {
      value = candidate();
    } catch (e) {
      validation = ruleError(e);
    }
    final o = widget.options;
    String? result;
    if (sampleAmount.text.trim().isNotEmpty && ruleAmount(sampleAmount.text) == null) {
      result = 'Enter a valid sample amount.';
    } else if (value != null && sample.text.trim().isNotEmpty) {
      final evaluated = RuleEvaluator.evaluate(
        [...widget.all.where((r) => r.id != value!.id), value],
        RuleInput(
          type: type,
          note: sample.text,
          merchant: field == RuleTextField.merchant ? sample.text : null,
          source: sampleSource,
          accountId: sampleAccount,
          amount: ruleAmount(sampleAmount.text),
          currency: sampleCurrency,
        ),
        o.targets,
      );
      result = switch (evaluated) {
        RuleNoMatch() => 'No rule matches.',
        final RuleNeedsReview e => '${e.ruleName}: ${e.issues.join(' ')}',
        final RuleSuggested e => 'From rule: ${e.suggestion.ruleName}. ${actions(e.suggestion.actions)}',
      };
    }
    final content = <Widget>[
      input(name, 'Rule name'),
      Text(
        'When all of these match',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      choice(
        'Transaction type',
        type,
        const [('expense', 'Expense'), ('income', 'Income')],
        (v) {
          type = v!;
          category = null;
        },
      ),
      choice('Look in', field.code, const [
        ('NOTE_OR_DESCRIPTION', 'Note or description'),
        ('MERCHANT', 'Merchant (when available)'),
      ], (v) => field = RuleTextField.fromCode(v!)),
      input(text, 'Contains text', hint: 'Ignores letter case'),
      choice('From account', matchingAccount, [
        (null, 'Any account'),
        for (final e in o.accountNames.entries.where(
          (e) => o.targets.accounts[e.key]?.available == true,
        ))
          (e.key, e.value),
      ], (v) => matchingAccount = v),
      choice('Source', source, [
        (null, 'Any source'),
        ...o.sources.entries.map((e) => (e.key, e.value)),
      ], (v) => source = v),
      choice('Amount currency', currency, [
        for (final c in o.currencies) (c, c),
      ], (v) => currency = v!),
      input(minimum, 'Minimum amount (optional)'),
      input(
        maximum,
        'Maximum amount (optional)',
        hint: "Inclusive limits on the amount's magnitude, including refunds",
      ),
      Text('Suggest', style: Theme.of(context).textTheme.titleMedium),
      choice('Category', category, [
        (null, 'No category suggestion'),
        for (final e in o.categoryNames.entries.where(
          (e) => o.targets.categories[e.key]?.available == true && o.targets.categories[e.key]?.type == type,
        ))
          (e.key, e.value),
      ], (v) => category = v),
      choice('Account', account, [
        (null, 'No account suggestion'),
        for (final e in o.accountNames.entries.where(
          (e) => o.targets.accounts[e.key]?.available == true,
        ))
          (e.key, e.value),
      ], (v) => account = v),
      for (final e in o.tagNames.entries)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(e.value),
          value: tags.contains(e.key),
          onChanged: widget.busy
              ? null
              : (chosen) => setState(() {
                  if (chosen == true) {
                    tags.add(e.key);
                  } else {
                    tags.remove(e.key);
                  }
                }),
        ),
      if (tags.any((id) => !o.tagNames.containsKey(id))) ...[
        Text(
          'Some selected tags are unavailable.',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        TextButton(
          onPressed: widget.busy
              ? null
              : () => setState(
                  () => tags = tags.intersection(o.tagNames.keys.toSet()),
                ),
          child: const Text('Remove unavailable tags'),
        ),
      ],
      if (validation != null)
        Text(
          validation,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (widget.error != null)
        Text(
          widget.error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      const Divider(),
      Text(
        'Try without saving',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const Text(
        'Uses this edit in its current position among enabled rules. No transaction is created.',
      ),
      input(sample, 'Sample note or merchant', sampleField: true),
      input(sampleAmount, 'Sample amount (optional)', sampleField: true),
      choice(
        'Sample currency',
        sampleCurrency,
        [for (final c in o.currencies) (c, c)],
        (v) => sampleCurrency = v!,
        sampleField: true,
      ),
      choice(
        'Sample account',
        sampleAccount,
        [
          (null, 'No account selected'),
          ...o.accountNames.entries.map((e) => (e.key, e.value)),
        ],
        (v) => sampleAccount = v,
        sampleField: true,
      ),
      choice(
        'Sample source',
        sampleSource,
        [
          (null, 'No source'),
          ...o.sources.entries.map((e) => (e.key, e.value)),
        ],
        (v) => sampleSource = v,
        sampleField: true,
      ),
      if (result != null) Text(result),
    ];
    final page = PageFrame(
      route: 'rules',
      onBack: requestCancel,
      child: Column(
        children: [
          OrbitTopBar(
            title: '${widget.original.name.trim().isEmpty ? 'Create' : 'Edit'} rule',
            back: true,
            onBack: requestCancel,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: content.expand((w) => [w, const SizedBox(height: 12)]).toList(),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: widget.busy ? null : requestCancel,
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: !widget.canSave || value == null ? null : () => widget.save(value!),
                    child: Text(widget.busy ? 'Saving…' : 'Save rule'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return !discard
        ? page
        : RuleDialogOverlay(
            busy: widget.busy,
            dismiss: requestCancel,
            dialog: AlertDialog(
              title: const Text('Discard rule edits?'),
              content: const Text('Your unsaved edits will be lost.'),
              actions: [
                TextButton(
                  onPressed: widget.busy ? null : requestCancel,
                  child: const Text('Keep editing'),
                ),
                TextButton(
                  onPressed: widget.busy ? null : widget.cancel,
                  child: const Text('Discard'),
                ),
              ],
            ),
            child: page,
          );
  }
}
