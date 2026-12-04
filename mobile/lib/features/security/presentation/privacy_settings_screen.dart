import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart' show OrbitSwitch;
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/platform/orbit_platform.dart';

import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/security_host.dart';

/// Observe the shared host for authentication,
/// persistence and fail-closed behavior remain inside SecurityHost.
class PrivacySettingsScreen extends StatelessWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final host = SecurityHost.of(context);
    return ListenableBuilder(
      listenable: host.changes,
      builder: (context, _) {
        final policy = host.snapshot.policy;
        if (policy == null) return const SizedBox.shrink();
        return PageFrame(
          route: 'privacy',
          child: Column(
            children: [
              const OrbitHeader(title: 'Privacy & security', leading: OrbitLeading.back),
              Expanded(
                child: PrivacyPolicyControls(
                  policy: policy,
                  sdkInt: host.sdkInt,
                  message: host.message,
                  onChange: (next) => unawaited(host.changePolicy(next)),
                  onLock: host.lockNow,
                  onSetup: () => unawaited(OrbitPlatform.openDeviceSecuritySettings()),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Privacy controls. The host adapter supplies the current
/// device-local policy, SDK and error; authentication/persistence stay in SecurityHost.
class PrivacyPolicyControls extends StatelessWidget {
  const PrivacyPolicyControls({
    super.key,
    required this.policy,
    required this.sdkInt,
    required this.onChange,
    required this.onSetup,
    required this.onLock,
    this.message,
  });
  final SecurityPolicy policy;
  final int sdkInt;
  final ValueChanged<SecurityPolicy> onChange;
  final VoidCallback onSetup, onLock;
  final String? message;

  static const relockOptions = [
    (0, 'Immediately'),
    (30000, '30 seconds'),
    (60000, '1 minute'),
    (300000, '5 minutes'),
  ];

  void _chooseRelock(BuildContext context) => unawaited(
    showOrbitSheet<void>(
      context,
      title: 'Relock after',
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in relockOptions)
            OrbitListRow(
              headline: option.$2,
              selected: policy.graceMillis == option.$1,
              onTap: () {
                onChange(policy.copyWith(graceMillis: option.$1));
                Navigator.pop(sheet);
              },
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.symmetric(vertical: 16),
    children: [
      OrbitSection(
        title: 'App lock',
        children: [
          _PolicySwitch(
            label: 'App lock',
            supporting: 'Uses your device authentication.',
            checked: policy.lockEnabled,
            onChange: (value) => onChange(policy.copyWith(lockEnabled: value)),
          ),
          if (policy.lockEnabled) ...[
            OrbitListRow(
              headline: 'Relock after',
              trailing: Text(relockOptions.firstWhere((option) => option.$1 == policy.graceMillis).$2),
              chevron: true,
              onTap: () => _chooseRelock(context),
            ),
            OrbitListRow(headline: 'Lock now', onTap: onLock),
          ],
          OrbitListRow(headline: 'Device authentication settings', chevron: true, onTap: onSetup),
        ],
      ),
      OrbitSection(
        title: 'Screen privacy',
        children: [
          _PolicySwitch(
            label: 'Hide amounts',
            checked: policy.hideAmounts,
            onChange: (value) => onChange(policy.copyWith(hideAmounts: value)),
          ),
          _PolicySwitch(
            label: 'Protect Recents preview',
            checked: policy.protectRecents,
            onChange: (value) => onChange(policy.copyWith(protectRecents: value)),
          ),
          _PolicySwitch(
            label: 'Allow screenshots while unlocked',
            supporting: sdkInt < 33 && policy.protectRecents
                ? 'Protecting Recents also blocks screenshots on this device.'
                : null,
            checked: policy.allowScreenshots,
            enabled: sdkInt >= 33 || !policy.protectRecents,
            onChange: (value) => onChange(policy.copyWith(allowScreenshots: value)),
          ),
        ],
      ),
      if (message != null) Padding(padding: const EdgeInsets.all(16), child: Text(message!)),
    ],
  );
}

/// The entire row is one accessible switch.
class _PolicySwitch extends StatelessWidget {
  const _PolicySwitch({
    required this.label,
    required this.checked,
    required this.onChange,
    this.supporting,
    this.enabled = true,
  });
  final String label;
  final String? supporting;
  final bool checked, enabled;
  final ValueChanged<bool> onChange;

  @override
  Widget build(BuildContext context) => Semantics(
    label: supporting == null ? label : '$label. $supporting',
    toggled: checked,
    enabled: enabled,
    onTap: enabled ? () => onChange(!checked) : null,
    excludeSemantics: true,
    child: OrbitListRow(
      headline: label,
      supporting: supporting,
      supportingLines: 2,
      trailing: IgnorePointer(
        child: OrbitSwitch(checked: checked, onChange: onChange, enabled: enabled),
      ),
      onTap: enabled ? () => onChange(!checked) : null,
    ),
  );
}
