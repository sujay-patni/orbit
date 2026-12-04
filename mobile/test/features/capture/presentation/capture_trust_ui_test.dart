// Phase C screens: trusting a rule in Capture settings, and "Saved automatically" with Undo in the inbox.
// Synthetic SMS only; temp database. No device.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/features/capture/presentation/capture_setup_screen.dart';
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Currency, OrbitData;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

import '../../../support/ledger_fixture.dart';

const _t = 1767225600000;
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');
const _lunch = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';
const _books = 'Sent Rs.450.00 From HDFC Bank A/C *5678 To BOOK HUT On 01/01/26 Ref 612345678902';

const _cafe = CategorisationRule(
  id: 'cafe',
  name: 'Cafe',
  conditions: RuleConditions(type: 'expense', text: 'cafe aroma', textField: RuleTextField.merchant, source: 'capture'),
  actions: RuleActions(categoryId: 'food'),
);

CaptureMessage _sms(String body) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: 'VM-HDFCBK',
  body: body,
  receivedAt: _t,
  deliveryKey: 'k$body',
);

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

  Future<void> setUpLedger(WidgetTester t, {bool trusted = false, OrbitData? data}) => t.runAsync(() async {
    l = await TestLedger.open(data: data);
    gen = l.runtime.datasetGeneration.value;
    repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => _t);
    await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: gen);
    await repo.intake([_sms(_lunch), _sms(_books)], expectedGeneration: gen);
    await repo.mapAccount(_bank, 'cash', expectedGeneration: gen);
    await RuleStore(l.runtime, expectedDatasetGeneration: gen).save(_cafe, null);
    if (trusted) await repo.trust(const TrustedRule('cafe', 1, 200000), expectedGeneration: gen);
  });

  Future<List<String>> entries(WidgetTester t) async => [
    for (final x in (await t.runAsync(() => l.storedTxs()))!)
      if (x.id != 't1') x.id,
  ];

  testWidgets('settings: a capture rule is off by default; switching it on asks first, then trusts that revision', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await setUpLedger(
      t,
      data: Fx.ledger().copyWith(
        currencies: const [
          Currency(code: 'EUR', name: 'Euro', symbol: '€', rate: 1, main: true),
          Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 0.01, main: false),
        ],
      ),
    );
    await t.pumpWidget(
      LedgerScope(
        store: l.store,
        child: MaterialApp(
          home: AmountPrivacy(
            hidden: false,
            enabled: true,
            toggle: () {},
            child: Scaffold(
              body: CaptureSetup(repository: repo, bridge: const NoCaptureBridge(), generation: gen),
            ),
          ),
        ),
      ),
    );
    await _drain(t);
    final tile = find.byKey(const ValueKey('capture.trust.cafe'));
    expect(tile, findsOneWidget);
    expect(t.widget<SwitchListTile>(tile).value, isFalse);
    expect(find.text('You review each payment'), findsOneWidget);

    await t.tap(tile);
    await t.pumpAndSettle();
    expect(find.text('Trust "Cafe"?'), findsOneWidget);
    expect(find.textContaining('€2,000.00'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await _drain(t);
    expect((await t.runAsync(() => repo.config()))!.trusted, isEmpty);

    await t.tap(tile);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('capture.trust.yes')));
    await _drain(t);
    expect((await t.runAsync(() => repo.config()))!.trusted['cafe'], const TrustedRule('cafe', 1, 200000));
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
    expect(entries(t), completion(isEmpty), reason: 'trusting saves nothing by itself');
  });

  testWidgets('inbox: a trusted rule saves on open, listed under "Saved automatically"; Undo moves it to the bin', (
    t,
  ) async {
    await setUpLedger(t, trusted: true);
    await t.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: false,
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
    expect(await entries(t), hasLength(1));
    expect(find.text('Saved automatically'), findsOneWidget);
    expect(find.text('Saved by a trusted rule'), findsOneWidget);
    // BOOK HUT has no rule: still waiting for review.
    expect(find.text('BOOK HUT'), findsOneWidget);

    await t.tap(find.descendant(of: find.byKey(const ValueKey('capture.auto')), matching: find.text('Undo')));
    await _drain(t);
    expect(await entries(t), isEmpty);
    expect(find.text('In the bin'), findsOneWidget);
    expect(find.text('BOOK HUT'), findsOneWidget);
  });
}
