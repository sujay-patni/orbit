import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show SharedRecordRow;
import 'package:orbit/core/design_system/design_system.dart' show OrbitListRow;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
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
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
// Noon today, so the current month always holds both entries.
final today = LocalDate.today().startOfDayEpochMs + 12 * 3600 * 1000;
final dinnerTx = Tx(
  id: 'dinner-tx',
  type: TxType.expense,
  date: today,
  accountId: 'cash',
  amount: 10000,
  categoryId: 'food',
  note: 'Dinner out',
  createdAt: 1,
  updatedAt: 1,
);
final snackTx = Tx(
  id: 'snack-tx',
  type: TxType.expense,
  date: today,
  accountId: 'cash',
  amount: 500,
  categoryId: 'food',
  note: 'Snack',
  createdAt: 2,
  updatedAt: 2,
);
const alex = SharedParty(id: 'alex', name: 'Alex', kind: PartyKind.person);
final dinner = SharedSnapshot(
  parties: const [alex],
  items: [
    SharedItem(
      id: 'dinner',
      title: 'Dinner',
      kind: SharedKind.bill,
      date: today,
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
    String route = 'personal-spending',
    bool hidden = false,
    bool tall = true,
  }) async {
    if (tall) {
      // Every section on screen at once (list rows are built lazily).
      t.view.physicalSize = const Size(1080, 4800);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }
    await host.boot(
      t,
      route: route,
      hidden: hidden,
      withShared: true,
      accounts: [cash],
      categories: [food],
      txs: [dinnerTx, snackTx],
      budgets: const [
        Budget(id: 'total', categoryId: null, amount: 50000, sortOrder: 0),
      ],
      seed: () => host.db.transaction(() => SharedStore(host.db).put(dinner)),
    );
    await host.settle(t);
  }

  Future<void> tapText(WidgetTester t, String text) async {
    final finder = find.text(text).last;
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await host.settle(t);
  }

  /// The amount [amount] shown in the list row titled [label].
  Finder inRow(String label, String amount) => find.descendant(
    of: find.byWidgetPredicate((w) => w is OrbitListRow && w.headline == label),
    matching: find.text(amount),
  );

  testWidgets('own share only: one sentence, breakdown, totals, budget comparison and entries', (t) async {
    await boot(t);
    expect(find.text('What you spent yourself; money you lent or got back is not spending.'), findsOneWidget);
    expect(find.text('You paid for shared bills'), findsOneWidget);
    expect(find.text('Your share'), findsOneWidget);
    expect(find.text('Owed to you now'), findsOneWidget);
    expect(inRow('Personal spending', '₹65.00'), findsOneWidget);
    expect(inRow('Earnings', '₹0.00'), findsOneWidget);
    expect(inRow('Total budget', '₹65.00'), findsOneWidget);
    expect(inRow('Total budget', 'of ₹500.00'), findsOneWidget);
    expect(inRow('Dinner out', '₹60.00'), findsOneWidget); // dinner at own share
    expect(inRow('Snack', '₹5.00'), findsOneWidget);
    expect(find.text('₹100.00'), findsNothing);
  });

  testWidgets('a shared 0.3 entry opens it in Older records; an ordinary entry opens the editor', (t) async {
    await boot(t);
    await tapText(t, 'Dinner out');
    expect(find.text('Full bill'), findsOneWidget);
    expect(find.text('Dinner'), findsOneWidget); // item title
    expect(find.text('Edit title / note'), findsNothing); // read-only (D4)
    // Back returns from the item to the Older records list before leaving it.
    await host.nav.key.currentState!.maybePop();
    await host.settle(t);
    expect(find.text('Older records'), findsOneWidget);
    expect(find.text('Share expense'), findsNothing);
    await host.nav.key.currentState!.maybePop();
    await host.settle(t);
    await tapText(t, 'Snack');
    expect(find.text('Destination: edit/snack-tx'), findsOneWidget);
  });

  testWidgets('month navigation is kept per route and empty months say so', (t) async {
    await boot(t);
    final now = YearMonth.from(LocalDate.today());
    expect(find.text(now.toString()), findsOneWidget);
    await t.tap(find.byTooltip('Previous month'));
    await host.settle(t);
    expect(find.text(now.minusMonths(1).toString()), findsOneWidget);
    expect(inRow('Personal spending', '₹0.00'), findsOneWidget);
    expect(find.text('No personal spending or earnings in this period.'), findsOneWidget);
    final recordExpense = find.text('Record expense');
    await t.ensureVisible(recordExpense);
    await tapText(t, 'Record expense');
    final destination = Uri.parse(host.nav.current);
    expect(destination.path, 'edit/new');
    expect(destination.queryParameters['type'], 'expense');
    expect(destination.queryParameters['preset'], startsWith('day:'));
    await host.nav.key.currentState!.maybePop();
    await host.settle(t);
    await t.ensureVisible(find.byTooltip('Next month'));
    await t.tap(find.byTooltip('Next month'));
    await host.settle(t);
    await t.tap(find.byTooltip('Next month'));
    await host.settle(t);
    expect(find.text(now.plusMonths(1).toString()), findsOneWidget);
  });

  testWidgets('damaged shared rows make the report unavailable, never full-price totals', (t) async {
    await boot(t);
    await t.runAsync(
      () => host.db
          .into(host.db.sharedRecords)
          .insertOnConflictUpdate(const SharedRecordRow(recordKey: 'party:bad', json: '{}').toCompanion(false)),
    );
    await host.settle(t);
    expect(find.text('Personal spending is unavailable until shared records are reviewed.'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
  });

  testWidgets('hidden amounts are masked', (t) async {
    await boot(t, hidden: true);
    expect(inRow('Personal spending', AmountPrivacy.placeholder), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
  });

  testWidgets('360dp at 3x text with the backup banner lays out', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    host.backup.value = const AutoBackupStatus(
      configured: true,
      lastError: 'synthetic failure',
    );
    await boot(t, tall: false);
    expect(t.takeException(), isNull);
    await t.dragUntilVisible(
      find.text('Snack'),
      find.byKey(const PageStorageKey('personal-spending')),
      const Offset(0, -200),
    );
    expect(t.takeException(), isNull);
  });
}
