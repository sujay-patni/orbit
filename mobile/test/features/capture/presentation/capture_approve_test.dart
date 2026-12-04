// Inbox one-tap / batch approve and Undo through the real store. Synthetic SMS only; temp database. No device.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';

import '../../../support/capture_category_fixture.dart';
import '../../../support/ledger_fixture.dart';

const _t = 1767225600000;
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');
const _lunch = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';
const _books = 'Sent Rs.450.00 From HDFC Bank A/C *5678 To BOOK HUT On 01/01/26 Ref 612345678902';
const _unknown = 'Sent Rs.75.00 From HDFC Bank A/C *9999 To TEA STALL On 01/01/26 Ref 612345678903';

CaptureMessage _sms(String body) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: 'VM-HDFCBK',
  body: body,
  receivedAt: _t,
  deliveryKey: 'k$body',
);

/// Lets database work started in the widget zone finish while frames advance.
Future<void> _drain(WidgetTester t) async {
  for (var i = 0; i < 30; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  late TestLedger l;
  late CaptureRepository repo;
  late int gen;

  Future<void> setUpLedger(WidgetTester t) => t.runAsync(() async {
    l = await TestLedger.open();
    await categoriseCapturedMerchants(l, ['CAFE AROMA', 'BOOK HUT']);
    gen = l.runtime.datasetGeneration.value;
    repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => _t);
    await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: gen);
    await repo.intake([_sms(_lunch), _sms(_books), _sms(_unknown)], expectedGeneration: gen);
    await repo.mapAccount(_bank, 'cash', expectedGeneration: gen);
  });

  Future<void> pump(
    WidgetTester t, {
    bool hidden = false,
    Future<String?> Function(String, String, String)? onCreateAccount,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: hidden,
          enabled: true,
          toggle: () {},
          child: Scaffold(
            body: CaptureInbox(
              repository: repo,
              approvals: CaptureApprovals(l.store, repo, clock: () => _t),
              bridge: const NoCaptureBridge(),
              generation: gen,
              accounts: () => const [Fx.cash, Fx.bank],
              onCreateAccount: onCreateAccount,
            ),
          ),
        ),
      ),
    );
    await _drain(t);
  }

  Future<int> txCount(WidgetTester t) async => (await t.runAsync(() => l.storedTxs()))!.length;
  Finder inRow(CaptureItem i, Finder f) =>
      find.descendant(of: find.byKey(ValueKey('capture.item.${i.id}')), matching: f);
  Future<CaptureItem> item(WidgetTester t, String merchant) async =>
      (await t.runAsync(() => repo.openItems()))!.firstWhere((i) => i.payment.counterparty == merchant);

  testWidgets('warnings are excluded; one tap saves once; Undo moves it to the bin and it is not re-offered', (
    t,
  ) async {
    await setUpLedger(t);
    await pump(t);
    final lunch = await item(t, 'CAFE AROMA'), tea = await item(t, 'TEA STALL');
    expect(find.text('Approve'), findsNWidgets(2));
    expect(inRow(tea, find.text('Approve')), findsNothing);
    expect(find.byKey(ValueKey('capture.select.${tea.id}')), findsNothing);
    final before = await txCount(t);

    await t.tap(inRow(lunch, find.text('Approve')));
    await _drain(t);
    expect(await txCount(t), before + 1);
    expect(find.text('CAFE AROMA'), findsNothing);
    expect(find.text('Saved 1 entry'), findsOneWidget);

    await t.tap(find.text('Undo'));
    await _drain(t);
    expect(await txCount(t), before);
    expect(find.text('CAFE AROMA'), findsNothing, reason: 'R1 ruling 34: the item stays saved');
    expect(find.textContaining('Moved to the bin'), findsOneWidget);
    await t.runAsync(() => l.close());
  });

  testWidgets('batch: the dry run lists what cannot be saved (amounts masked) before anything is written', (t) async {
    await setUpLedger(t);
    await pump(t, hidden: true);
    final lunch = await item(t, 'CAFE AROMA'), books = await item(t, 'BOOK HUT');
    await t.tap(
      find.descendant(of: find.byKey(ValueKey('capture.select.${lunch.id}')), matching: find.byType(Checkbox)).first,
    );
    await t.pump();
    await t.tap(
      find.descendant(of: find.byKey(ValueKey('capture.select.${books.id}')), matching: find.byType(Checkbox)).first,
    );
    await t.pump();
    expect(find.text('Approve 2'), findsOneWidget);
    // BOOK HUT changes after it was selected: the dry run must refuse it.
    await t.runAsync(() => repo.dismiss(books.id, expectedRevision: books.revision, expectedGeneration: gen));
    final before = await txCount(t);

    await t.tap(find.text('Approve 2'));
    await _drain(t);
    expect(find.text('1 of 2 cannot be saved'), findsOneWidget);
    expect(find.textContaining('BOOK HUT'), findsWidgets);
    expect(find.textContaining('450'), findsNothing, reason: 'amounts hidden');
    expect(find.textContaining(CaptureApprovals.changed), findsOneWidget);
    expect(await txCount(t), before, reason: 'nothing written before the choice');

    await t.tap(find.text('Save the rest'));
    await _drain(t);
    expect(await txCount(t), before + 1);
    expect(find.text('CAFE AROMA'), findsNothing);
    await t.runAsync(() => l.close());
  });

  testWidgets('the defaults checkbox stays inline and writes only when Save is pressed', (t) async {
    await setUpLedger(t);
    await pump(t);
    final lunch = await item(t, 'CAFE AROMA');
    final before = await txCount(t);
    final control = inRow(lunch, find.widgetWithText(CheckboxListTile, 'Save with defaults'));
    await t.ensureVisible(control);
    expect(t.widget<CheckboxListTile>(control).value, isFalse);
    await t.tap(control);
    await _drain(t);
    expect(t.widget<CheckboxListTile>(control).value, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await txCount(t), before);
    await t.tap(control);
    await _drain(t);
    expect(inRow(lunch, find.text('Save')), findsNothing);
    expect(await txCount(t), before);
    await t.tap(control);
    await _drain(t);
    final save = inRow(lunch, find.text('Save'));
    await t.ensureVisible(save);
    await t.tap(save);
    await _drain(t);
    expect(await txCount(t), before + 1);
    expect((await t.runAsync(() => repo.item(lunch.id)))!.state, ItemState.saved);
    await t.runAsync(() => l.close());
  });

  testWidgets('account creation suggests the masked name and only maps a returned account', (t) async {
    await setUpLedger(t);
    var cancel = true;
    await pump(
      t,
      onCreateAccount: (name, group, currency) async {
        expect((name, group, currency), ('HDFC account ••9999', 'bank', 'INR'));
        return cancel ? null : Fx.bank.id;
      },
    );
    final tea = await item(t, 'TEA STALL');
    final create = inRow(tea, find.text('Create account'));
    await t.scrollUntilVisible(create, 160, scrollable: find.byType(Scrollable).first);
    await t.tap(create);
    await _drain(t);
    expect((await t.runAsync(() => repo.item(tea.id)))!.match.accountId, isNull);
    cancel = false;
    await t.tap(create);
    await _drain(t);
    expect((await t.runAsync(() => repo.item(tea.id)))!.match.accountId, Fx.bank.id);
    await t.runAsync(() => l.close());
  });

  testWidgets('cancel after the dry run writes nothing', (t) async {
    await setUpLedger(t);
    await pump(t);
    final lunch = await item(t, 'CAFE AROMA'), books = await item(t, 'BOOK HUT');
    await t.tap(
      find.descendant(of: find.byKey(ValueKey('capture.select.${lunch.id}')), matching: find.byType(Checkbox)).first,
    );
    await t.tap(
      find.descendant(of: find.byKey(ValueKey('capture.select.${books.id}')), matching: find.byType(Checkbox)).first,
    );
    await t.pump();
    await t.runAsync(() => repo.dismiss(books.id, expectedRevision: books.revision, expectedGeneration: gen));
    final before = await txCount(t);
    await t.tap(find.text('Approve 2'));
    await _drain(t);
    await t.tap(find.text('Cancel'));
    await _drain(t);
    expect(await txCount(t), before);
    expect((await t.runAsync(() => repo.item(lunch.id)))!.state, ItemState.open);
    await t.runAsync(() => l.close());
  });
}
