// Ported from InvestmentLedgerTest.kt. Synthetic money and linked-entry validation.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/investments/domain/investment_guard.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

import '../fixture.dart';

void main() {
  late Fixture f;
  setUp(() => f = Fixture());
  TradeDraft buy(int at, String q, String price, [int fee = 0]) => Fixture.units(TradeSide.buy, at, q, price, fee: fee);
  TradeDraft sell(int at, String q, String price, [int fee = 0]) =>
      Fixture.units(TradeSide.sell, at, q, price, fee: fee);
  test('plan example end to end', () {
    final (s, data) = f.run([
      buy(1, '10', '100', 500),
      buy(2, '10', '200'),
      sell(3, '10', '300', 1000),
    ]);
    expect(InvestmentLedger.validate(s, data), isEmpty);
    expect(balances(data.txs)['wallet'], -1500);
    expect(balances(data.txs)['stocks'], 200000);
    final sale = s.trades.singleWhere((t) => t.side == TradeSide.sell);
    Tx leg(PostingRole role) => data.txs.singleWhere(
      (t) => t.id == sale.legs.singleWhere((l) => l.role == role).txId,
    );
    expect(leg(PostingRole.realisedGain).amount, 200000);
    expect(leg(PostingRole.realisedGain).categoryId, 'gain');
    expect(leg(PostingRole.sellCharges).categoryId, 'fees');
  });
  test('oversell is refused', () {
    final st = f.run([buy(1, '5', '100')]);
    expect(
      InvestmentLedger.planTrade(st.$1, st.$2, sell(2, '6', '100'), f.ids, 0),
      isA<PlanFailed>(),
    );
  });
  test(
    'fractional shares are refused',
    () => expect(
      InvestmentLedger.planTrade(
        f.empty,
        f.data,
        buy(1, '1.5', '100'),
        f.ids,
        0,
      ),
      isA<PlanFailed>(),
    ),
  );
  test(
    'same-time trades get increasing sequences',
    () => expect(
      f.run([buy(5, '1', '10'), buy(5, '1', '20')]).$1.trades.map((t) => t.seq),
      [0, 1],
    ),
  );
  test('edited and missing legs are detected', () {
    final (s, data) = f.run([buy(1, '10', '100')]);
    final id = s.trades.single.legs.single.txId;
    expect(
      InvestmentLedger.validate(
        s,
        data.copyWith(
          txs: [
            for (final t in data.txs) t.id == id ? t.copyWith(amount: t.amount + 1) : t,
          ],
        ),
      ),
      isNotEmpty,
    );
    expect(
      InvestmentLedger.validate(
        s,
        data.copyWith(txs: data.txs.where((t) => t.id != id).toList()),
      ),
      isNotEmpty,
    );
  });
  test('non-INR mapped account is refused', () {
    expect(
      InvestmentLedger.validate(
        f.empty,
        f.data.copyWith(
          accounts: [
            for (final a in f.data.accounts) a.id == 'stocks' ? a.copyWith(currency: 'USD') : a,
          ],
        ),
      ),
      isNotEmpty,
    );
  });
  test('purchase needed by a later sale cannot be trashed', () {
    final st = f.run([buy(1, '10', '100'), sell(2, '10', '150')]);
    expect(
      InvestmentLedger.planTrash(st.$1, st.$2, st.$1.trades.first.id),
      isA<PlanFailed>(),
    );
  });
  test('delete and restore preserve a whole trade', () {
    final st = f.run([buy(1, '10', '100'), sell(2, '4', '150')]);
    final sale = st.$1.trades.last;
    final trash = InvestmentLedger.planTrash(st.$1, st.$2, sale.id) as PlanOk;
    expect(trash.trashTxIds.toSet(), sale.legs.map((l) => l.txId).toSet());
    final bin = st.$2.txs.where((t) => trash.trashTxIds.contains(t.id)).toList();
    final after = f.apply(st, trash);
    expect(InvestmentLedger.validate(after.$1, after.$2), isEmpty);
    expect(balances(after.$2.txs)['stocks'], 100000);
    final restore = InvestmentLedger.planRestore(
      after.$1,
      after.$2,
      sale.id,
      bin,
    ) as PlanOk;
    expect(restore.restoreTxIds.toSet(), sale.legs.map((l) => l.txId).toSet());
    expect(
      InvestmentLedger.planRestore(
        after.$1,
        after.$2,
        sale.id,
        bin.skip(1).toList(),
      ),
      isA<PlanFailed>(),
    );
  });
  test('restore is blocked if it would oversell', () {
    var st = f.run([buy(1, '10', '100'), sell(2, '4', '150')]);
    final sale = st.$1.trades.last;
    final trash = InvestmentLedger.planTrash(st.$1, st.$2, sale.id) as PlanOk;
    final bin = st.$2.txs.where((t) => trash.trashTxIds.contains(t.id)).toList();
    st = f.trade(f.apply(st, trash), sell(3, '10', '150'));
    expect(
      InvestmentLedger.planRestore(st.$1, st.$2, sale.id, bin),
      isA<PlanFailed>(),
    );
  });
  test('amount-mode fund requires PnL on redemption', () {
    final st = f.run([
      const TradeDraft(
        instrumentId: 'f',
        side: TradeSide.buy,
        at: 1,
        amountPaise: 500000,
      ),
      const TradeDraft(
        instrumentId: 'f',
        side: TradeSide.sell,
        at: 2,
        amountPaise: 300000,
        brokerPnlPaise: 50000,
      ),
    ]);
    expect(InvestmentLedger.validate(st.$1, st.$2), isEmpty);
    expect(balances(st.$2.txs)['mf'], 250000);
    expect(
      InvestmentLedger.planTrade(
        st.$1,
        st.$2,
        const TradeDraft(
          instrumentId: 'f',
          side: TradeSide.sell,
          at: 3,
          amountPaise: 1,
        ),
        f.ids,
        0,
      ),
      isA<PlanFailed>(),
    );
  });
  test(
    'entry and bulk guards permit notes and tags but preserve financial fields',
    () async {
      final (s, data) = f.run([buy(1, '10', '100')]);
      final leg = data.txs.single;
      Future<Tx?> current(String id) async => data.txs.where((t) => t.id == id).firstOrNull;
      expect(
        await InvestmentGuard.issue(
          s,
          SingleEntry(leg.copyWith(note: 'renamed')),
          current,
        ),
        isNull,
      );
      expect(
        await InvestmentGuard.issue(
          s,
          SingleEntry(leg.copyWith(amount: 1)),
          current,
        ),
        InvestmentGuard.message,
      );
      expect(
        await InvestmentGuard.issue(
          s,
          SingleEntry(leg.copyWith(date: 99)),
          current,
        ),
        InvestmentGuard.message,
      );
      const other = Tx(
        id: 'o',
        type: TxType.expense,
        date: 1,
        accountId: 'wallet',
        amount: 5,
        createdAt: 0,
        updatedAt: 0,
      );
      expect(
        await InvestmentGuard.issue(s, const SingleEntry(other), current),
        isNull,
      );
      expect(
        await InvestmentGuard.issue(s, TransferEntry(leg, null), current),
        isNull,
      );
      expect(
        await InvestmentGuard.issue(s, TransferEntry(leg, 1), current),
        InvestmentGuard.message,
      );
      expect(
        await InvestmentGuard.issue(s, InstallmentEntry(leg, 3), current),
        InvestmentGuard.message,
      );
      expect(
        await InvestmentGuard.bulkIssue(s, [
          leg.copyWith(accountId: 'mf'),
        ], current),
        InvestmentGuard.message,
      );
      expect(
        await InvestmentGuard.bulkIssue(s, [leg.copyWith(tags: 't')], current),
        isNull,
      );
    },
  );
  test('guard protects trash, restore and partial purge', () {
    final st = f.run([buy(1, '10', '100', 500), sell(2, '4', '150')]);
    expect(
      InvestmentGuard.trashIssue(st.$1, [st.$1.trades.first.legs.first.txId]),
      InvestmentGuard.deleteMessage,
    );
    final sale = st.$1.trades.last;
    final after = f.apply(
      st,
      InvestmentLedger.planTrash(st.$1, st.$2, sale.id),
    );
    final ids = sale.legs.map((l) => l.txId).toList();
    expect(
      InvestmentGuard.restoreIssue(after.$1, ids.take(1)),
      InvestmentGuard.restoreMessage,
    );
    expect(InvestmentGuard.purge(after.$1, ids.take(1)), isA<PurgeRefused>());
    expect((InvestmentGuard.purge(after.$1, ids) as PurgeOk).tradeIds, [
      sale.id,
    ]);
  });
  test('guard protects mapped accounts and categories', () {
    expect(
      InvestmentGuard.accountIssue(f.empty, [Fixture.account('stocks', 'USD')]),
      InvestmentGuard.accountMessage,
    );
    expect(
      InvestmentGuard.accountIssue(f.empty, [
        Fixture.account('unmapped', 'USD'),
      ]),
      isNull,
    );
    expect(InvestmentGuard.usesCategory(f.empty, 'fees'), isTrue);
  });
  test(
    'generated note does not expose price',
    () => expect(
      f.run([buy(1, '10', '123.45')]).$2.txs.every((t) => t.note == 'Example | 10'),
      isTrue,
    ),
  );
  test('guard messages fit a two-line toast', () {
    for (final m in [
      InvestmentGuard.message,
      InvestmentGuard.deleteMessage,
      InvestmentGuard.restoreMessage,
      InvestmentGuard.purgeMessage,
      InvestmentGuard.accountMessage,
    ]) {
      expect(m.length, lessThanOrEqualTo(67));
    }
  });
}
