import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/help.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart' show sampleUnavailable;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Settings → Features (F8 PLAN §6): one switch per optional module. Off hides the module from
/// navigation and Home; its data is never changed and comes back when it is turned on.
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key, this.focus});

  static const route = 'settings/features';

  /// The module a "Turn on …" prerequisite came from; listed first.
  final OrbitModule? focus;

  @override
  Widget build(BuildContext context) {
    final state = ModuleScope.of(context);
    return PageFrame(
      route: route,
      child: OrbitScaffold(
        title: 'Features',
        leading: OrbitLeading.back,
        body: ListView(
          children: [
            const InlineHelp('Turn off what you do not use. Your data stays saved.'),
            FeatureToggles(
              state: state,
              focus: focus,
              unavailable: LedgerScope.read(context).runtime.sampleMode
                  ? const {OrbitModule.capture, OrbitModule.agents}
                  : const {},
              onChanged: (m, on) {
                final store = LedgerScope.read(context);
                unawaited(store.updateSettings(store.state.settings.copyWith(modules: state.settingWith(m, on))));
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The module switches (Features screen and setup step 5).
class FeatureToggles extends StatelessWidget {
  const FeatureToggles({
    super.key,
    required this.state,
    required this.onChanged,
    this.focus,
    this.unavailable = const {},
  });
  final Set<OrbitModule> unavailable;
  final ModuleState state;
  final OrbitModule? focus;
  final void Function(OrbitModule module, bool on) onChanged;

  @override
  Widget build(BuildContext context) {
    final modules = [?focus, ...OrbitModule.values.where((m) => m != focus)];
    return OrbitSection(
      children: [
        for (final m in modules)
          OrbitListRow(
            key: ValueKey('module.${m.id}'),
            headline: m.label,
            supporting: unavailable.contains(m) ? sampleUnavailable : m.description,
            supportingLines: 2,
            trailing: Switch(value: state.isOn(m), onChanged: unavailable.contains(m) ? null : (v) => onChanged(m, v)),
            semanticLabel: unavailable.contains(m)
                ? '${m.label}. $sampleUnavailable'
                : '${m.label}. ${m.description}. ${state.isOn(m) ? 'On' : 'Off'}',
            onTap: unavailable.contains(m) ? null : () => onChanged(m, !state.isOn(m)),
          ),
      ],
    );
  }
}
