import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

typedef Book = (InvestmentSnapshot, OrbitData);

// A synthetic ledger fixture that applies plans with database upsert semantics.
class Fixture {
  int nextId = 0;
  String ids() => 'id${nextId++}';
  static Account account(String id, [String currency = 'INR']) => Account(
    id: id,
    name: id,
    groupId: 'g',
    currency: currency,
    hidden: false,
    sortOrder: 0,
  );
  final data = OrbitData(
    groups: const [
      AccountGroup(id: 'g', name: 'G', kind: GroupKind.bank, sortOrder: 0),
    ],
    accounts: [
      'wallet',
      'bank',
      'other',
      'stocks',
      'mf',
      'ipo',
    ].map(account).toList(),
    categories: const [
      Category(
        id: 'fees',
        name: 'Fees',
        type: TxType.expense,
        parentId: null,
        sortOrder: 0,
        archived: false,
      ),
      Category(
        id: 'gain',
        name: 'Gain',
        type: TxType.income,
        parentId: null,
        sortOrder: 0,
        archived: false,
      ),
      Category(
        id: 'loss',
        name: 'Loss',
        type: TxType.expense,
        parentId: null,
        sortOrder: 0,
        archived: false,
      ),
    ],
    txs: const [],
    recurring: const [],
    currencies: const [
      Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true),
    ],
  );
  static const platform = Platform(
    id: 'p',
    name: 'Broker',
    fundingAccountId: 'wallet',
    stocksAccountId: 'stocks',
    mfAccountId: 'mf',
    ipoAccountId: 'ipo',
    chargesCategoryId: 'fees',
    gainCategoryId: 'gain',
    lossCategoryId: 'loss',
  );
  static const stock = Instrument(
    id: 'x',
    platformId: 'p',
    name: 'Example',
    kind: AssetKind.stock,
    mode: HoldingMode.units,
  );
  static const fund = Instrument(
    id: 'f',
    platformId: 'p',
    name: 'Fund',
    kind: AssetKind.mf,
    mode: HoldingMode.amount,
  );
  InvestmentSnapshot get empty => const InvestmentSnapshot(
    platforms: [platform],
    instruments: [stock, fund],
  );
  Book get initial => (empty, data);

  Book apply(Book state, Plan? plan) {
    if (plan is! PlanOk) {
      throw StateError(
        'Expected valid plan: ${plan is PlanFailed ? plan.reason : plan}',
      );
    }
    final gone = {
      ...plan.deleteTxIds,
      ...plan.trashTxIds,
      ...plan.upsertTxs.map((t) => t.id),
    };
    return (
      plan.snapshot,
      state.$2.copyWith(
        txs: [
          ...state.$2.txs.where((t) => !gone.contains(t.id)),
          ...plan.upsertTxs,
        ],
      ),
    );
  }

  Book trade(Book state, TradeDraft draft) => apply(
    state,
    InvestmentLedger.planTrade(state.$1, state.$2, draft, ids, 0),
  );
  Book run(List<TradeDraft> drafts) => drafts.fold(initial, trade);
  static TradeDraft units(
    TradeSide side,
    int at,
    String quantity,
    String price, {
    int fee = 0,
    String? cash,
  }) => TradeDraft(
    instrumentId: 'x',
    side: side,
    at: at,
    quantity: ExactDecimal.parse(quantity),
    price: ExactDecimal.parse(price),
    charges: ChargesAmount(fee),
    cashAccountId: cash,
  );
}
