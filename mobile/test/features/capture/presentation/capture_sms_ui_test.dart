// Phase B screens: the SMS switch (off by default) and the historic scan preview. Made-up messages; in-memory
// database and a fake bridge. No device or Android permission.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_setup_screen.dart';
import 'package:orbit/features/capture/presentation/capture_sms_scan_screen.dart';

const _t = 1767225600000;
const _books = 'Sent Rs.450.00 From HDFC Bank A/C *5678 To BOOK HUT On 01/01/26 Ref 612345678902';
const _otp = '482913 is the OTP for your transaction at BOOK HUT. Do not share it with anyone. -HDFC Bank';

CaptureMessage _sms(String body, String key) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: 'VM-HDFCBK',
  body: body,
  receivedAt: _t,
  deliveryKey: 'sms|VM-HDFCBK|$key',
);

class _Bridge extends NoCaptureBridge {
  Set<String>? senders;
  var asked = 0;
  (int, int, Set<String>)? scanned;
  @override
  Future<void> requestSmsPermission() async => asked++;
  @override
  Future<void> setSmsSenders(Set<String> codes) async => senders = codes;
  @override
  Future<List<CaptureMessage>> scanSms(int from, int to, Set<String> codes) async {
    scanned = (from, to, codes);
    return [_sms(_books, '1'), _sms(_otp, '2')];
  }
}

void main() {
  late OrbitDatabase db;
  late CaptureRepository repo;
  late _Bridge bridge;
  setUp(() {
    db = OrbitDatabase(NativeDatabase.memory());
    repo = CaptureRepository(db, RestoreMutationBoundary(), ValueNotifier(0));
    bridge = _Bridge();
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
  }

  Widget frame(Widget child, {bool hidden = false}) => MaterialApp(
    home: AmountPrivacy(
      hidden: hidden,
      enabled: true,
      toggle: () {},
      child: Scaffold(body: child),
    ),
  );

  testWidgets('SMS is off by default; on asks Android and reads only the ticked sources; off stops it', (t) async {
    t.view.physicalSize = const Size(800, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var opened = 0;
    await t.runAsync(
      () => repo.saveSettings(const CaptureSettings(enabled: true, sources: {'hdfc'}), expectedGeneration: 0),
    );
    await t.pumpWidget(
      frame(CaptureSetup(repository: repo, bridge: bridge, generation: 0, onOpenSmsScan: () => opened++)),
    );
    await settle(t);
    final sms = find.byKey(const ValueKey('capture.sms'));
    expect(t.widget<SwitchListTile>(sms).value, isFalse);
    expect(find.text('Off. Orbit reads no SMS.'), findsOneWidget);
    expect(find.byKey(const ValueKey('capture.sms.scan')), findsNothing);

    await t.tap(sms);
    await settle(t);
    expect(bridge.asked, 1);
    expect(bridge.senders, {'HDFCBK', 'HDFCBN'});
    expect((await t.runAsync(repo.config))!.settings.smsEnabled, isTrue);
    await t.tap(find.byKey(const ValueKey('capture.sms.scan')));
    expect(opened, 1);

    await t.tap(sms);
    await settle(t);
    expect(bridge.senders, isEmpty);
    expect(bridge.asked, 1, reason: 'turning SMS off never asks for permission');
  });

  testWidgets('scan: preview first (amounts masked), nothing stored until Add', (t) async {
    await t.runAsync(
      () => repo.saveSettings(
        const CaptureSettings(enabled: true, sources: {'hdfc'}, smsEnabled: true),
        expectedGeneration: 0,
      ),
    );
    await t.pumpWidget(
      frame(
        CaptureSmsScan(repository: repo, bridge: bridge, generation: 0, now: () => DateTime(2026, 1, 31)),
        hidden: true,
      ),
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('capture.scan.run')));
    await settle(t);
    expect(bridge.scanned!.$3, {'HDFCBK', 'HDFCBN'});
    expect(DateTime.fromMillisecondsSinceEpoch(bridge.scanned!.$1), DateTime(2026, 1, 1));
    expect(find.textContaining('1 new payment'), findsOneWidget);
    expect(find.text('BOOK HUT'), findsOneWidget);
    expect(find.textContaining('450'), findsNothing, reason: 'amounts hidden');
    expect(await t.runAsync(repo.openItems), isEmpty, reason: 'the preview stores nothing');

    await t.tap(find.byKey(const ValueKey('capture.scan.add')));
    await settle(t);
    expect([for (final i in (await t.runAsync(repo.openItems))!) i.payment.counterparty], ['BOOK HUT']);
    expect(find.text('Added 1 payment to Capture. Review it in the inbox.'), findsOneWidget);
  });
}
