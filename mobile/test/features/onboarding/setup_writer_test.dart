// F8 PLAN §2, §12: setup shows only on an empty ledger, writes each step idempotently, never duplicates,
// and refuses to change the currency once there is data. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/onboarding/data/setup_writer.dart';
import 'package:orbit/features/onboarding/domain/setup_presets.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../support/ledger_fixture.dart';

const _empty = OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  txs: [],
  recurring: [],
  currencies: [Currency(code: 'INR', name: 'Indian Rupee', symbol: '₹', rate: 1, main: true)],
);

void main() {
  test('decision: resume partial setup with data, but skip upgrades and restored ledgers', () {
    final empty = LedgerView(loaded: true);
    final progress = SetupProgress.start().advance(SetupStep.features);
    expect(setupDecision(ledger: empty), SetupDecision.show);
    final withAccount = LedgerView(accounts: const [Fx.cash], loaded: true);
    expect(setupDecision(ledger: withAccount), SetupDecision.markDone);
    expect(setupDecision(ledger: withAccount, progress: progress), SetupDecision.show);
    expect(setupDecision(ledger: empty, progress: progress, restored: true), SetupDecision.markDone);
    final systemOnly = LedgerView(
      categories: const [
        Category(
          id: SystemCategories.unaccountedExpense,
          name: 'Unaccounted',
          type: TxType.expense,
          parentId: null,
          sortOrder: 0,
          archived: false,
        ),
      ],
      loaded: true,
    );
    expect(ledgerIsEmpty(systemOnly), isTrue, reason: "Orbit's own categories are not the person's data");
  });

  group('writer', () {
    late TestLedger t;
    setUp(() async => t = await TestLedger.open(data: _empty));
    tearDown(() async => t.close());

    test('full pass: currency, grouping, accounts with balances, categories, modules; repeat adds nothing', () async {
      final w = SetupWriter(t.store, SetupProgress.start());
      expect(await w.currency(currencyChoice('EUR')!), isNull);
      await t.settle();
      expect(t.store.state.mainCurrency, 'EUR');
      expect(t.store.state.currencies.map((c) => c.code), ['EUR']);
      await w.grouping(Settings.groupingThousands);
      final chosen = [
        (preset: accountPresets[0], name: 'Bank account', openingMinor: 150000),
        (preset: accountPresets[1], name: 'Cash', openingMinor: 0),
      ];
      await w.accounts(chosen);
      await t.settle();
      await w.categories(CategorySet.starter);
      await w.modules('investments:off');
      await t.settle();
      final s = t.store.state;
      expect(s.groups.map((g) => g.kind).toSet(), accountPresets.map((p) => p.kind).toSet());
      expect(s.liveAccounts.map((a) => a.name), containsAll(['Bank account', 'Cash']));
      expect(s.liveAccounts.every((a) => a.currency == 'EUR'), isTrue);
      final bank = s.liveAccounts.firstWhere((a) => a.name == 'Bank account');
      expect(s.balances[bank.id], 150000);
      final own = s.categories.where((c) => !c.isSystem).toList();
      expect(own.where((c) => c.parentId == null && c.type == TxType.expense).length, starterExpense.length);
      expect(own.where((c) => c.type == TxType.income).length, starterIncome.length);
      expect(s.settings.digitGrouping, Settings.groupingThousands);
      expect(s.settings.modules, 'investments:off');

      // Back then Continue again: nothing doubles.
      await w.accounts(chosen);
      await w.categories(CategorySet.starter);
      await w.presetGroups();
      await t.settle();
      expect(t.store.state.liveAccounts.length, 2);
      expect(t.store.state.categories.where((c) => !c.isSystem).length, own.length);
      expect(t.store.state.groups.length, accountPresets.length);
    });

    test('revisiting accounts revises their opening balances and preserves independent entries', () async {
      final progress = SetupProgress.start();
      final w = SetupWriter(t.store, progress);
      final bank = accountPresets[0], cash = accountPresets[1];
      final original = (preset: bank, name: 'Bank account', openingMinor: 150000);
      final edited = (preset: bank, name: 'Checking', openingMinor: 120000);
      expect(await w.accounts([original, (preset: cash, name: 'Cash', openingMinor: 100)]), isNull);

      final restored = SetupProgress.decode(progress.encode())!;
      final revisited = SetupWriter(t.store, restored);
      expect(await revisited.accounts([edited]), isNull);
      final bankId = progress.accountId(bank.kind);
      final opening = (await t.storedTxs()).single;
      expect(opening.id, progress.openingId(bank.kind));
      expect(opening.isOpeningBalance, isTrue);
      expect(opening.amount, 120000);
      expect(t.store.state.liveAccounts.single.name, 'Checking');

      await t.dao.upsertCategory(Fx.food);
      await t.dao.upsertTx(Fx.tx('purchase', account: bankId));
      await t.settle();
      expect(await revisited.accounts([]), isNull);
      expect(t.store.state.liveAccounts.single.id, bankId);
      expect((await t.storedTxs()).map((tx) => tx.id), containsAll([opening.id, 'purchase']));
    });

    test('switching category sets keeps referenced and independently added categories', () async {
      final progress = SetupProgress.start();
      final w = SetupWriter(t.store, progress);
      expect(await w.accounts([(preset: accountPresets[0], name: 'Bank', openingMinor: 0)]), isNull);
      expect(await w.categories(CategorySet.starter), isNull);
      final groceries = progress.categoryId(TxType.expense, 'Food', 'Groceries');
      final food = progress.categoryId(TxType.expense, null, 'Food');
      final bank = t.store.state.liveAccounts.single.id;
      await t.dao.upsertTx(Fx.tx('purchase', account: bank, category: groceries));
      await t.dao.upsertCategory(Fx.food.copyWith(name: 'Custom'));
      await t.settle();

      expect(await w.categories(CategorySet.detailed), isNull);
      expect(t.store.state.categories.map((c) => c.name), contains('Coffee & snacks'));
      expect(await w.categories(CategorySet.none), isNull);
      expect(t.store.state.categories.where((c) => !c.isSystem).map((c) => c.id).toSet(), {
        groceries,
        food,
        Fx.food.id,
      });
    });

    test('the currency cannot change once an account exists', () async {
      final w = SetupWriter(t.store, SetupProgress.start());
      await w.accounts([(preset: accountPresets[1], name: 'Cash', openingMinor: 0)]);
      await t.settle();
      expect(await w.currency(currencyChoice('USD')!), contains('only before'));
      await t.settle();
      expect(t.store.state.mainCurrency, 'INR');
    });

    test('finish marks setup done on this phone only', () async {
      final progress = SetupProgress.start();
      final writer = SetupWriter(t.store, progress);
      await writer.saveProgress(progress.advance(SetupStep.done));
      expect(SetupProgress.decode(await t.runtime.settingsStore.setupProgress())?.step, SetupStep.done);
      expect(t.store.state.settings.toPrefs().keys, isNot(contains('setupProgress')));
      await writer.finish();
      expect(await t.runtime.settingsStore.setupDone(), isTrue);
      expect(await t.runtime.settingsStore.setupProgress(), isNull);
      expect(t.store.state.settings.toPrefs().keys, isNot(contains('setupDone')));
    });
  });

  test('presets: two-decimal region-neutral data, region suggestions resolve', () {
    expect(currencyChoices.map((c) => c.code).toSet().length, currencyChoices.length);
    for (final r in ['DE', 'US', 'IN', 'GB', 'SG']) {
      expect(currencyChoice(currencyForRegion(r)!), isNotNull, reason: r);
    }
    expect(currencyForRegion('XX'), isNull);
    expect(suggestedGrouping('INR'), Settings.groupingIndian);
    expect(suggestedGrouping('EUR'), Settings.groupingThousands);
  });
}
