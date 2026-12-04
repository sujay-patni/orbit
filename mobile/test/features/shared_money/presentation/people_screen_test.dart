import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show SharedRecordRow;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const refunds = Category(
  id: 'refunds',
  name: 'Refunds',
  type: TxType.income,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
final dinnerDate = DateTime(2026, 11, 1).millisecondsSinceEpoch;
final dinnerTx = Tx(
  id: 'dinner-tx',
  type: TxType.expense,
  date: dinnerDate,
  accountId: 'cash',
  amount: 10000,
  categoryId: 'food',
  note: 'Dinner out',
  createdAt: 1,
  updatedAt: 1,
);
const alex = SharedParty(id: 'alex', name: 'Alex', kind: PartyKind.person);
final dinner = SharedSnapshot(
  parties: const [alex],
  items: [
    SharedItem(
      id: 'dinner',
      title: 'Dinner',
      kind: SharedKind.bill,
      date: dinnerDate,
      currency: 'INR',
      total: 10000,
      ownShare: 6000,
      sourceTxId: 'dinner-tx',
      categoryId: 'food',
    ),
  ],
  debts: const [
    SharedDebt(
      id: 'd1',
      itemId: 'dinner',
      partyId: 'alex',
      direction: DebtDirection.receive,
      principal: 4000,
    ),
  ],
);

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  Future<void> boot(
    WidgetTester t, {
    SharedSnapshot? shared,
    String route = 'people',
    bool hidden = false,
  }) async {
    await host.boot(
      t,
      route: route,
      hidden: hidden,
      withShared: true,
      accounts: [cash],
      categories: [food, refunds],
      txs: [dinnerTx],
      seed: shared == null ? null : () => host.db.transaction(() => SharedStore(host.db).put(shared)),
    );
    await host.settle(t);
  }

  Future<SharedSnapshot> stored(WidgetTester t) async => (await t.runAsync(() => SharedStore(host.db).snapshot()))!;
  Future<OrbitData> ledger(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!;

  Future<void> tapText(WidgetTester t, String text) async {
    final finder = find.text(text).last;
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await host.settle(t);
  }

  testWidgets('Older records with nothing stored says so and offers no way to add', (t) async {
    await boot(t);
    expect(find.text('Older records'), findsOneWidget);
    expect(find.text('No older records.'), findsOneWidget);
    for (final gone in ['Add person / organisation', 'Share expense', 'New claim', 'Record / link repayment']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets('0.3 records are read-only: no add, share, claim, repayment, edit or archive (D4)', (t) async {
    await boot(t, shared: dinner);
    expect(find.text('Older records'), findsOneWidget);
    expect(find.text('Records made before Orbit 0.6. They keep their effect on Personal spending.'), findsOneWidget);
    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('Dinner'), findsOneWidget);
    for (final gone in [
      'Add person / organisation',
      'Share expense',
      'New claim',
      'Record / link repayment',
      'Edit',
      'Archive',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    await tapText(t, 'Dinner');
    expect(find.text('Full bill'), findsOneWidget);
    expect(find.text('Edit title / note'), findsNothing);
    expect(find.text('Recovery / write-off / correction'), findsNothing);
    expect(find.text('Remove shared details'), findsOneWidget);
  });

  testWidgets('loading and integrity failure never show fabricated totals', (t) async {
    await boot(t);
    await t.runAsync(
      () => host.db
          .into(host.db.sharedRecords)
          .insertOnConflictUpdate(const SharedRecordRow(recordKey: 'party:bad', json: '{}').toCompanion(false)),
    );
    await host.settle(t);
    expect(find.text('Shared expenses need integrity review. No totals are available.'), findsOneWidget);
  });

  testWidgets('Unlink: removing a bill frees the entry, which counts in full again; nothing else changes', (t) async {
    await boot(t, shared: dinner, route: 'people?item=dinner');
    expect(find.text('Dinner'), findsOneWidget); // title
    expect(find.text('Full bill'), findsOneWidget);
    await tapText(t, 'Remove shared details');
    expect(find.textContaining('counts in full again'), findsOneWidget); // the preview
    await tapText(t, 'Save');
    await host.settle(t);
    expect((await stored(t)).items, isEmpty);
    final txs = (await ledger(t)).txs;
    expect(txs.single, dinnerTx); // the bank entry is untouched
    expect(find.text('This shared item is no longer available.'), findsOneWidget);
    expect(find.text('Older records'), findsOneWidget);
  });

  testWidgets('hidden amounts are masked on the list', (t) async {
    await boot(t, shared: dinner, hidden: true);
    expect(find.text(AmountPrivacy.placeholder), findsWidgets);
    expect(find.text('₹40.00'), findsNothing);
  });

  testWidgets('360dp at 3x text with the backup banner: list and detail lay out', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    host.backup.value = const AutoBackupStatus(configured: true, lastError: 'synthetic failure');
    await boot(t, shared: dinner);
    expect(t.takeException(), isNull);
    await t.dragUntilVisible(find.text('Dinner'), find.byKey(const PageStorageKey('people')), const Offset(0, -200));
    await tapText(t, 'Dinner');
    expect(t.takeException(), isNull);
    await host.nav.key.currentState!.maybePop();
    await host.settle(t);
    expect(find.text('Older records'), findsOneWidget);
  });
}
