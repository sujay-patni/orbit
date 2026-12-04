// F3 PLAN §14: the entry form in the 0.5 style — outlined Income · Expense · Transfer boxes, the
// Date row, then Account · Category · Amount (transfer: From · To · Amount + Fees), Note, tags and Description.
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/features/transactions/presentation/entry/entry_controller.dart';
import 'package:orbit/features/transactions/presentation/entry/form/amount_rows.dart';
import 'package:orbit/features/transactions/presentation/entry/form/entry_field_row.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Frequency, Tag, TxType;

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _two(int n) => n.toString().padLeft(2, '0');
String entryDateLabel(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year} (${_weekdays[d.weekday - 1]})';
String entryTimeLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${_two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// The 0.5 side padding of the form.
const entryFormPadding = 15.0;

/// The widgets each panel anchors to; the panel host scrolls one only when the panel would cover it.
class EntryRowKeys {
  final rows = {for (final p in EntryPanel.values) p: GlobalKey()};
  final note = GlobalKey(), description = GlobalKey();
}

/// A one-line value; long names end in "…" instead of making the row taller (F-9).
class _ValueText extends StatelessWidget {
  const _ValueText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
}

/// The 0.5 type boxes: outlined, 32 dp tall, Income · Expense · Transfer; each takes taps across 48 dp (F-8).
class EntryTypeTabs extends StatelessWidget {
  const EntryTypeTabs({super.key, required this.c});

  final EntryController c;

  static const _box = 32.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = c.d.type;
    return Row(
      key: const ValueKey('entry-type'),
      children: [
        for (final (type, label) in const [
          (TxType.income, 'Income'),
          (TxType.expense, 'Expense'),
          (TxType.transfer, 'Transfer'),
        ]) ...[
          if (type != TxType.income) const SizedBox(width: OrbitSpacing.s),
          Expanded(
            child: Semantics(
              selected: selected == type,
              button: true,
              enabled: !c.categoryLocked || type == selected,
              child: InkWell(
                key: ValueKey('entry-type-$type'),
                onTap: c.categoryLocked ? null : () => c.chooseType(type),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
                  child: Center(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: _box),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        // F9 L4: outlined, no grey fill.
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: selected == type ? entryTypeColor(context, type) : scheme.outline),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.xs),
                          child: Text(
                            label,
                            maxLines: 1,
                            style: OrbitText.row.copyWith(
                              fontWeight: FontWeight.w500,
                              color: selected == type ? entryTypeColor(context, type) : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Date, the accounts, the category, the amount and the fees.
class EntryMainBlock extends StatelessWidget {
  const EntryMainBlock({
    super.key,
    required this.c,
    required this.keys,
    required this.format,
    required this.accent,
    required this.onPickDate,
    required this.onPickTime,
    required this.onRepeat,
  });

  final EntryController c;
  final EntryRowKeys keys;
  final OrbitNumberFormat format;
  final Color accent;
  final VoidCallback onPickDate, onPickTime, onRepeat;

  Widget _account(EntryPanel panel, String label, String? id, String? error, {Widget? trailing}) {
    final name = c.s.accountById[id]?.name ?? '';
    return KeyedSubtree(
      key: keys.rows[panel],
      child: EntryFieldRow(
        label: label,
        value: _ValueText(name),
        semanticValue: name.isEmpty ? 'Not chosen' : name,
        active: c.panel == panel,
        accent: accent,
        error: error,
        trailing: trailing,
        onTap: () => c.openPanel(panel),
      ),
    );
  }

  Widget _dateRow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = c.d;
    final when = DateTime.fromMillisecondsSinceEpoch(d.whenMs);
    final repeats = d.repeat != null || d.installments != null;
    final repeatLabel = d.repeat != null
        ? Frequency.label(d.repeat!)
        : d.installments != null
        ? '${d.installments} months'
        : null;
    Widget tapText(String text, VoidCallback onTap, String semantic) => Semantics(
      button: true,
      label: semantic,
      value: text,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(text, maxLines: 1, style: OrbitText.row.copyWith(color: scheme.onSurface)),
            ),
          ),
        ),
      ),
    );
    return Padding(
      key: const ValueKey('entry-date'),
      padding: const EdgeInsetsDirectional.only(start: 2),
      child: Row(
        children: [
          SizedBox(
            width: EntryFieldRow.labelColumn(context),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text('Date', maxLines: 1, style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant)),
            ),
          ),
          const SizedBox(width: 10),
          // F-10: date and time are both 14 sp (0.5 had the date at 12 sp).
          Expanded(flex: 3, child: tapText(entryDateLabel(when), onPickDate, 'Date')),
          Expanded(flex: 2, child: tapText(entryTimeLabel(when), onPickTime, 'Time')),
          if (c.existing == null)
            Semantics(
              button: true,
              label: 'Repeat or installment',
              value: repeatLabel ?? 'None',
              excludeSemantics: true,
              child: InkWell(
                onTap: onRepeat,
                child: SizedBox(
                  width: OrbitDimensions.touchTarget,
                  height: OrbitDimensions.touchTarget,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.repeat, size: 20, color: repeats ? accent : scheme.onSurfaceVariant),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          repeatLabel ?? 'Rep/Inst.',
                          maxLines: 1,
                          style: OrbitText.scaled(OrbitText.caption, 10 / 12).copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = c.d, errors = c.fieldErrors;
    final rule = c.rulesActive ? c.rules.state.explanation : null;
    final categoryName = d.categoryId == null ? '' : c.s.categoryLabel(d.categoryId);
    final foreign = d.currency != null && d.currency != c.accountCurrency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _dateRow(context),
        if (c.isTransfer) ...[
          _account(
            EntryPanel.account,
            'From',
            d.accountId,
            errors[EntryField.account],
            trailing: IconButton(
              tooltip: 'Swap accounts',
              iconSize: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              icon: const Icon(Icons.swap_vert),
              onPressed: c.swapAccounts,
            ),
          ),
          _account(EntryPanel.toAccount, 'To', d.toAccountId, errors[EntryField.toAccount]),
        ] else ...[
          _account(EntryPanel.account, 'Account', d.accountId, errors[EntryField.account]),
          KeyedSubtree(
            key: keys.rows[EntryPanel.category],
            child: EntryFieldRow(
              label: 'Category',
              value: _ValueText(categoryName),
              semanticValue: categoryName.isEmpty ? 'Not chosen' : categoryName,
              active: c.panel == EntryPanel.category,
              accent: accent,
              error: errors[EntryField.category],
              onTap: c.categoryLocked ? null : () => c.openPanel(EntryPanel.category),
              supporting: c.categoryLocked
                  ? const Text('Managed by Orbit')
                  : rule == null
                  ? null
                  : Row(
                      children: [
                        Expanded(child: Text(rule)),
                        if (c.rules.state.filled.isNotEmpty)
                          TextButton(
                            onPressed: c.dismissRule,
                            child: const Text('Dismiss', style: OrbitText.caption),
                          ),
                      ],
                    ),
            ),
          ),
        ],
        KeyedSubtree(
          key: keys.rows[EntryPanel.amount],
          child: EntryAmountRow(c: c, format: format, accent: accent, error: errors[EntryField.amount]),
        ),
        if (c.feesAllowed && d.feeExpr != null)
          KeyedSubtree(
            key: keys.rows[EntryPanel.fee],
            child: EntryFeeRow(c: c, format: format, accent: accent, error: errors[EntryField.fee]),
          ),
        if (foreign) EntryExchangeLine(c: c, format: format),
      ],
    );
  }
}

/// Note (with suggestions), tags and Description.
class EntryDetailsBlock extends StatelessWidget {
  const EntryDetailsBlock({
    super.key,
    required this.c,
    required this.keys,
    required this.noteFocus,
    required this.descriptionFocus,
    required this.accent,
    required this.onTags,
  });

  final EntryController c;
  final EntryRowKeys keys;
  final FocusNode noteFocus, descriptionFocus;
  final Color accent;
  final VoidCallback onTags;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tags = c.d.tags.split(',').map((id) => c.s.tagById[id]).whereType<Tag>();
    final text = OrbitText.row.copyWith(color: scheme.onSurface);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // F-2: the Note row is as tall as the rows above it; F-6: the whole row, label included, focuses it.
        KeyedSubtree(
          key: keys.note,
          child: EntryFieldRow(
            label: 'Note',
            onTap: noteFocus.requestFocus,
            active: noteFocus.hasFocus,
            accent: accent,
            value: TextField(
              controller: c.noteText,
              focusNode: noteFocus,
              maxLines: 1,
              style: text,
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: OrbitSpacing.m),
                // The field itself is a 48 dp target, like the row around it.
                constraints: BoxConstraints(minHeight: OrbitDimensions.touchTarget),
                semanticCounterText: 'Note',
              ),
            ),
          ),
        ),
        for (final suggestion in c.noteSuggestions)
          InkWell(
            onTap: () => c.pickSuggestion(suggestion),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: EntryFieldRow.valueStart(context), end: OrbitSpacing.s),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    suggestion,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OrbitText.row.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: OrbitSpacing.l),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final t in tags)
              InputChip(
                label: Text('#${t.name}'),
                deleteButtonTooltipMessage: 'Remove tag',
                onDeleted: () => c.removeTag(t.id),
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 15),
              label: const Text('Tag', style: OrbitText.row),
              onPressed: onTags,
            ),
          ],
        ),
        // F-6: a tap anywhere on the Description line focuses it.
        KeyedSubtree(
          key: keys.description,
          child: InkWell(
            // The text field inside carries the label and focus action for TalkBack.
            excludeFromSemantics: true,
            onTap: descriptionFocus.requestFocus,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextField(
                  controller: c.descriptionText,
                  focusNode: descriptionFocus,
                  style: text,
                  decoration: InputDecoration(
                    hintText: 'Description',
                    semanticCounterText: 'Description',
                    hintStyle: OrbitText.row.copyWith(color: scheme.onSurfaceVariant),
                    border: InputBorder.none,
                  ),
                ),
              ),
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: descriptionFocus.hasFocus ? accent : scheme.outlineVariant),
      ],
    );
  }
}
