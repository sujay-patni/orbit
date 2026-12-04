import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_keypad.dart';
import 'package:orbit/core/design_system/inputs/validation_message.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/theme/theme.dart';

/// A labelled amount row. Integer minor units go in and out through [controller].
///
/// With [keypad], a tap opens [AmountKeypad] in a sheet. Otherwise the system number keyboard edits the
/// value in place; focusing a field with a saved value selects all of it, so the first digit replaces it and
/// the first ⌫ clears it (the ORB-009 rule for system-keyboard fields).
class MoneyField extends StatefulWidget {
  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    required this.currency,
    this.error,
    this.keypad = false,
    this.allowNegative = false,
    this.onChanged,
    this.format,
    this.focusNode,
  });

  final AmountController controller;
  final String label;
  final CurrencyOption currency;
  final String? error;
  final bool keypad;
  final bool allowNegative;

  /// The current value in minor units, or null while incomplete.
  final ValueChanged<int?>? onChanged;
  final OrbitNumberFormat? format;
  final FocusNode? focusNode;

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final TextEditingController _text = TextEditingController(text: widget.controller.text);
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncFromController);
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(covariant MoneyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_syncFromController);
      widget.controller.addListener(_syncFromController);
      _syncFromController();
    }
    if (!identical(oldWidget.focusNode, widget.focusNode)) {
      (oldWidget.focusNode ?? _ownFocus)?.removeListener(_focusChanged);
      _focus.addListener(_focusChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFromController);
    _focus.removeListener(_focusChanged);
    _ownFocus?.dispose();
    _text.dispose();
    super.dispose();
  }

  void _syncFromController() {
    if (_text.text != widget.controller.text) {
      _text.value = TextEditingValue(
        text: widget.controller.text,
        selection: TextSelection.collapsed(offset: widget.controller.text.length),
      );
    }
    if (!mounted) return;
    // The keypad re-arms the controller (ORB-009 pristine rule) while its sheet is being built; rebuilding this
    // field in that same build is not allowed, so wait for the frame to finish.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      widget.controller.open();
      // After the tap that focused the field has placed its caret.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focus.hasFocus && widget.controller.pristine) {
          _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
        }
      });
    } else {
      widget.controller.commit();
      widget.onChanged?.call(widget.controller.valueMinor);
    }
  }

  void _typed(String value) {
    widget.controller.edit(value.replaceAll(',', '.'));
    widget.onChanged?.call(widget.controller.valueMinor);
  }

  Future<void> _openKeypad() async {
    await showOrbitSheet<void>(
      context,
      title: widget.label,
      builder: (sheet) => AmountKeypad(
        controller: widget.controller,
        currency: widget.currency,
        title: widget.label,
        allowNegative: widget.allowNegative,
        format: widget.format ?? OrbitFormat.of(context).numbers,
        onDone: () => Navigator.pop(sheet),
      ),
    );
    widget.onChanged?.call(widget.controller.valueMinor);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = widget.format ?? OrbitFormat.of(context).numbers;
    final error = widget.error;
    final amountStyle = OrbitText.amountLarge.copyWith(color: scheme.onSurface);
    final label = Text(widget.label, style: theme.textTheme.bodyLarge, maxLines: 2);

    final Widget value;
    if (widget.keypad) {
      final minor = widget.controller.valueMinor;
      final shown = minor == null ? '' : format.formatMinor(minor);
      value = Semantics(
        button: true,
        label: '${widget.label}, ${shown.isEmpty ? 'empty' : '${widget.currency.code} $shown'}',
        excludeSemantics: true,
        child: InkWell(
          onTap: _openKeypad,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: OrbitDimensions.listRow),
            child: Row(
              children: [
                Expanded(child: label),
                const SizedBox(width: OrbitSpacing.s),
                Flexible(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      shown.isEmpty ? '${widget.currency.symbol} 0' : '${widget.currency.symbol} $shown',
                      maxLines: 1,
                      style: shown.isEmpty ? amountStyle.copyWith(color: scheme.onSurfaceVariant) : amountStyle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      value = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: OrbitDimensions.listRow),
        child: Row(
          children: [
            // TalkBack reads the label once, as the field's name.
            Expanded(child: ExcludeSemantics(child: label)),
            const SizedBox(width: OrbitSpacing.s),
            Flexible(
              flex: 2,
              child: Semantics(
                label: widget.label,
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  onChanged: _typed,
                  textAlign: TextAlign.end,
                  style: amountStyle,
                  keyboardType: TextInputType.numberWithOptions(decimal: true, signed: widget.allowNegative),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(widget.allowNegative ? r'^-?\d*([.,]\d{0,2})?' : r'^\d*([.,]\d{0,2})?'),
                    ),
                  ],
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    prefixText: '${widget.currency.symbol} ',
                    prefixStyle: amountStyle.copyWith(color: scheme.onSurfaceVariant),
                    hintText: '0',
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          value,
          if (error != null) ValidationMessage(error),
        ],
      ),
    );
  }
}
