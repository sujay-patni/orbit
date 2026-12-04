import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';

void main() {
  final statuses = <String, AutoBackupStatus>{
    'off': const AutoBackupStatus(),
    'error': const AutoBackupStatus(
      configured: true,
      lastError: 'synthetic failure',
    ),
    'stale': const AutoBackupStatus(configured: true, lastSuccessAt: 1),
  };
  for (final entry in statuses.entries) {
    for (final scale in [1.0, 3.0]) {
      testWidgets(
        '${entry.key} backup reminder leaves usable Money content at 360dp/${scale}x',
        (t) async {
          t.view.physicalSize = const Size(360, 640);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          final semantics = t.ensureSemantics();
          try {
            const bodyKey = ValueKey('money-body');
            var opened = 0, hidden = 0;
            final nav = OrbitNavigator(
              (_, settings) => PageFrame(
                route: settings.name!,
                child: const SizedBox(
                  key: bodyKey,
                  child: Column(
                    children: [
                      OrbitTopBar(title: 'Transactions'),
                      SizedBox(
                        height: 168,
                        child: Center(child: Text('Ledger controls')),
                      ),
                      BackupReminderRow(),
                      Expanded(
                        child: SingleChildScrollView(
                          child: Text('Synthetic ledger rows'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            final backup = ValueNotifier(entry.value);
            await t.pumpWidget(
              MaterialApp(
                theme: orbitTheme(),
                navigatorKey: nav.key,
                navigatorObservers: [nav.observer],
                onGenerateRoute: nav.route,
                onGenerateInitialRoutes: (_) => [
                  nav.route(const RouteSettings(name: 'txs'), instant: true),
                ],
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                  child: AmountPrivacy(
                    hidden: false,
                    enabled: true,
                    toggle: () {},
                    child: OrbitShell(
                      nav: nav,
                      backupStatus: backup,
                      openBackup: () => opened++,
                      hideBackupBanner: () => hidden++,
                      leaveApp: () {},
                      child: child!,
                    ),
                  ),
                ),
              ),
            );
            addTearDown(() async {
              await t.pumpWidget(const SizedBox());
              backup.dispose();
              nav.dispose();
            });
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            expect(
              t.getSize(find.byKey(bodyKey)).height,
              greaterThanOrEqualTo(300),
            );
            final message = entry.value.banner(true)!;
            final label = find.text(message);
            expect(label, findsOneWidget);
            expect(t.getSemantics(label).label, contains(message));
            final banner = find.ancestor(of: label, matching: find.byType(InkWell)).first;
            expect(t.getSize(banner).height, lessThanOrEqualTo(160));
            final hide = find
                .ancestor(
                  of: find.byTooltip('Hide'),
                  matching: find.byType(IconButton),
                )
                .first;
            expect(t.getSize(hide).width, greaterThanOrEqualTo(48));
            expect(t.getSize(hide).height, greaterThanOrEqualTo(48));
            await t.tap(label);
            await t.tap(hide);
            expect(opened, 1);
            expect(hidden, 1);
            expect(t.takeException(), isNull);
          } finally {
            semantics.dispose();
          }
        },
      );
    }
  }
}
