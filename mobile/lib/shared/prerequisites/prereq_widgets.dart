import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';

/// The facts for the screen at [context]: the ledger and module choices; features add what they know.
PrereqFacts prereqFactsOf(
  BuildContext context, {
  Set<String> platformAssetKinds = const {},
  bool hasHolding = false,
  bool hasPerson = false,
}) => PrereqFacts(
  ledger: LedgerScope.of(context).state,
  modules: ModuleScope.of(context),
  platformAssetKinds: platformAssetKinds,
  hasHolding: hasHolding,
  hasPerson: hasPerson,
);

/// Opens [p]'s creator. Resolves to the new item's id when the creator returns one (creators pop with
/// it: `Navigator.push<String>`), else null; the caller selects it.
Future<String?> openPrereq(BuildContext context, Prereq p) => OrbitShell.of(context).nav.push<String>(p.createRoute);

/// F1 `PickerEmpty` for a field whose list is empty: "You need … first" + Create. [onCreated] gets the
/// id the creator returned, so the field can select it.
PickerEmpty prereqPickerEmpty(BuildContext context, Need need, {ValueChanged<String>? onCreated}) {
  final p = PrereqRules.forField(need);
  final nav = OrbitShell.of(context).nav;
  return PickerEmpty(
    title: p.missingText,
    actionLabel: p.createLabel,
    onAction: () async {
      final id = await nav.push<String>(p.createRoute);
      if (id != null) onCreated?.call(id);
    },
  );
}

/// The form-level notice: what is missing, in order, each with Create. While it shows, the form keeps
/// its Save action disabled (the caller passes `onPressed: null`) and never shows a blank dropdown.
class PrereqBanner extends StatelessWidget {
  const PrereqBanner({
    super.key,
    required this.missing,
    this.openCreator,
    this.onCreated,
    this.title = 'Before you start',
  });

  /// From [PrereqRules.missing]; the banner draws nothing when empty.
  final List<Prereq> missing;
  final String title;

  /// Overrides creator navigation when a feature needs another step before opening the creator.
  final Future<String?> Function(Prereq prereq)? openCreator;

  /// Called with the prerequisite and the id its creator returned (null when it returned none).
  final void Function(Prereq prereq, String? id)? onCreated;

  @override
  Widget build(BuildContext context) {
    if (missing.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: OrbitSection(
        title: title,
        children: [
          for (final (i, p) in missing.indexed)
            Padding(
              key: ValueKey('prereq.$i'),
              padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: scheme.onSurfaceVariant),
                  const SizedBox(width: OrbitSpacing.m),
                  Expanded(child: Text(p.missingText, style: Theme.of(context).textTheme.bodyMedium)),
                  const SizedBox(width: OrbitSpacing.s),
                  // Only the first missing item can be created now; the rest follow in order.
                  if (i == 0)
                    OrbitButton.secondary(
                      label: p.createLabel,
                      onPressed: () async {
                        final id = await (openCreator?.call(p) ?? openPrereq(context, p));
                        onCreated?.call(p, id);
                      },
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
