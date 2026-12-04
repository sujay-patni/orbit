// DESIGN-OVERHAUL §3.3: the More route reads F7's Capture count from the real database.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_routes.dart';
import 'package:orbit/features/more/presentation/more_routes.dart';

import '../../transactions/money_harness.dart';

void main() {
  testWidgets('the More route shows the Capture open count from the real database (DESIGN-OVERHAUL §3.3)', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'more', extraRoutes: {...moreRoutes, ...captureRoutes});
    expect(find.byKey(const ValueKey('more.capture')), findsOneWidget);
    expect(find.byKey(const ValueKey('more.capture.status')), findsNothing);
    final runtime = h.runtime;
    final generation = runtime.datasetGeneration.value;
    final repo = CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration);
    await t.runAsync(() async {
      await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: generation);
      await repo.intake([
        CaptureMessage(
          sourceKind: CaptureSourceKind.sms,
          sourceApp: 'sms',
          sender: 'VM-HDFCBK',
          body: 'Rs.180.00 spent on HDFC Bank Card x4321 at BOOK HUT',
          receivedAt: DateTime.now().millisecondsSinceEpoch,
          deliveryKey: 'more-count',
        ),
      ], expectedGeneration: generation);
    });
    for (var i = 0; i < 50 && find.text('1 to review').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(find.text('1 to review'), findsOneWidget);
    await h.close(t);
  });
}
