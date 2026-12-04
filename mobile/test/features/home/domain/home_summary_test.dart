import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/home/domain/home_summary.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

Account cardAccount(
  String id, {
  String currency = 'INR',
  bool hidden = false,
  bool deleted = false,
  bool isCard = true,
}) => Account(
  id: id,
  name: 'Card',
  groupId: 'g',
  currency: currency,
  hidden: hidden,
  sortOrder: 0,
  statementDay: 1,
  paymentDay: isCard ? 20 : null,
  deleted: deleted,
);

void main() {
  test('Cards to pay uses billed payable, excludes current spending, hidden and deleted cards', () {
    final now = LocalDate.today().startOfDayEpochMs;
    final ledger = LedgerView(
      accounts: [
        cardAccount('card'),
        cardAccount('hidden', hidden: true),
        cardAccount('deleted', deleted: true),
        cardAccount('credit'),
        cardAccount('cash', isCard: false),
      ],
      balances: const {
        'card': -12500,
        'hidden': -90000,
        'deleted': -80000,
        'credit': 20000,
        'cash': -30000,
      },
      txs: [
        Tx(
          id: 'current',
          type: TxType.expense,
          date: now,
          accountId: 'card',
          amount: 2500,
          createdAt: 1,
          updatedAt: 1,
        ),
      ],
    );
    expect(homeCardsToPay(ledger), 10000);
    expect(homeCardsToPay(LedgerView()), 0);
  });

  test('Cards to pay uses the main currency and checked addition', () {
    final ledger = LedgerView(
      accounts: [
        cardAccount('card'),
        cardAccount('usd', currency: 'USD'),
      ],
      currencies: const [
        Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true),
        Currency(
          code: 'USD',
          name: 'Dollar',
          symbol: r'$',
          rate: 80,
          main: false,
        ),
      ],
      balances: const {'card': -1000, 'usd': -100},
    );
    expect(homeCardsToPay(ledger), 9000);
    expect(
      () => homeCardsToPay(
        LedgerView(
          accounts: [cardAccount('card'), cardAccount('other')],
          balances: const {'card': -9223372036854775807, 'other': -1},
        ),
      ),
      throwsA(isA<Exception>()),
    );
  });
}
