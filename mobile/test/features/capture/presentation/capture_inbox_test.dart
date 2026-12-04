// Synthetic data only; in-memory database, fake bridge. No device.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const _t = 1767225600000;
const _account = Account(
  id: 'bank',
  name: 'Synthetic bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);

const _hsbcBank = Account(
  id: 'hsbc-bank',
  name: 'HSBC Bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
const _hsbcCard = Account(
  id: 'hsbc-card',
  name: 'HSBC Card',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 2,
  paymentDay: 12,
);

Future<T> _complete<T>(WidgetTester tester, Future<T> work) async {
  var done = false;
  final pending = work.whenComplete(() => done = true);
  for (var i = 0; !done && i < 200; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(done, isTrue, reason: 'Database work must drain while the widget zone advances');
  return pending;
}

void main() {
  late OrbitDatabase db;
  late CaptureRepository repo;
  final generation = ValueNotifier(0);

  setUp(() async {
    db = OrbitDatabase(NativeDatabase.memory());
    repo = CaptureRepository(db, RestoreMutationBoundary(), generation, clock: () => _t);
    final dao = OrbitDao(db);
    await dao.upsertGroup(const AccountGroup(id: 'g', name: 'Synthetic', kind: GroupKind.bank, sortOrder: 0));
    await dao.upsertAccount(_account);
    await dao.upsertAccount(_hsbcBank);
    await dao.upsertAccount(_hsbcCard);
  });
  tearDown(() => db.close());

  Future<void> pump(
    WidgetTester tester, {
    bool hidden = false,
    Future<void> Function(String)? onReview,
    Future<void> Function()? onOpenSetup,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: hidden,
          enabled: true,
          toggle: () {},
          child: Scaffold(
            body: CaptureInbox(
              repository: repo,
              bridge: const NoCaptureBridge(),
              generation: 0,
              accounts: () => const [_account, _hsbcBank, _hsbcCard],
              onReviewItem: onReview,
              onOpenSetup: onOpenSetup,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
  }

  Future<void> addSms(WidgetTester tester, String body) => tester.runAsync(
    () => repo.intake([
      CaptureMessage(
        sourceKind: CaptureSourceKind.sms,
        sourceApp: 'sms',
        sender: 'VM-HDFCBK',
        body: body,
        receivedAt: _t,
        deliveryKey: 'k$body',
      ),
    ], expectedGeneration: 0),
  );

  testWidgets('not set up', (tester) async {
    await pump(tester);
    expect(find.textContaining('not set up yet'), findsOneWidget);
  });

  testWidgets('an item shows amount, merchant, account hint and warning; amounts can be hidden', (tester) async {
    await tester.runAsync(() => repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: 0));
    await addSms(tester, 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901');
    await pump(tester);
    expect(find.text('CAFE AROMA'), findsOneWidget);
    expect(find.textContaining('320'), findsOneWidget);
    expect(find.textContaining('HDFC account ending 5678'), findsOneWidget);
    expect(find.text('Choose the account'), findsOneWidget);
    expect(find.text('Dismiss'), findsOneWidget);
    await pump(tester, hidden: true);
    expect(find.textContaining('320'), findsNothing);
  });

  testWidgets('change a mapped HSBC account for open and future payments', (tester) async {
    const hint = AccountHint(issuer: 'hsbc', kind: AccountKind.card, last4: '4321');
    Future<void> add(String key, String body) => repo.intake([
      CaptureMessage(
        sourceKind: CaptureSourceKind.notification,
        sourceApp: 'in.hsbc.hsbcindia',
        body: body,
        receivedAt: _t,
        deliveryKey: key,
      ),
    ], expectedGeneration: 0);
    await tester.runAsync(() async {
      await repo.mapAccount(hint, _hsbcBank.id, expectedGeneration: 0);
      await add('first', 'Rs.180.00 spent on HSBC Card x4321 at BOOK HUT');
    });
    await pump(tester);
    expect(find.textContaining('HSBC Bank ·'), findsOneWidget);
    await tester.tap(find.text('Change account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HSBC Card'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => add('second', 'Rs.250.00 spent on HSBC Card x4321 at CAFE'));
    final open = (await tester.runAsync(repo.openItems))!;
    expect(open, hasLength(2));
    expect(open.map((item) => item.match.accountId), everyElement(_hsbcCard.id));
    expect((await tester.runAsync(repo.config))!.mappings[hint.code]!.accountId, _hsbcCard.id);
  });

  testWidgets('dismiss empties the inbox', (tester) async {
    await tester.runAsync(() => repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: 0));
    await addSms(tester, 'Rs.180.00 spent on HDFC Bank Card x4321 at CAFE');
    await pump(tester);
    await tester.tap(find.text('Dismiss'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(find.textContaining('Nothing to review'), findsOneWidget);
  });

  testWidgets('review selects the requested item among multiple payments', (tester) async {
    await addSms(tester, 'Rs.180.00 spent on HDFC Bank Card x4321 at CAFE');
    await addSms(tester, 'Rs.250.00 spent on HDFC Bank Card x4321 at SHOP');
    final items = await tester.runAsync(() => repo.openItems());
    final cafe = items!.singleWhere((i) => i.payment.amount == 18000);
    String? opened;
    await pump(
      tester,
      onReview: (id) async {
        opened = id;
      },
    );
    await tester.tap(
      find.descendant(of: find.byKey(ValueKey('capture.item.${cafe.id}')), matching: find.text('Review / Save')),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(opened, cafe.id);
  });

  testWidgets('a row closed since the last refresh cannot launch review', (tester) async {
    await addSms(tester, 'Rs.180.00 spent on HDFC Bank Card x4321 at CAFE');
    var opened = false;
    await pump(
      tester,
      onReview: (_) async {
        opened = true;
      },
    );
    await _complete(tester, () async {
      final item = (await repo.openItems()).single;
      await repo.dismiss(item.id, expectedRevision: item.revision, expectedGeneration: 0);
    }());
    await tester.tap(find.text('Review / Save'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(opened, isFalse);
    expect(find.text('This item changed. Refresh and try again.'), findsOneWidget);
    expect(find.text('Review / Save'), findsNothing);
  });

  // Device wave 39: coming back from Capture setup refreshes the inbox (it used to keep "not set up yet").
  testWidgets('returning from Capture setup refreshes the inbox', (tester) async {
    await pump(
      tester,
      onOpenSetup: () => repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: 0),
    );
    expect(find.textContaining('not set up yet'), findsOneWidget);
    await tester.tap(find.text('Set up'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.textContaining('not set up yet'), findsNothing);
    expect(find.textContaining('Nothing to review'), findsOneWidget);
  });
}
