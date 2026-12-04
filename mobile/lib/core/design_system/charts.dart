import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

// Charts. Hidden amounts hide the whole chart: geometry, axes and values.

class ChartScale {
  const ChartScale(this.min, this.max, this.step);
  final double min, max, step;

  /// Normalized top/bottom measured from the zero baseline.
  (double, double) barRange(int value) {
    final zero = max / (max - min);
    final point = (max - value) / (max - min);
    return (math.min(zero, point), math.max(zero, point));
  }
}

ChartScale chartScale(List<int> values) {
  final low = math.min(0.0, values.isEmpty ? 0.0 : values.reduce(math.min).toDouble());
  final high = math.max(0.0, values.isEmpty ? 0.0 : values.reduce(math.max).toDouble());
  final raw = math.max(high - low, 1.0) / 3;
  final unit = math.pow(10, (math.log(raw) / math.ln10).floorToDouble()).toDouble();
  final step = [1.0, 2.0, 2.5, 5.0, 10.0].firstWhere((m) => m * unit >= raw) * unit;
  final min = (low / step).floorToDouble() * step;
  return ChartScale(min, math.max((high / step).ceilToDouble() * step, min + step), step);
}

/// Shares of positive totals; refunds (negative) get 0.
List<double> chartShares(List<int> values) {
  final total = values.fold<double>(0, (s, v) => s + math.max(0, v));
  return [for (final v in values) total > 0 && v > 0 ? v / total : 0.0];
}

/// Axis label: 1.5k, 2m, 300 (one decimal, ".0" dropped).
String axisLabel(double minor) {
  final units = minor / 100;
  final divisor = units.abs() >= 1000000 ? 1000000 : (units.abs() >= 1000 ? 1000 : 1);
  final suffix = divisor == 1000000 ? 'm' : (divisor == 1000 ? 'k' : '');
  var s = (units / divisor).toStringAsFixed(1);
  if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
  if (s == '-0') s = '0';
  return '$s$suffix';
}

class PrivateFinancialChart extends StatelessWidget {
  const PrivateFinancialChart({super.key, required this.child, this.height});
  final Widget child;
  final double? height;
  @override
  Widget build(BuildContext context) => AmountPrivacy.of(context).hidden
      ? SizedBox(
          height: height ?? 120,
          child: Center(
            child: Text('Amounts hidden', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        )
      : child;
}

String _value(int v, String currency, bool compact) =>
    compact ? moneyShort(v, currency) : money(v, currency).replaceAll(symbol(currency), '');
double _valueSize(int v, String currency) => money(v, currency).length > 10 ? 7 : 9;

/// Chart ink for the active theme (F1 §15 D22): painters get colours from here, not dark-only constants.
@immutable
class _Ink {
  _Ink.of(BuildContext context)
    : line = Theme.of(context).colorScheme.outlineVariant,
      label = Theme.of(context).colorScheme.onSurfaceVariant,
      text = Theme.of(context).colorScheme.onSurface,
      background = Theme.of(context).colorScheme.surface,
      empty = Theme.of(context).colorScheme.surfaceContainerHigh,
      income = OrbitTokens.of(context).income,
      expense = OrbitTokens.of(context).expense;

  final Color line, label, text, background, empty, income, expense;

  @override
  bool operator ==(Object other) =>
      other is _Ink &&
      other.line == line &&
      other.label == label &&
      other.text == text &&
      other.background == background &&
      other.empty == empty &&
      other.income == income &&
      other.expense == expense;

  @override
  int get hashCode => Object.hash(line, label, text, background, empty, income, expense);
}

class _Grid {
  static void paint(Canvas canvas, Size size, ChartScale scale, _Ink ink) {
    final count = ((scale.max - scale.min) / scale.step).round();
    final grid = Paint()
      ..color = ink.line
      ..strokeWidth = 1;
    for (var i = 0; i <= count; i++) {
      final y = size.height * i / count;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      final tp = TextPainter(
        text: TextSpan(
          text: axisLabel(scale.max - scale.step * i),
          style: TextStyle(fontSize: 10, color: ink.label),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(-4 - tp.width, y - tp.height / 2));
    }
  }
}

/// Line chart with a dot per point, labels and values underneath.
class LineChart extends StatelessWidget {
  const LineChart({
    super.key,
    required this.points,
    required this.color,
    this.showValues = true,
    this.plotHeight = 140,
    this.compactValues = true,
    this.labelGap = 0,
    this.currency = 'INR',
    this.hollow,
  });
  final List<(String, int)> points;
  final Color color;
  final bool showValues, compactValues;
  final double plotHeight, labelGap;
  final String currency;
  final int? hollow;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    final scale = chartScale([for (final p in points) p.$2]);
    return PrivateFinancialChart(
      height: plotHeight,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 44, top: 6, bottom: 13),
            child: SizedBox(
              height: plotHeight - 19,
              width: double.infinity,
              child: CustomPaint(
                painter: _LinePainter(
                  points,
                  color,
                  scale,
                  hollow,
                  MediaQuery.devicePixelRatioOf(context),
                  _Ink.of(context),
                ),
              ),
            ),
          ),
          SizedBox(height: labelGap),
          Padding(
            padding: const EdgeInsets.only(left: 44),
            child: Row(
              children: [
                for (final (l, v) in points)
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          l,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            height: (showValues ? 13 : 26) / 10,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (showValues)
                          Text(
                            _value(v, currency, compactValues),
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: _valueSize(v, currency), height: 13 / 9),
                          ),
                      ],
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

class _LinePainter extends CustomPainter {
  _LinePainter(this.points, this.color, this.scale, this.hollow, this.dpr, this.ink);
  final double dpr;
  final _Ink ink;
  final List<(String, int)> points;
  final Color color;
  final ChartScale scale;
  final int? hollow;
  @override
  void paint(Canvas canvas, Size size) {
    _Grid.paint(canvas, size, scale, ink);
    final w = size.width / points.length;
    Offset pt(int i) =>
        Offset(w * i + w / 2, size.height - size.height * ((points[i].$2 - scale.min) / (scale.max - scale.min)));
    final line = Paint()
      ..color = color
      ..strokeWidth = 4 / dpr;
    for (var i = 1; i < points.length; i++) {
      canvas.drawLine(pt(i - 1), pt(i), line);
    }
    final dot = Paint()..color = color;
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(pt(i), 7 / dpr, dot);
    }
    // The budget chart marks the shown month with a hollow dot.
    final h = hollow;
    if (h != null && h >= 0 && h < points.length) {
      canvas.drawCircle(pt(h), 7 / dpr, Paint()..color = ink.background);
      canvas.drawCircle(
        pt(h),
        7 / dpr,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 / dpr,
      );
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.points != points || old.color != color || old.hollow != hollow || old.ink != ink;
}

/// Paired bars per period: income and expense.
class IncomeExpenseBars extends StatelessWidget {
  const IncomeExpenseBars({
    super.key,
    required this.points,
    this.plotHeight = 150,
    this.compactValues = true,
    this.labelGap = 0,
    this.currency = 'INR',
  });
  final List<(String, int, int)> points;
  final double plotHeight, labelGap;
  final bool compactValues;
  final String currency;
  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    final scale = chartScale([
      for (final p in points) ...[p.$2, p.$3],
    ]);
    Widget value(int v, Color c) => Text(
      _value(v, currency, compactValues),
      maxLines: 1,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: _valueSize(v, currency), height: 13 / 9, color: c),
    );
    return PrivateFinancialChart(
      height: plotHeight,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 44, top: 6, bottom: 13),
            child: SizedBox(
              height: plotHeight - 19,
              width: double.infinity,
              child: CustomPaint(
                painter: _BarsPainter(points, scale, MediaQuery.devicePixelRatioOf(context), _Ink.of(context)),
              ),
            ),
          ),
          SizedBox(height: labelGap),
          Padding(
            padding: const EdgeInsets.only(left: 44),
            child: Row(
              children: [
                for (final (l, i, e) in points)
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          l,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            height: 13 / 10,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        value(i, OrbitTokens.of(context).income),
                        value(e, OrbitTokens.of(context).expense),
                      ],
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

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.points, this.scale, this.dpr, this.ink);
  final double dpr;
  final _Ink ink;
  final List<(String, int, int)> points;
  final ChartScale scale;
  @override
  void paint(Canvas canvas, Size size) {
    _Grid.paint(canvas, size, scale, ink);
    final w = size.width / points.length;
    for (final (i, (_, inc, exp)) in points.indexed) {
      final bw = w * 0.28;
      final (it, ib) = scale.barRange(inc);
      final (et, eb) = scale.barRange(exp);
      canvas.drawRect(
        Rect.fromLTWH(i * w + w * 0.18, size.height * it, bw, size.height * (ib - it)),
        Paint()..color = ink.income,
      );
      canvas.drawRect(
        Rect.fromLTWH(i * w + w * 0.18 + bw + 4 / dpr, size.height * et, bw, size.height * (eb - et)),
        Paint()..color = ink.expense,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.points != points || old.ink != ink;
}

/// Pie chart with outside labels (name and %).
class LabelledPie extends StatelessWidget {
  const LabelledPie({super.key, required this.slices, this.height = 240});
  final List<(String, int, Color)> slices;
  final double height;
  @override
  Widget build(BuildContext context) {
    final shares = chartShares([for (final s in slices) s.$2]);
    // Canvas text is invisible to screen readers; describe every slice.
    final description = slices.isEmpty
        ? 'No data for this period'
        : [for (final (i, s) in slices.indexed) '${s.$1} ${(shares[i] * 100).toStringAsFixed(1)} percent'].join(', ');
    return PrivateFinancialChart(
      height: height,
      child: Semantics(
        label: description,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _PiePainter(slices, shares, MediaQuery.devicePixelRatioOf(context), _Ink.of(context)),
          ),
        ),
      ),
    );
  }
}

class _PieLabel {
  _PieLabel(this.name, this.pct, this.color, this.anchor, this.right, this.y);
  final String name, pct;
  final Color color;
  final Offset anchor;
  final bool right;
  double y;
}

class _PiePainter extends CustomPainter {
  _PiePainter(this.slices, this.shares, this.dpr, this.ink);
  final double dpr;
  final _Ink ink;
  final List<(String, int, Color)> slices;
  final List<double> shares;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * 0.30;
    final c = Offset(size.width / 2, size.height / 2);
    if (slices.isEmpty) {
      canvas.drawCircle(c, r, Paint()..color = ink.empty);
      return;
    }
    const line = 12.0, edge = 4.0;
    final labels = <_PieLabel>[];
    var start = -90.0;
    final rect = Rect.fromCircle(center: c, radius: r);
    for (final (i, (name, _, col)) in slices.indexed) {
      final sweep = shares[i] * 360;
      if (sweep > 0) {
        canvas.drawArc(rect, start * math.pi / 180, sweep * math.pi / 180, true, Paint()..color = col);
        canvas.drawArc(
          rect,
          start * math.pi / 180,
          sweep * math.pi / 180,
          true,
          Paint()
            ..color = ink.background
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 / dpr,
        );
      }
      if (sweep >= 6 || sweep == 0) {
        final mid = (start + sweep / 2) * math.pi / 180;
        labels.add(
          _PieLabel(
            name,
            '${(shares[i] * 100).toStringAsFixed(1)} %',
            col,
            Offset(c.dx + r * math.cos(mid), c.dy + r * math.sin(mid)),
            math.cos(mid) >= 0,
            c.dy + r * 1.25 * math.sin(mid),
          ),
        );
      }
      start += sweep;
    }
    // Two lines per label: push neighbours on the same side apart, then keep the stack inside the canvas.
    const step = line * 2 + 2;
    for (final side in [true, false]) {
      final group = labels.where((l) => l.right == side).toList()..sort((a, b) => a.y.compareTo(b.y));
      for (var i = 1; i < group.length; i++) {
        group[i].y = math.max(group[i].y, group[i - 1].y + step);
      }
      final overflow = (group.isEmpty ? 0.0 : group.last.y) + line - size.height;
      if (overflow > 0) {
        for (final l in group) {
          l.y -= overflow;
        }
      }
      for (var i = 0; i < group.length; i++) {
        group[i].y = math.max(group[i].y, line + i * step);
      }
    }
    final elbowX = r * 1.25;
    for (final l in labels) {
      final bend = Offset(l.right ? c.dx + elbowX : c.dx - elbowX, l.y - line / 3);
      canvas.drawLine(
        l.anchor,
        bend,
        Paint()
          ..color = l.color
          ..strokeWidth = 2 / dpr,
      );
      final x = bend.dx + (l.right ? 8 / dpr : -8 / dpr);
      final room = math.max(0.0, (l.right ? size.width - x : x) - edge);
      for (final (k, text) in [l.name, l.pct].indexed) {
        final tp = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(fontSize: 10, color: ink.text),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: room);
        tp.paint(canvas, Offset(l.right ? x : x - tp.width, l.y - line + k * line));
      }
    }
  }

  @override
  bool shouldRepaint(_PiePainter old) => old.slices != slices || old.ink != ink;
}
