// Wave 10: the in-app entry points to Capture (More tile, Home quick action) open the real capture route, with no
// test Scaffold around it, so a missing PageFrame ("No Material widget found") would fail here.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_home_card.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/features/capture/presentation/capture_routes.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/more/presentation/more_screen.dart';

import '../../../support/ledger_fixture.dart';
import '../../transactions/money_harness.dart';

Future<void> _untilInbox(WidgetTester t) async {
  for (var i = 0; i < 100; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump();
    final ready = find.byType(CaptureInbox).evaluate().isNotEmpty;
    if (ready && find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
}

void main() {
  testWidgets('More → Capture opens the capture inbox on its own page frame', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'preview', preview: const MoreScreen(), extraRoutes: captureRoutes);
    expect(find.text('Capture'), findsOneWidget);
    await t.tap(find.text('Capture'));
    await _untilInbox(t);
    expect(t.takeException(), isNull);
    expect(find.byType(CaptureInbox), findsOneWidget);
    expect(find.byTooltip('Capture setup'), findsOneWidget);
    await h.close(t);
  });

  testWidgets('Home quick action "Review captures" targets the capture route, which renders on its own frame', (
    t,
  ) async {
    final entry = HomeCatalogue.actions.singleWhere((a) => a.action.id == 'capture.review');
    expect(
      (entry.action.label, entry.action.icon, entry.byDefault),
      ('Review captures', Icons.move_to_inbox_outlined, true),
    );
    expect(entry.requiresReadySource, CaptureHomeCard.source);
    final target = entry.action.target as PushRoute;
    expect(target.route, 'capture');
    final h = MoneyHarness();
    await h.boot(t, 'edit/new', previous: 'txs', extraRoutes: captureRoutes);
    unawaited(h.nav.push(target.route));
    await _untilInbox(t);
    expect(t.takeException(), isNull);
    expect(find.byType(CaptureInbox), findsOneWidget);
    await h.close(t);
  });
  test('Capture Home card and attention react to settings, open items and unread messages', () async {
    final ledger = await TestLedger.open();
    addTearDown(ledger.close);
    final runtime = ledger.runtime;
    final generation = runtime.datasetGeneration.value;
    final repo = CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration);
    final source = HomeCatalogue.cards.singleWhere((card) => card.id == 'capture').source!;
    expect(source.hasCard, isTrue);
    final state = source.watch(runtime);
    final changes = StreamController<HomeCardState>.broadcast();
    void notify() => changes.add(state.value);
    final off = changes.stream.firstWhere((value) => value is HomeCardNotSetUp);
    state.addListener(notify);
    addTearDown(() async {
      state.removeListener(notify);
      await changes.close();
    });
    await off;

    final updated = changes.stream.firstWhere(
      (value) => value is HomeCardReady && value.attention.length == 2,
    );
    await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: generation);
    final now = DateTime.now().millisecondsSinceEpoch;
    CaptureMessage message(String body, String id) => CaptureMessage(
      sourceKind: CaptureSourceKind.sms,
      sourceApp: 'sms',
      sender: 'VM-HDFCBK',
      body: body,
      receivedAt: now,
      deliveryKey: id,
    );
    await repo.intake([
      message('Rs.180.00 spent on HDFC Bank Card x4321 at BOOK HUT', 'read'),
      message('Example bank message', 'unread'),
    ], expectedGeneration: generation);

    final first = (await updated) as HomeCardReady;
    expect(first.attention.map((item) => item.text), ['1 captured payment to review', "1 message Orbit couldn't read"]);
    expect(first.attention.map((item) => (item.target as PushRoute).route), ['capture', 'capture/unread']);
    expect(first.attention.map((item) => item.amount), everyElement(isNull));
    // The card: count line, then the payment as a value Home masks (DESIGN-OVERHAUL §3.6).
    expect(first.lines.map((line) => line.label), ['To review', 'BOOK HUT']);
    expect((first.lines.first.value! as HomeCount).count, 1);
    expect((first.lines.last.value! as HomeAmount).minor, -18000);
    expect(first.lines.last.note, 'Card · Today');

    final dismissed = changes.stream.firstWhere(
      (value) => value is HomeCardReady && value.attention.length == 1,
    );
    final item = (await repo.openItems()).single;
    await repo.dismiss(item.id, expectedRevision: item.revision, expectedGeneration: generation);
    final after = (await dismissed) as HomeCardReady;
    expect(after.attention.single.id, 'capture.unread');
    expect(after.lines.single.label, 'All caught up');
    expect(after.lines.single.note, startsWith('Last capture '));
  });
}
