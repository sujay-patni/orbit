import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/theme/theme.dart';

/// A currency the keypad can switch to.
@immutable
class CurrencyOption {
  const CurrencyOption(this.code, this.symbol);

  final String code;
  final String symbol;
}

/// The shared amount keypad: a view over [AmountController].
///
/// The layout matches the entry form's 0.5 keypad. Each mount calls [AmountController.open], so a saved
/// amount is pristine again: the first digit replaces it and the first ⌫ clears it (ORB-009).
/// The caller owns the controller and reads `valueMinor` after [onDone]; Done normalizes the text.
class AmountKeypad extends StatefulWidget {
  const AmountKeypad({
    super.key,
    required this.controller,
    required this.currency,
    required this.onDone,
    this.currencies = const [],
    this.onCurrency,
    this.onClose,
    this.title = 'Amount',
    this.accent,
    this.allowNegative = true,
    this.calculator = true,
    this.format,
  });

  final AmountController controller;
  final CurrencyOption currency;
  final List<CurrencyOption> currencies;
  final ValueChanged<CurrencyOption>? onCurrency;
  final VoidCallback onDone;
  final VoidCallback? onClose;
  final String title;

  /// The Done key's colour; the theme's primary colour when null.
  final Color? accent;
  final bool allowNegative;
  final bool calculator;

  /// Display format; read from [OrbitFormat] when null.
  final OrbitNumberFormat? format;

  @override
  State<AmountKeypad> createState() => _AmountKeypadState();
}

class _AmountKeypadState extends State<AmountKeypad> {
  bool _calc = false;

  static const _labels = {
    '⌫': 'Delete',
    '±': 'Change sign',
    '−': 'Minus',
    '+': 'Plus',
    '×': 'Times',
    '÷': 'Divide by',
    '=': 'Equals',
    'C': 'Clear',
    '.': 'Decimal point',
    'calc': 'Calculator',
    '00': 'Double zero',
  };

  @override
  void initState() {
    super.initState();
    widget.controller.open();
  }

  @override
  void didUpdateWidget(covariant AmountKeypad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) widget.controller.open();
  }

  void _press(String key) {
    switch (key) {
      case 'Done':
        setState(() => _calc = false);
        widget.controller.commit();
        widget.onDone();
      case 'calc':
        setState(() => _calc = true);
      case '=':
        widget.controller.key('=', calculator: true);
        setState(() => _calc = false);
      default:
        widget.controller.key(!_calc && key == '−' ? '±' : key, calculator: _calc);
    }
  }

  Future<void> _chooseCurrency() async {
    final picked = await showOrbitSheet<CurrencyOption>(
      context,
      title: 'Currency',
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          for (final option in widget.currencies)
            ListTile(
              minTileHeight: OrbitDimensions.listRow,
              title: Text('${option.symbol}  ${option.code}'),
              selected: option.code == widget.currency.code,
              trailing: option.code == widget.currency.code ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, option),
            ),
        ],
      ),
    );
    if (picked != null) widget.onCurrency?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final format = widget.format ?? OrbitFormat.of(context).numbers;
    final rows = _calc
        ? const [
            ['7', '8', '9', '÷'],
            ['4', '5', '6', '×'],
            ['1', '2', '3', '−'],
            ['0', '.', '=', '+'],
            ['C', '⌫', 'Done'],
          ]
        : [
            const ['1', '2', '3', '⌫'],
            const ['4', '5', '6', '−'],
            ['7', '8', '9', if (widget.calculator) 'calc'],
            const ['00', '0', '.', 'Done'],
          ];
    final switchable = widget.onCurrency != null && widget.currencies.length > 1;
    return Material(
      color: scheme.surfaceContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OrbitSheetHeader(
            title: widget.title,
            onClose: widget.onClose,
            actions: [
              if (switchable)
                IconButton(tooltip: 'Currencies', icon: const Icon(Icons.language), onPressed: _chooseCurrency),
            ],
          ),
          if (switchable) _CurrencyStrip(widget: widget),
          ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) => _AmountDisplay(
              controller: widget.controller,
              symbol: widget.currency.symbol,
              code: widget.currency.code,
              format: format,
            ),
          ),
          for (final row in rows)
            Row(
              children: [
                for (final key in row)
                  _Key(
                    label: key,
                    semanticLabel: key == '−' && !_calc ? _labels['±']! : _labels[key] ?? key,
                    accent: widget.accent ?? scheme.primary,
                    height: _calc && row.length == 3 ? OrbitDimensions.touchTarget : OrbitDimensions.keypadKey,
                    onPressed: key == '−' && !_calc && !widget.allowNegative ? null : () => _press(key),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _CurrencyStrip extends StatelessWidget {
  const _CurrencyStrip({required this.widget});

  final AmountKeypad widget;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: SizedBox(
        height: OrbitDimensions.touchTarget,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final option in widget.currencies)
              Semantics(
                button: true,
                selected: option.code == widget.currency.code,
                label: option.code,
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => widget.onCurrency!(option),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: OrbitDimensions.touchTarget + OrbitSpacing.xs),
                    padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.s),
                    color: option.code == widget.currency.code ? scheme.primaryContainer : null,
                    alignment: Alignment.center,
                    child: Text(
                      option.symbol,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: option.code == widget.currency.code ? scheme.onPrimaryContainer : scheme.onSurface,
                      ),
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

/// The expression, grouped for display, and its result while it contains an operator.
class _AmountDisplay extends StatelessWidget {
  const _AmountDisplay({required this.controller, required this.symbol, required this.code, required this.format});

  final AmountController controller;
  final String symbol;
  final String code;
  final OrbitNumberFormat format;

  static final _operator = RegExp(r'[0-9.][+−×÷]');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = controller.text;
    final shown = text.isEmpty ? '0' : format.formatExpression(text);
    final value = controller.valueMinor;
    final hasOperator = _operator.hasMatch(text);
    final pristine = controller.pristine;
    final figure = OrbitText.amountLarge.copyWith(color: text.isEmpty ? scheme.onSurfaceVariant : scheme.onSurface);
    return Semantics(
      container: true,
      liveRegion: true,
      label: '$code $shown${hasOperator && value != null ? ', equals ${format.formatMinor(value)}' : ''}',
      hint: pristine ? 'The next key replaces this amount' : null,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              children: [
                Text(symbol, style: figure.copyWith(color: scheme.onSurfaceVariant)),
                const SizedBox(width: OrbitSpacing.s),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: DecoratedBox(
                        key: const ValueKey('amount-display'),
                        decoration: BoxDecoration(
                          color: pristine ? scheme.primaryContainer : null,
                          borderRadius: const BorderRadius.all(Radius.circular(OrbitSpacing.xs)),
                        ),
                        child: Text(
                          shown,
                          maxLines: 1,
                          style: pristine ? figure.copyWith(color: scheme.onPrimaryContainer) : figure,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (hasOperator)
              Text(
                value == null ? '' : '= ${format.formatMinor(value)}',
                style: OrbitText.amount.copyWith(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    required this.semanticLabel,
    required this.accent,
    required this.height,
    required this.onPressed,
  });

  final String label;
  final String semanticLabel;
  final Color accent;
  final double height;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = label == 'Done';
    final onAccent = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark ? Colors.white : Colors.black;
    final foreground = onPressed == null
        ? scheme.onSurface.withValues(alpha: 0.38)
        : (done ? onAccent : scheme.onSurface);
    return Expanded(
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant, width: 0.25)),
        child: Material(
          color: done ? accent : scheme.surfaceContainer,
          child: InkWell(
            onTap: onPressed,
            child: Semantics(
              button: true,
              enabled: onPressed != null,
              label: semanticLabel,
              excludeSemantics: true,
              child: SizedBox(
                height: height,
                child: Center(
                  child: switch (label) {
                    '⌫' => Icon(Icons.backspace_outlined, color: foreground),
                    'calc' => Icon(Icons.calculate_outlined, color: foreground),
                    _ => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        style: OrbitText.keypad.copyWith(
                          color: foreground,
                          fontWeight: done ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
