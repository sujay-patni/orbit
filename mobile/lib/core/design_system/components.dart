import 'package:flutter/material.dart' hide Flow;
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

// Shared screen components used across features.

/// A labelled read-only field and its options menu.
class Picker<T> extends StatelessWidget {
  const Picker({super.key, required this.label, required this.shown, required this.options, required this.onPick});
  final String label, shown;
  final List<(T, String)> options;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final option in options) MenuItemButton(onPressed: () => onPick(option.$1), child: Text(option.$2)),
    ],
    builder: (context, controller, child) {
      void toggle() => controller.isOpen ? controller.close() : controller.open();
      return TextFormField(
        key: ValueKey(shown),
        initialValue: shown,
        readOnly: true,
        showCursor: false,
        onTap: toggle,
        onFieldSubmitted: (_) => toggle(),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(tooltip: 'Choose $label', onPressed: toggle, icon: const Icon(Icons.arrow_drop_down)),
        ),
      );
    },
  );
}

/// Dark-theme colour of a transaction type. New code uses [typeColorOf]; the remaining callers move in
/// F9's sweep (F1 §15 D22).
Color typeColor(String type) => switch (type) {
  TxType.income => MoneyColors.income,
  TxType.expense => MoneyColors.expense,
  _ => MoneyColors.transfer,
};

/// The colour of a transaction type in the active theme.
Color typeColorOf(BuildContext context, String type) {
  final tokens = OrbitTokens.of(context);
  return switch (type) {
    TxType.income => tokens.income,
    TxType.expense => tokens.expense,
    _ => tokens.transfer,
  };
}

/// Balance colours in the active theme: positive income colour, negative expense colour, zero plain.
Color balanceColor(BuildContext context, int v) =>
    OrbitTokens.of(context).balance(v, Theme.of(context).colorScheme.onSurface);

/// "1 transaction", "2 transactions".
String countOf(int count, String one, [String? other]) => '$count ${count == 1 ? one : (other ?? '${one}s')}';

const _dow = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _two(int v) => v.toString().padLeft(2, '0');

/// java "h:mm a" (en): 9:07 AM.
String timeLabel(DateTime d) => '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${_two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';

/// One line that never wraps mid-word or mid-number. Renders at [fontSize]; only when it does not fit
/// (large fonts, narrow columns) it shrinks in 0.5 steps, no further than [minFontSize].
class FitText extends StatelessWidget {
  const FitText(
    this.text, {
    super.key,
    this.color,
    this.fontSize = 14,
    this.minFontSize = 9,
    this.textAlign = TextAlign.start,
    this.fontWeight,
  });
  final String text;
  final Color? color;
  final double fontSize, minFontSize;
  final TextAlign textAlign;
  final FontWeight? fontWeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final scaler = MediaQuery.textScalerOf(context);
      var size = fontSize;
      final floor = minFontSize < fontSize ? minFontSize : fontSize;
      TextStyle style(double s) =>
          TextStyle(color: color ?? Theme.of(context).colorScheme.onSurface, fontSize: s, fontWeight: fontWeight);
      if (c.hasBoundedWidth) {
        while (size > floor) {
          final p = TextPainter(
            text: TextSpan(text: text, style: style(size)),
            maxLines: 1,
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          if (p.width <= c.maxWidth) break;
          size -= 0.5;
        }
      }
      return Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        textAlign: textAlign,
        style: style(size),
      );
    },
  );
}

/// Previous / label / next.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key, required this.label, required this.onPrev, required this.onNext, this.onTitle});
  final String label;
  final VoidCallback onPrev, onNext;
  final VoidCallback? onTitle;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      OrbitIconButton(icon: Icons.chevron_left, description: 'Previous', onClick: onPrev, iconSize: 18),
      Flexible(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTitle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(fontSize: 16, height: 22 / 16),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      OrbitIconButton(icon: Icons.chevron_right, description: 'Next', onClick: onNext, iconSize: 18),
    ],
  );
}

/// Swipe left/right to move to the next/previous period.
/// F9 L7: the page follows the finger; past the threshold (or on a fling) the period changes and the new one slides in
/// from the side the finger came from, otherwise the page springs back. With "Remove animations" it does not move:
/// the period changes on release, as before.
class SwipePeriod extends StatefulWidget {
  const SwipePeriod({
    super.key,
    required this.enabled,
    required this.onPrev,
    required this.onNext,
    required this.child,
  });
  final bool enabled;
  final VoidCallback onPrev, onNext;
  final Widget child;

  /// Distance (physical pixels, unchanged from 0.4) that changes the period on release.
  static const commitPhysicalPx = 160.0;

  /// A fling at least this fast (logical px/s) changes the period after a shorter drag.
  static const flingVelocity = 700.0;

  /// Swipe settle and spring-back duration.
  static const settle = Duration(milliseconds: 220);
  @override
  State<SwipePeriod> createState() => _SwipePeriodState();
}

class _SwipePeriodState extends State<SwipePeriod> with SingleTickerProviderStateMixin {
  late final _dx = AnimationController.unbounded(vsync: this);
  double _total = 0; // logical px of this drag, also tracked when the page does not move

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void dispose() {
    _dx.dispose();
    super.dispose();
  }

  void _end(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final physical = _total * MediaQuery.devicePixelRatioOf(context);
    final flung = v.abs() >= SwipePeriod.flingVelocity && v.sign == _total.sign && _total.abs() >= 16;
    final dir = physical > SwipePeriod.commitPhysicalPx || (flung && v > 0)
        ? 1
        : physical < -SwipePeriod.commitPhysicalPx || (flung && v < 0)
        ? -1
        : 0;
    if (dir != 0) dir > 0 ? widget.onPrev() : widget.onNext();
    if (_still) {
      _dx.value = 0;
      return;
    }
    if (dir != 0) {
      // The new period enters from the side the finger moved away from, keeping the motion's direction.
      final width = context.size?.width ?? 360;
      _dx.value = _dx.value - dir * width;
    }
    _dx.animateTo(0, duration: SwipePeriod.settle, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => !widget.enabled
      ? widget.child
      : GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) {
            _total = 0;
            _dx.stop();
          },
          onHorizontalDragUpdate: (d) {
            _total += d.delta.dx;
            if (!_still) _dx.value += d.delta.dx;
          },
          onHorizontalDragEnd: _end,
          onHorizontalDragCancel: () {
            if (!_still) _dx.animateTo(0, duration: SwipePeriod.settle, curve: Curves.easeOutCubic);
          },
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _dx,
              // Always the same tree, so the list keeps its scroll position and state while it moves.
              builder: (context, child) => Transform.translate(offset: Offset(_dx.value, 0), child: child),
              child: widget.child,
            ),
          ),
        );
}

/// Income · Expenses · Total strip. Amounts in minor units of the main currency.
class SummaryStrip extends StatelessWidget {
  const SummaryStrip({
    super.key,
    required this.income,
    required this.expense,
    this.carryOver = 0,
    this.currency = 'INR',
  });
  final int income, expense, carryOver;
  final String currency;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    final privacy = AmountPrivacy.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 47),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant, width: 1)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SummaryCell(label: 'Income', value: money(income, currency), color: tokens.income),
              ),
              Expanded(
                child: SummaryCell(label: 'Expenses', value: money(expense, currency), color: tokens.expense),
              ),
              Expanded(
                child: SummaryCell(
                  label: 'Total',
                  value: money(income - expense + carryOver, currency),
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          if (carryOver != 0)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 16),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Includes carry-over ${privacy.show(money(carryOver, currency))}',
                  style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SummaryCell extends StatelessWidget {
  const SummaryCell({super.key, required this.label, required this.value, required this.color, this.valueGap = 0});
  final String label, value;
  final Color color;
  final double valueGap;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FitText(
          label,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 12,
          textAlign: TextAlign.center,
        ),
      ),
      if (valueGap > 0) SizedBox(height: valueGap),
      // Amounts never split across lines; they shrink to fit only at large font scales.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FitText(AmountPrivacy.of(context).show(value), color: color, fontSize: 14, textAlign: TextAlign.center),
      ),
    ],
  );
}

/// "28 [Wed] 10.2026 ……… ₹income ₹expense", a slightly raised band per day.
class DayHeader extends StatelessWidget {
  const DayHeader({
    super.key,
    required this.day,
    required this.income,
    required this.expense,
    this.onMemo,
    this.currency = 'INR',
    this.onClick,
  });
  final LocalDate day;
  final int income, expense;
  final VoidCallback? onMemo, onClick;
  final String currency;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    final privacy = AmountPrivacy.of(context);
    final dow = day.dayOfWeek;
    // Weekends keep the accent used in Calendar.
    final badge = dow == DateTime.saturday ? tokens.income : (dow == DateTime.sunday ? tokens.expense : null);
    final amountWidth = onMemo == null ? 92.0 : 72.0;
    return Material(
      color: scheme.surfaceContainerLow,
      child: Column(
        children: [
          InkWell(
            onTap: onClick,
            child: Container(
              constraints: BoxConstraints(
                minHeight: onClick == null && onMemo == null ? 35 : OrbitDimensions.touchTarget,
              ),
              padding: EdgeInsets.only(left: 15, right: onMemo == null ? 15 : 5),
              child: Row(
                children: [
                  // The date group shrinks to fit (large text at 360dp) instead of overflowing the fixed amount columns.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${day.day}',
                            style: const TextStyle(fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: badge ?? scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(2),
                            ),
                            child: Text(
                              _dow[dow - 1],
                              style: TextStyle(
                                fontSize: 11,
                                height: 16 / 11,
                                color: badge != null ? scheme.onPrimary : scheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${_two(day.month)}.${day.year}',
                              style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: amountWidth,
                    child: FitText(
                      privacy.show(money(income, currency)),
                      color: tokens.income,
                      fontSize: 12,
                      minFontSize: 7,
                      textAlign: TextAlign.end,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: amountWidth,
                    child: FitText(
                      privacy.show(money(expense, currency)),
                      color: tokens.expense,
                      fontSize: 12,
                      minFontSize: 7,
                      textAlign: TextAlign.end,
                    ),
                  ),
                  if (onMemo != null) ...[
                    const SizedBox(width: 10),
                    SizedBox(
                      width: OrbitDimensions.touchTarget,
                      height: OrbitDimensions.touchTarget,
                      child: InkWell(
                        onTap: onMemo,
                        child: const Icon(Icons.add, size: 20, semanticLabel: 'Add note'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: scheme.outlineVariant),
        ],
      ),
    );
  }
}

/// One transaction line: left = category (subcategory below) or
/// "Transfer"/"Modified Bal."; middle = note with the account below (or the account alone; transfers
/// "From → To"); right = amount with an optional running balance below.
class TxRow extends StatelessWidget {
  const TxRow({
    super.key,
    required this.t,
    required this.s,
    required this.onClick,
    this.onLongClick,
    this.selected = false,
    this.runningBalance,
    this.balanceCurrency,
    this.amountOverride,
    this.showTime = false,
  });
  final Tx t;
  final LedgerView s;
  final VoidCallback onClick;
  final VoidCallback? onLongClick;
  final bool selected, showTime;
  final int? runningBalance, amountOverride;
  final String? balanceCurrency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    final privacy = AmountPrivacy.of(context);
    final cat = s.categoryById[t.categoryId];
    final parent = cat?.parentId == null ? null : s.categoryById[cat!.parentId];
    final acct = s.accountById[t.accountId]?.name ?? '';
    final schedule = t.recurringId == null ? null : s.recurring.where((r) => r.id == t.recurringId).firstOrNull;
    final repeatLabel = schedule == null ? '' : ' (${Frequency.label(schedule.frequency)})';
    final accountLine =
        (t.type == TxType.transfer ? '$acct → ${s.accountById[t.toAccountId]?.name ?? ''}' : acct) + repeatLabel;
    final leftTop = t.type == TxType.transfer
        ? 'Transfer'
        : (cat == null ? LedgerView.modifiedBal : (parent != null ? parent.name : cat.name));
    final split = t.splitPart != null ? ' (${t.splitPart}/${t.splitTotal})' : '';
    final noteBlank = t.note.trim().isEmpty;
    final sub = <String>[
      if (!noteBlank) accountLine,
      if (showTime) timeLabel(DateTime.fromMillisecondsSinceEpoch(t.date)),
      if (s.settings.showDescription && t.description.trim().isNotEmpty) t.description,
      for (final id in t.tags.split(','))
        if (s.tagById[id] != null) '#${s.tagById[id]!.name}',
    ];
    final code = balanceCurrency ?? s.accountById[t.accountId]?.currency ?? s.mainCurrency;
    final amt = amountOverride ?? t.amount;
    // Show a foreign-currency entry in its own currency only (e.g. "$23.60").
    final original = t.type != TxType.transfer && t.currency != null && t.originalAmount != null
        ? money((t.originalAmount!.abs() * 100).round() * (t.amount < 0 ? -1 : 1), t.currency!)
        : null;
    final labelAmount = original ?? (t.type == TxType.transfer ? moneyAbs(amt, code) : money(t.amount, code));
    final amountColor = amountOverride != null && t.type == TxType.transfer
        ? (amt == 0
              ? scheme.onSurface
              : amt > 0
              ? tokens.income
              : tokens.expense)
        : switch (t.type) {
            TxType.income => tokens.income,
            TxType.expense => tokens.expense,
            _ => tokens.transfer,
          };
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        child: InkWell(
          onTap: onClick,
          onLongPress: onLongClick,
          child: Container(
            constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        leftTop,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      if (parent != null && t.type != TxType.transfer)
                        Text(
                          cat!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 3, right: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Grey the account line when it stands alone (no note above it).
                        Text(
                          (noteBlank ? accountLine : t.note) + split,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: noteBlank ? 13 : 14,
                            height: noteBlank ? 18 / 13 : 19 / 14,
                            color: noteBlank ? scheme.onSurfaceVariant : scheme.onSurface,
                          ),
                        ),
                        if (sub.isNotEmpty) ...[
                          SizedBox(height: t.type == TxType.transfer ? 4 : 3),
                          Text(
                            sub.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: t.type == TxType.transfer ? 12 : 11,
                              height: t.type == TxType.transfer ? 16 / 12 : 14 / 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FitText(
                        privacy.show(labelAmount),
                        color: amountColor,
                        minFontSize: 12,
                        textAlign: TextAlign.end,
                      ),
                      if (original == null && t.currency != null && t.originalAmount != null)
                        Text(
                          privacy.show('${symbol(t.currency!)}${t.originalAmount!.toStringAsFixed(2)}'),
                          style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      if (runningBalance != null)
                        Text(
                          '(${privacy.show(money(runningBalance!, balanceCurrency ?? code))})',
                          style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Recurring entries still to come this month, at the top of the Daily list.
class UpcomingRow extends StatelessWidget {
  const UpcomingRow({super.key, required this.u, required this.s, required this.onClick});
  final Upcoming u;
  final LedgerView s;
  final VoidCallback onClick;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = u.r;
    final d = DateTime.fromMillisecondsSinceEpoch(u.date);
    final code = r.currency ?? s.accountById[r.accountId]?.currency ?? s.mainCurrency;
    final sign = r.type == TxType.income ? r.amount : -r.amount;
    return InkWell(
      onTap: onClick,
      child: Container(
        constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            SizedBox(
              width: 80,
              child: Text('Repeat', style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant)),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 6, right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.note.trim().isEmpty ? s.categoryLabel(r.categoryId) : r.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, height: 16 / 12),
                    ),
                    Text(
                      '${_two(d.day)}/${_two(d.month)}',
                      style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              AmountPrivacy.of(context).show(money(sign, code)),
              style: OrbitText.row.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: SizedBox(
      width: double.infinity,
      child: Text(text, style: OrbitText.row.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ),
  );
}

// ---- Repeat summary ----

class RepeatItem {
  const RepeatItem(this.name, this.date, this.type, this.amount, this.currency);
  final String name;
  final LocalDate date;
  final String type;
  final int amount;
  final String currency;
}

/// The single Repeat row above the daily list. [totals] are signed income-minus-expense per currency in
/// first-seen order; currencies are never added together and transfers are not counted.
class RepeatSummary {
  const RepeatSummary(this.names, this.dates, this.totals);
  final List<String> names;
  final List<LocalDate> dates;
  final List<(String, int)> totals;
}

RepeatSummary? repeatSummary(List<RepeatItem> items) {
  if (items.isEmpty) return null;
  final sorted = [...items];
  // Stable sort by date.
  final indexed = sorted.indexed.toList()
    ..sort((a, b) {
      final c = a.$2.date.compareTo(b.$2.date);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  final ordered = [for (final e in indexed) e.$2];
  final totals = <String, int>{};
  for (final i in ordered) {
    if (i.type == TxType.income) totals[i.currency] = (totals[i.currency] ?? 0) + i.amount;
    if (i.type == TxType.expense) totals[i.currency] = (totals[i.currency] ?? 0) - i.amount;
  }
  return RepeatSummary(
    {for (final i in ordered) i.name}.toList(),
    {for (final i in ordered) i.date}.toList(),
    [for (final e in totals.entries) (e.key, e.value)],
  );
}

class RepeatSummaryRow extends StatelessWidget {
  const RepeatSummaryRow({super.key, required this.summary, required this.onClick});
  final RepeatSummary summary;
  final VoidCallback onClick;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final privacy = AmountPrivacy.of(context);
    return InkWell(
      onTap: onClick,
      child: Container(
        constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 80,
              child: Text('Repeat', style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant)),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 6, right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.names.join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, height: 16 / 12),
                    ),
                    Text(
                      summary.dates.map((d) => '${d.day}/${d.month}').join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (code, total) in summary.totals)
                  Text(
                    privacy.show(money(total, code)),
                    style: OrbitText.row.copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Controls ----

/// One accessible toggle; do not also toggle from its parent row.
class OrbitSwitch extends StatelessWidget {
  const OrbitSwitch({super.key, required this.checked, required this.onChange, this.enabled = true});
  final bool checked, enabled;
  final ValueChanged<bool> onChange;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: OrbitDimensions.touchTarget, minHeight: OrbitDimensions.touchTarget),
    child: Switch(value: checked, onChanged: enabled ? onChange : null),
  );
}

/// Compact icon artwork inside a full 48dp accessible target.
class OrbitIconButton extends StatelessWidget {
  const OrbitIconButton({
    super.key,
    required this.icon,
    required this.description,
    required this.onClick,
    this.tint,
    this.enabled = true,
    this.iconSize = 20,
  });
  final IconData icon;
  final String description;
  final VoidCallback onClick;
  final Color? tint;
  final bool enabled;
  final double iconSize;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: description,
    enabled: enabled,
    child: InkWell(
      onTap: enabled ? onClick : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: OrbitDimensions.touchTarget,
          minHeight: OrbitDimensions.touchTarget,
        ),
        child: Center(
          child: Icon(
            icon,
            size: iconSize,
            color: enabled ? (tint ?? Theme.of(context).colorScheme.onSurface) : Theme.of(context).disabledColor,
          ),
        ),
      ),
    ),
  );
}

/// Labels on one line (shrinking only at large fonts); every tab keeps a 48dp minimum target.
class OrbitTabStrip extends StatelessWidget {
  const OrbitTabStrip({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    this.weights,
    this.labelHeight = 37,
  });
  final List<String> labels;
  final int selected;
  final List<int>? weights;
  final double labelHeight;
  final ValueChanged<int> onSelect;

  static const _underlineWidth = 28.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // LayoutBuilder-backed FitText cannot participate in intrinsic measurement. Measure the
    // label line instead, then give every tab a shared height (including large system fonts).
    final line = TextPainter(
      text: TextSpan(text: 'Mg', style: DefaultTextStyle.of(context).style.copyWith(fontSize: 14)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final textHeight = line.height.ceilToDouble() + 12;
    line.dispose();
    // 46 + the 2 dp underline keeps every tab at least 48 dp tall.
    final minimum = labelHeight > 46 ? labelHeight : 46.0;
    final height = textHeight > minimum ? textHeight : minimum;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant, width: 1)),
      ),
      child: SizedBox(
        height: height + 2,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, l) in labels.indexed)
              Expanded(
                flex: weights?[i] ?? 1,
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  child: InkWell(
                    onTap: () => onSelect(i),
                    child: Column(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                            alignment: Alignment.center,
                            child: FitText(
                              l,
                              color: i == selected ? scheme.onSurface : scheme.onSurfaceVariant,
                              fontSize: 14,
                              minFontSize: 8,
                              fontWeight: i == selected ? FontWeight.w600 : FontWeight.w400,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        // Text tabs (DESIGN-OVERHAUL §2.3): a short rounded underline marks the selected tab.
                        Container(
                          width: _underlineWidth,
                          height: 2,
                          decoration: BoxDecoration(
                            color: i == selected ? scheme.primary : Colors.transparent,
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Compact list row used by category/group editors: selection, title/preview, pencil, order handle.
class ManagementRow extends StatelessWidget {
  const ManagementRow({
    super.key,
    required this.title,
    this.subtitle,
    this.checked = false,
    this.onCheck,
    this.leading,
    required this.onOpen,
    this.onEdit,
    required this.onMove,
  });
  final String title;
  final String? subtitle;
  final bool checked;
  final VoidCallback? onCheck;
  final Widget? leading;
  final VoidCallback onOpen;

  /// The pencil; none when null (F9 A).
  final VoidCallback? onEdit;
  final ValueChanged<int> onMove;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 60,
            child: InkWell(
              onTap: onCheck,
              child: Center(
                child: leading ?? SizedBox(width: 20, height: 20, child: Checkbox(value: checked, onChanged: null)),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, height: 19 / 14),
                    ),
                    if (subtitle != null && subtitle!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 16 / 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (onEdit != null)
            SizedBox(
              width: 50,
              child: InkWell(
                onTap: onEdit,
                child: Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  semanticLabel: 'Edit $title',
                ),
              ),
            ),
          ReorderHandle(onMove: onMove),
        ],
      ),
    ),
  );
}

/// Move handle: tap for Move up / Move down, or long-press and drag one step per 46 dp.
class ReorderHandle extends StatefulWidget {
  const ReorderHandle({super.key, required this.onMove});
  final ValueChanged<int> onMove;
  @override
  State<ReorderHandle> createState() => _ReorderHandleState();
}

class _ReorderHandleState extends State<ReorderHandle> {
  double _distance = 0;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 50,
    child: PopupMenuButton<int>(
      tooltip: 'Reorder',
      onSelected: widget.onMove,
      itemBuilder: (_) => const [
        PopupMenuItem(value: -1, child: Text('Move up')),
        PopupMenuItem(value: 1, child: Text('Move down')),
      ],
      child: GestureDetector(
        onLongPressStart: (_) => _distance = 0,
        onLongPressMoveUpdate: (d) {
          // One step per 46dp of drag.
          final dy = d.offsetFromOrigin.dy - _distance;
          if (dy.abs() >= 46) {
            widget.onMove(dy > 0 ? 1 : -1);
            _distance += dy > 0 ? 46 : -46;
          }
        },
        child: Center(child: Icon(Icons.drag_handle, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
    ),
  );
}

/// Name-entry dialog: focused input, equal flat CANCEL / OK buttons (OK disabled while blank).
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  TextInputType? keyboardType,
  bool Function(String)? accept,
}) => showDialog<String>(
  context: context,
  builder: (context) => _NameDialog(title: title, initial: initial, keyboardType: keyboardType, accept: accept),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.initial, this.keyboardType, this.accept});
  final String title, initial;
  final TextInputType? keyboardType;
  final bool Function(String)? accept;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.initial);
  void _submit() {
    final value = _text.text.trim();
    if (value.isNotEmpty && (widget.accept?.call(value) ?? true)) Navigator.pop(context, value);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _text.text.trim().isNotEmpty;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 17),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(23, 23, 23, 27),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title, style: const TextStyle(fontSize: 16, height: 22 / 16)),
                const SizedBox(height: 15),
                TextField(
                  controller: _text,
                  autofocus: true,
                  keyboardType: widget.keyboardType,
                  style: const TextStyle(fontSize: 16, height: 22 / 16),
                  cursorColor: Theme.of(context).colorScheme.primary,
                  decoration: InputDecoration(
                    isDense: true,
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: ok ? (_) => _submit() : null,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          SizedBox(
            height: 55,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => Navigator.pop(context),
                    child: const Center(child: Text('CANCEL')),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: InkWell(
                    onTap: ok ? _submit : null,
                    child: Center(
                      child: Text(
                        'OK',
                        style: TextStyle(
                          color: ok ? Theme.of(context).colorScheme.primary : OrbitTokens.of(context).disabledContent,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Are you sure you want to delete?" with Cancel / Delete (red). Returns true to delete.
Future<bool> confirmDelete(BuildContext context, {String message = 'Are you sure you want to delete?'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width * 0.1),
        backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 100),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              alignment: Alignment.center,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 19 / 14),
              ),
            ),
            SizedBox(
              height: 55,
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(context, false),
                      child: const Center(child: Text('Cancel')),
                    ),
                  ),
                  const SizedBox(height: 20, child: VerticalDivider(width: 1)),
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(context, true),
                      child: Center(
                        child: Text('Delete', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ) ??
    false;

// ---- Date and time pickers ----

Future<LocalDate?> showOrbitDatePicker(BuildContext context, LocalDate initial) async {
  final d = await showDatePicker(
    context: context,
    initialDate: DateTime(initial.year, initial.month, initial.day),
    firstDate: DateTime(1900),
    lastDate: DateTime(2200),
  );
  return d == null ? null : LocalDate(d.year, d.month, d.day);
}

Future<TimeOfDay?> showOrbitTimePicker(BuildContext context, TimeOfDay initial) => showTimePicker(
  context: context,
  initialTime: initial,
  builder: (context, child) =>
      MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false), child: child!),
);

/// Numeric amount keyboard formatter: digits, one decimal point, up to two decimals.
final amountInputFormatter = FilteringTextInputFormatter.allow(RegExp(r'^-?\d*([.,]\d{0,2})?'));
