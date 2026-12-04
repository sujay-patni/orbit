// Wave 37 screen: inbox "Already entered" picker.
// Made-up messages; temp databases. No device.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

const _t = 1767225600000;
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');
const _lunch = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';

Future<void> _drain(WidgetTester t) async {
  for (var i = 0; i < 30; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  testWidgets('inbox: "Already entered" lists the typed entry; picking it links it and saves nothing new', (t) async {
    late TestLedger l;
    late CaptureRepository repo;
    late int gen;
    await t.runAsync(() async {
      l = await TestLedger.open();
      gen = l.runtime.datasetGeneration.value;
      repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => _t);
      await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: gen);
      await l.store.atomic(gen, (w) async {
        await w.save(
          const SingleEntry(
            Tx(
              id: 'typed',
              type: TxType.expense,
              date: _t,
              accountId: 'cash',
              amount: 32000,
              categoryId: 'food',
              note: 'Lunch I typed',
              createdAt: _t,
              updatedAt: _t,
            ),
          ),
        );
      });
      await repo.intake([
        const CaptureMessage(
          sourceKind: CaptureSourceKind.sms,
          sourceApp: 'sms',
          sender: 'VM-HDFCBK',
          body: _lunch,
          receivedAt: _t,
          deliveryKey: 'k1',
        ),
      ], expectedGeneration: gen);
      await repo.mapAccount(_bank, 'cash', expectedGeneration: gen);
    });
    addTearDown(() => t.runAsync(l.close));
    await t.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: true,
          enabled: true,
          toggle: () {},
          child: Scaffold(
            body: CaptureInbox(
              repository: repo,
              approvals: CaptureApprovals(l.store, repo, clock: () => _t),
              bridge: const NoCaptureBridge(),
              generation: gen,
              accounts: () => const [Fx.cash, Fx.bank],
            ),
          ),
        ),
      ),
    );
    await _drain(t);
    expect(find.text('Looks like an entry you already typed'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
    final before = (await t.runAsync(l.storedTxs))!.length;

    await t.tap(find.text('Already entered'));
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('capture.typed.typed'));
    expect(find.descendant(of: row, matching: find.text('Lunch I typed')), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.textContaining('320')),
      findsNothing,
      reason: 'amounts hidden',
    );
    await t.tap(row);
    await _drain(t);
    expect((await t.runAsync(l.storedTxs))!.length, before);
    expect(find.text('CAFE AROMA'), findsNothing);
    expect(await t.runAsync(repo.openItems), isEmpty);
  });
}
