import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart' show OrbitTopBar;
import 'package:orbit/shared/ledger/domain/models.dart' show Frequency;

/// The entry form's repeat chooser: Nothing (new entries) or a frequency.
class EntryRepeatPage extends StatelessWidget {
  const EntryRepeatPage({
    super.key,
    required this.selected,
    required this.allowNothing,
    required this.onPick,
    required this.onBack,
  });

  final String? selected;
  final bool allowNothing;
  final ValueChanged<String?> onPick;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      OrbitTopBar(title: 'Repeat', back: true, onBack: onBack),
      Expanded(
        child: ListView(
          children: [
            if (allowNothing) OrbitListRow(headline: 'Nothing', selected: selected == null, onTap: () => onPick(null)),
            for (final (code, label) in Frequency.all)
              OrbitListRow(headline: label, selected: selected == code, onTap: () => onPick(code)),
          ],
        ),
      ),
    ],
  );
}
