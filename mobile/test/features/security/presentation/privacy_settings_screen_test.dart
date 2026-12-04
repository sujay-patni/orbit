import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/privacy_settings_screen.dart';

import '../../../support/orbit_guidelines.dart';

void main() {
  testWidgets(
    'Privacy shows default copy, whole-row toggles and the setup action',
    (t) async {
      t.view.physicalSize = const Size(360, 780);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      var policy = SecurityPolicy();
      var changes = 0, setup = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: orbitTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => PrivacyPolicyControls(
                policy: policy,
                sdkInt: 35,
                onChange: (value) => set(() {
                  policy = value;
                  changes++;
                }),
                onSetup: () => setup++,
                onLock: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Relock after'), findsNothing);
      expect(find.text('Lock now'), findsNothing);
      final semantics = t.ensureSemantics();
      try {
        await expectMeetsOrbitGuidelines(t);
      } finally {
        semantics.dispose();
      }
      expect(
        find.text(
          'Uses your device authentication.',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Device authentication settings'));
      expect(setup, 1);
      await t.scrollUntilVisible(find.text('Hide amounts'), 200);
      await t.pumpAndSettle();
      await t.tap(find.text('Hide amounts'));
      await t.pumpAndSettle();
      expect(policy.hideAmounts, isTrue);
      expect(changes, 1);
      await t.scrollUntilVisible(
        find.text('Allow screenshots while unlocked'),
        200,
      );
      await t.pumpAndSettle();
      final row = find
          .ancestor(
            of: find.text('Allow screenshots while unlocked'),
            matching: find.byType(Row),
          )
          .first;
      await t.tapAt(
        t.getCenter(find.descendant(of: row, matching: find.byType(Switch))),
      );
      await t.pumpAndSettle();
      expect(policy.allowScreenshots, isTrue);
      expect(changes, 2);
      await t.scrollUntilVisible(find.text('App lock').last, -250);
      await t.pumpAndSettle();
      await t.tap(find.text('App lock').last);
      await t.pumpAndSettle();
      expect(policy.lockEnabled, isTrue);
      expect(changes, 3);
      expect(find.text('Relock after'), findsOneWidget);
    },
  );

  testWidgets(
    'Privacy grace options and Lock now appear only with lock enabled',
    (t) async {
      var policy = SecurityPolicy(lockEnabled: true);
      var locks = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: orbitTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => PrivacyPolicyControls(
                policy: policy,
                sdkInt: 35,
                onChange: (value) => set(() => policy = value),
                onSetup: () {},
                onLock: () => locks++,
              ),
            ),
          ),
        ),
      );
      expect(find.text('30 seconds'), findsOneWidget);
      for (final option in const [(0, 'Immediately'), (60000, '1 minute'), (300000, '5 minutes')]) {
        await t.tap(find.text('Relock after'));
        await t.pumpAndSettle();
        await t.tap(find.text(option.$2).last);
        await t.pumpAndSettle();
        expect(policy.graceMillis, option.$1);
      }
      await t.scrollUntilVisible(find.text('Lock now'), 150);
      await t.pumpAndSettle();
      await t.tap(find.text('Lock now'));
      expect(locks, 1);
    },
  );

  testWidgets(
    'older Android disables screenshot switch only while Recents is protected and exposes one switch semantic',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        var policy = SecurityPolicy();
        var changes = 0;
        await t.pumpWidget(
          MaterialApp(
            theme: orbitTheme(),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, set) => PrivacyPolicyControls(
                  policy: policy,
                  sdkInt: 32,
                  onChange: (value) => set(() {
                    policy = value;
                    changes++;
                  }),
                  onSetup: () {},
                  onLock: () {},
                ),
              ),
            ),
          ),
        );
        await t.scrollUntilVisible(
          find.text('Allow screenshots while unlocked'),
          200,
        );
        await t.pumpAndSettle();
        final node = t.getSemantics(
          find.bySemanticsLabel(RegExp(r'^Allow screenshots while unlocked')),
        );
        expect(node.flagsCollection.isToggled, isNot(Tristate.none));
        expect(node.flagsCollection.isEnabled, Tristate.isFalse);
        await t.tap(find.text('Allow screenshots while unlocked'));
        await t.pumpAndSettle();
        expect(changes, 0);
        expect(policy.allowScreenshots, isFalse);
        expect(
          find.text(
            'Protecting Recents also blocks screenshots on this device.',
          ),
          findsOneWidget,
        );
        await t.tap(find.text('Protect Recents preview'));
        await t.pumpAndSettle();
        expect(policy.protectRecents, isFalse);
        expect(changes, 1);
        await t.tap(find.text('Allow screenshots while unlocked'));
        await t.pumpAndSettle();
        expect(policy.allowScreenshots, isTrue);
        expect(changes, 2);
        expect(
          find.text(
            'Protecting Recents also blocks screenshots on this device.',
          ),
          findsNothing,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Privacy shows the provided host error inline',
    (t) async {
      const message = 'Privacy settings could not be saved. Close and reopen Orbit to retry.';
      await t.pumpWidget(
        MaterialApp(
          theme: orbitTheme(),
          home: Scaffold(
            body: PrivacyPolicyControls(
              policy: SecurityPolicy(),
              sdkInt: 35,
              message: message,
              onChange: (_) {},
              onSetup: () {},
              onLock: () {},
            ),
          ),
        ),
      );
      await t.scrollUntilVisible(find.text(message), 250);
      await t.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(
        find.text(
          'Protecting Recents also blocks screenshots on this device.',
        ),
        findsNothing,
      );
    },
  );
}
