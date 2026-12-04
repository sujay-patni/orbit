import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/domain/account_migration.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/platform_setup.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// 0.6 investments rework: platform accounts (PLAN R.3 A–B, R.13) and the one-time update (R.4). Synthetic
/// data shaped like the owner's description only; no real names beyond the platforms the owner named.
void main() {
  var n = 0;
  String ids() => 'new${n++}';
  final day = LocalDate(2026, 11, 1).startOfDayEpochMs;

  Account acc(String id, String name, String group) =>
      Account(id: id, name: name, groupId: group, currency: 'INR', hidden: false, sortOrder: 0);

  OrbitData ledger({List<AccountGroup>? groups, List<Account>? accounts, List<Tx> txs = const []}) => OrbitData(
    groups:
        groups ??
        const [
          AccountGroup(id: 'g-bank', name: 'Accounts', kind: GroupKind.bank, sortOrder: 0),
          AccountGroup(id: 'g-inv', name: 'Investments', kind: GroupKind.investment, sortOrder: 1),
        ],
    accounts: accounts ?? [acc('bank', 'Demo Bank', 'g-bank')],
    categories: const [],
    txs: txs,
    recurring: const [],
    currencies: const [Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true)],
  );

  group('platform setup', () {
    test('a new platform creates its Stocks and Mutual funds accounts in Investments; only the bank is chosen', () {
      final (plan, failed) = PlatformSetup.plan(
        const InvestmentSnapshot(),
        ledger(),
        const PlatformSetupDraft(name: ' Groww ', stocks: true, funds: true, fundingAccountId: 'bank'),
        ids,
      );
      expect(failed, isNull);
      expect(plan!.newGroup, isNull);
      expect(plan.newAccounts.map((a) => a.name), ['Groww · Stocks', 'Groww · Mutual funds']);
      expect(plan.newAccounts.every((a) => a.groupId == 'g-inv' && a.currency == 'INR'), isTrue);
      final p = plan.platform;
      expect(p.name, 'Groww');
      expect(p.fundingAccountId, 'bank');
      expect(p.stocksAccountId, plan.newAccounts[0].id);
      expect(p.mfAccountId, plan.newAccounts[1].id);
      expect(p.ipoAccountId, isNull, reason: 'an IPO account only when IPOs are ticked');
    });

    test('with no investment group, one named Investments is created; ticking IPOs adds "· IPO"', () {
      final (plan, _) = PlatformSetup.plan(
        const InvestmentSnapshot(),
        ledger(
          groups: const [AccountGroup(id: 'g-bank', name: 'Accounts', kind: GroupKind.bank, sortOrder: 0)],
        ),
        const PlatformSetupDraft(name: 'AngelOne', stocks: true, funds: false, ipos: true, fundingAccountId: 'bank'),
        ids,
      );
      expect(plan!.newGroup?.name, 'Investments');
      expect(plan.newGroup?.kind, GroupKind.investment);
      expect(plan.newAccounts.map((a) => a.name), ['AngelOne · Stocks', 'AngelOne · IPO']);
    });

    test('a default account is required, and at least one type', () {
      expect(
        PlatformSetup.plan(
          const InvestmentSnapshot(),
          ledger(),
          const PlatformSetupDraft(name: 'X', stocks: true, funds: false, fundingAccountId: null),
          ids,
        ).$2,
        'Choose the default account for trades',
      );
      expect(
        PlatformSetup.plan(
          const InvestmentSnapshot(),
          ledger(),
          const PlatformSetupDraft(name: 'X', stocks: false, funds: false, fundingAccountId: 'bank'),
          ids,
        ).$2,
        isNotNull,
      );
    });

    test('editing keeps linked accounts, adds a type later, and renames accounts that follow the name', () {
      final d = ledger(accounts: [acc('bank', 'Demo Bank', 'g-bank'), acc('s', 'Groww · Stocks', 'g-inv')]);
      const p = Platform(id: 'p', name: 'Groww', fundingAccountId: 'bank', stocksAccountId: 's');
      final (plan, _) = PlatformSetup.plan(
        const InvestmentSnapshot(platforms: [p]),
        d,
        const PlatformSetupDraft(id: 'p', name: 'Groww Pro', stocks: true, funds: true, fundingAccountId: 'bank'),
        ids,
      );
      expect(plan!.platform.stocksAccountId, 's');
      expect(plan.newAccounts.single.name, 'Groww Pro · Mutual funds');
      expect(plan.renamed.single.name, 'Groww Pro · Stocks');
    });

    test('a type with holdings cannot be unticked', () {
      const p = Platform(id: 'p', name: 'G', fundingAccountId: 'bank', stocksAccountId: 's', mfAccountId: 'm');
      const i = Instrument(id: 'i', platformId: 'p', name: 'Fund', kind: AssetKind.mf, mode: HoldingMode.amount);
      final (_, failed) = PlatformSetup.plan(
        const InvestmentSnapshot(platforms: [p], instruments: [i]),
        ledger(),
        const PlatformSetupDraft(id: 'p', name: 'G', stocks: true, funds: false, fundingAccountId: 'bank'),
        ids,
      );
      expect(failed, contains('Mutual funds are held here'));
    });
  });

  group('one-time account update', () {
    // Synthetic, shaped like the owner's description: Groww (Stocks, MF), AngelOne (Stocks AngelOne,
    // MF Angel One) and PF Fund linked as AngelOne's other-holdings account with contributions.
    final accounts = [
      acc('bank', 'Demo Bank', 'g-bank'),
      acc('s1', 'Stocks', 'g-inv'),
      acc('m1', 'MF', 'g-inv'),
      acc('s2', 'Stocks AngelOne', 'g-bank'),
      acc('m2', 'MF Angel One', 'g-inv'),
      acc('pf', 'PF Fund', 'g-inv'),
    ];
    const groww = Platform(
      id: 'groww',
      name: 'Groww',
      fundingAccountId: 'bank',
      stocksAccountId: 's1',
      mfAccountId: 'm1',
    );
    const angel = Platform(
      id: 'angel',
      name: 'AngelOne',
      fundingAccountId: 'bank',
      stocksAccountId: 's2',
      mfAccountId: 'm2',
      otherAccountId: 'pf',
    );
    const pf = Instrument(id: 'pf-h', platformId: 'angel', name: 'PF', kind: AssetKind.other, mode: HoldingMode.amount);
    final contribution = Tx(
      id: 'c1',
      type: TxType.income,
      date: day,
      accountId: 'pf',
      amount: 500000,
      categoryId: 'salary',
      note: 'PF',
      createdAt: 0,
      updatedAt: 0,
    );
    final pfTrade = Trade(
      id: 't-pf',
      instrumentId: 'pf-h',
      side: TradeSide.buy,
      at: day,
      seq: 0,
      quantity: null,
      price: null,
      grossPaise: 500000,
      chargesPaise: 0,
      cashAccountId: 'pf',
      origin: TradeOrigin.converted,
      legs: const [LegLink(PostingRole.contribution, 'c1')],
    );
    final s = InvestmentSnapshot(
      platforms: const [groww, angel],
      instruments: const [pf],
      trades: [pfTrade],
      conversions: const [
        ConversionBatch(id: 'cv', at: 0, platformId: 'angel', tradeIds: ['t-pf'], instrumentIds: ['pf-h']),
      ],
    );
    final d = ledger(accounts: accounts, txs: [contribution]);

    test('the owner-shaped data gives exactly the approved preview and validates', () {
      expect(InvestmentLedger.validate(s, d), isEmpty, reason: 'fixture is valid before');
      final (plan, failed) = AccountMigration.plan(s, d, ids);
      expect(failed, isNull);
      expect(
        [for (final r in plan!.renames) '${r.from} → ${r.to}'],
        [
          'Stocks → Groww · Stocks',
          'MF → Groww · Mutual funds',
          'Stocks AngelOne → AngelOne · Stocks',
          'MF Angel One → AngelOne · Mutual funds',
        ],
      );
      expect(plan.unlinked, ['PF Fund']);
      expect(plan.detachedEntries, 1);
      expect(plan.removedPlatforms, isEmpty);
      expect(plan.accounts.firstWhere((a) => a.id == 's2').groupId, 'g-inv', reason: 'moved into Investments');
      final angelAfter = plan.snapshot.platforms.firstWhere((p) => p.id == 'angel');
      expect(angelAfter.otherAccountId, isNull);
      expect(plan.snapshot.instruments, isEmpty);
      expect(plan.snapshot.trades, isEmpty);
      expect(plan.snapshot.conversions, isEmpty);
      expect(plan.accounts.any((a) => a.id == 'pf' && a.name != 'PF Fund'), isFalse, reason: 'PF Fund keeps its name');
    });

    test('no ledger entry changes, and running it again finds nothing to do', () {
      final (plan, _) = AccountMigration.plan(s, d, ids);
      final after = d.copyWith(
        accounts: [for (final a in d.accounts) plan!.accounts.where((x) => x.id == a.id).firstOrNull ?? a],
      );
      expect(after.txs, d.txs);
      final (again, failed) = AccountMigration.plan(plan!.snapshot, after, ids);
      expect(failed, isNull);
      expect(again!.hasChanges, isFalse);
    });

    test('a platform whose only link was the PF account is removed', () {
      const pfOnly = Platform(
        id: 'pf-p',
        name: 'PF',
        fundingAccountId: null,
        stocksAccountId: null,
        otherAccountId: 'pf',
      );
      final (plan, _) = AccountMigration.plan(
        InvestmentSnapshot(
          platforms: const [groww, pfOnly],
          instruments: const [
            Instrument(id: 'pf-h', platformId: 'pf-p', name: 'PF', kind: AssetKind.other, mode: HoldingMode.amount),
          ],
          trades: [pfTrade],
          conversions: const [
            ConversionBatch(id: 'cv', at: 0, platformId: 'pf-p', tradeIds: ['t-pf'], instrumentIds: ['pf-h']),
          ],
        ),
        d,
        ids,
      );
      expect(plan!.removedPlatforms, ['PF']);
      expect(plan.snapshot.platforms.map((p) => p.id), ['groww']);
    });

    test('an account linked by two platforms is reported, not renamed', () {
      const other = Platform(id: 'o', name: 'Other', fundingAccountId: 'bank', stocksAccountId: 's1');
      final (plan, _) = AccountMigration.plan(const InvestmentSnapshot(platforms: [groww, other]), d, ids);
      expect(plan!.renames.any((r) => r.from == 'Stocks'), isFalse);
      expect(plan.warnings.single, contains('more than one platform'));
    });
  });
}
