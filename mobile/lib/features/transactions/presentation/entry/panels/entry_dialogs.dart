// F3: the entry form's small dialogs, moved from the 0.5 screen and panels file.
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

/// Toggle existing tags or add a tag that saves immediately.
Future<Set<String>?> showTagPicker(BuildContext context, LedgerStore store, Set<String> selected) =>
    showOrbitDialog<Set<String>>(
      context,
      builder: (_) => _TagPicker(store: store, selected: selected),
    );

class _TagPicker extends StatefulWidget {
  const _TagPicker({required this.store, required this.selected});
  final LedgerStore store;
  final Set<String> selected;
  @override
  State<_TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<_TagPicker> {
  late Set<String> _picked = {...widget.selected};
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final tags = widget.store.state.tags;
    final tag = Tag(
      id: const Uuid().v4(),
      name: name,
      sortOrder: (tags.isEmpty ? 0 : tags.map((t) => t.sortOrder).reduce((a, b) => a > b ? a : b)) + 1,
    );
    await widget.store.saveTag(tag);
    if (!mounted) return;
    setState(() {
      _picked = {..._picked, tag.id};
      _name.clear();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => AlertDialog(
      title: const Text('Tags'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final t in widget.store.state.tags)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('#${t.name}'),
                value: _picked.contains(t.id),
                onChanged: (on) =>
                    setState(() => _picked = on ?? false ? {..._picked, t.id} : ({..._picked}..remove(t.id))),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    maxLines: 1,
                    decoration: const InputDecoration(labelText: 'New tag'),
                  ),
                ),
                TextButton(onPressed: _add, child: const Text('Add')),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, _picked), child: const Text('OK')),
      ],
    ),
  );
}

/// Copy only on confirmation. Returns the keep-date choice.
Future<bool?> showCopyDateDialog(BuildContext context) =>
    showOrbitDialog<bool>(context, builder: (_) => const _CopyDateDialog());

class _CopyDateDialog extends StatefulWidget {
  const _CopyDateDialog();
  @override
  State<_CopyDateDialog> createState() => _CopyDateDialogState();
}

class _CopyDateDialogState extends State<_CopyDateDialog> {
  bool _keepDate = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Copy'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (v, label) in const [(false, "Copy with today's date"), (true, 'Copy with date of entry')])
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: OrbitDimensions.touchTarget,
            selected: _keepDate == v,
            title: Text(label),
            trailing: _keepDate == v ? const Icon(Icons.check) : null,
            onTap: () => setState(() => _keepDate = v),
          ),
      ],
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(context, _keepDate), child: const Text('OK'))],
  );
}

/// Repeat, or (for income and expense) monthly instalments.
Future<String?> showRepeatChoice(BuildContext context, {required bool installments}) => showOrbitPickerSheet<String>(
  context,
  builder: (context, select, close) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OrbitSheetHeader(title: 'Repeat or instalments', onClose: close),
      OrbitListRow(
        headline: 'Repeat',
        supporting: 'Save this entry again on a schedule',
        onTap: () => select('repeat'),
      ),
      if (installments)
        OrbitListRow(
          headline: 'Installment',
          supporting: 'Split the amount into equal monthly parts',
          onTap: () => select('inst'),
        ),
    ],
  ),
);

/// Monthly instalments: two or more months; None clears the plan. Completes with `(months,)` or null.
Future<(int?,)?> showInstallmentDialog(BuildContext context, int? initial) => showOrbitDialog<(int?,)>(
  context,
  builder: (_) => _InstallmentDialog(initial: initial),
);

class _InstallmentDialog extends StatefulWidget {
  const _InstallmentDialog({required this.initial});
  final int? initial;
  @override
  State<_InstallmentDialog> createState() => _InstallmentDialogState();
}

class _InstallmentDialogState extends State<_InstallmentDialog> {
  late final _months = TextEditingController(text: widget.initial?.toString() ?? '');

  @override
  void dispose() {
    _months.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Installment'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('The amount is split into equal monthly parts.'),
          TextField(
            controller: _months,
            maxLength: 2,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Months'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, (null,)), child: const Text('None')),
      TextButton(
        onPressed: () {
          final n = int.tryParse(_months.text.replaceAll(RegExp(r'\D'), ''));
          Navigator.pop(context, (n != null && n > 1 ? n : null,));
        },
        child: const Text('Save'),
      ),
    ],
  );
}
