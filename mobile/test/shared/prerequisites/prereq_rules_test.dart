import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';

const _bankGroup = AccountGroup(id: 'gb', name: 'Accounts', kind: GroupKind.bank, sortOrder: 0);
const _invGroup = AccountGroup(id: 'gi', name: 'Investments', kind: GroupKind.investment, sortOrder: 1);
const _cardGroup = AccountGroup(id: 'gc', name: 'Card', kind: GroupKind.card, sortOrder: 2);

Account _acc(String id, String group, {String currency = 'EUR', bool hidden = false, bool deleted = false}) => Account(
  id: id,
  name: id,
  groupId: group,
  currency: currency,
  hidden: hidden,
  sortOrder: 0,
  deleted: deleted,
);

const _food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 1, archived: false);

LedgerView _ledger({List<Account> accounts = const [], List<Category> categories = const []}) => LedgerView(
  groups: const [_bankGroup, _invGroup, _cardGroup],
  accounts: accounts,
  categories: categories,
  loaded: true,
);

void main() {
  List<Need> missing(OrbitFeature f, PrereqFacts facts) => [for (final p in PrereqRules.missing(f, facts)) p.need];

  test('empty dataset: expense needs an account then a category, in order', () {
    final facts = PrereqFacts(ledger: _ledger());
    expect(missing(OrbitFeature.addExpense, facts), [const Need.account(), const Need.category(TxType.expense)]);
    expect(PrereqRules.missing(OrbitFeature.addExpense, facts).first.missingText, 'You need an account first.');
  });

  test('partial and complete datasets', () {
    final partial = PrereqFacts(ledger: _ledger(accounts: [_acc('a', 'gb')]));
    expect(missing(OrbitFeature.addExpense, partial), [const Need.category(TxType.expense)]);
    expect(missing(OrbitFeature.transfer, partial), [const Need.account(count: 2)]);
    final full = PrereqFacts(
      ledger: _ledger(accounts: [_acc('a', 'gb'), _acc('b', 'gb')], categories: [_food]),
    );
    expect(missing(OrbitFeature.addExpense, full), isEmpty);
    expect(missing(OrbitFeature.transfer, full), isEmpty);
    expect(missing(OrbitFeature.budget, full), isEmpty);
    expect(missing(OrbitFeature.goal, full), isEmpty);
  });

  test('hidden and deleted accounts do not count', () {
    final facts = PrereqFacts(
      ledger: _ledger(accounts: [_acc('h', 'gb', hidden: true), _acc('d', 'gb', deleted: true)]),
    );
    expect(missing(OrbitFeature.goal, facts), [const Need.account()]);
  });

  test('card bill needs a card and a bank account', () {
    final facts = PrereqFacts(ledger: _ledger(accounts: [_acc('c', 'gc')]));
    expect(missing(OrbitFeature.cardBill, facts), [const Need.account(kinds: fundingKinds)]);
  });

  test('investment setup: module first, then an INR bank (a platform creates its own accounts, F5 R.11)', () {
    final off = PrereqFacts(ledger: _ledger());
    expect(missing(OrbitFeature.investmentSetup, off), [const Need.module(OrbitModule.investments)]);
    final on = PrereqFacts(
      ledger: _ledger(accounts: [_acc('eur', 'gi')]),
      modules: ModuleState.allOn,
    );
    final rows = PrereqRules.missing(OrbitFeature.investmentSetup, on);
    expect(rows.length, 1, reason: 'only the INR bank; no broker account is asked for');
    expect(rows.single.missingText, contains('Indian market rules'));
    expect(rows.single.createRoute, 'accountEdit/new?kind=bank&currency=INR');
    final ready = PrereqFacts(
      ledger: _ledger(accounts: [_acc('b', 'gb', currency: 'INR')]),
      modules: ModuleState.allOn,
    );
    expect(missing(OrbitFeature.investmentSetup, ready), isEmpty);
  });

  test('platform, holding and person facts come from the caller', () {
    final base = _ledger(accounts: [_acc('a', 'gb')]);
    expect(
      missing(OrbitFeature.investmentBuy, PrereqFacts(ledger: base, modules: ModuleState.allOn)),
      [const Need.platform('stock')],
    );
    expect(
      missing(
        OrbitFeature.investmentBuy,
        PrereqFacts(ledger: base, modules: ModuleState.allOn, platformAssetKinds: {'mf'}),
      ),
      [const Need.platform('stock')],
    );
    expect(
      missing(
        OrbitFeature.sipIpo,
        PrereqFacts(ledger: base, modules: ModuleState.allOn, platformAssetKinds: {'mf'}),
      ),
      [const Need.platform('stock')],
    );
    expect(missing(OrbitFeature.investmentSell, PrereqFacts(ledger: base, modules: ModuleState.allOn)), [
      const Need.holding(),
    ]);
    expect(missing(OrbitFeature.splitBill, PrereqFacts(ledger: base, modules: ModuleState.allOn)), [
      const Need.person(),
    ]);
    expect(
      missing(OrbitFeature.splitBill, PrereqFacts(ledger: base, modules: ModuleState.allOn, hasPerson: true)),
      isEmpty,
    );
  });

  test('every feature has rules, each with text, a create label and a route', () {
    for (final f in OrbitFeature.values) {
      final rules = PrereqRules.of(f);
      expect(rules, isNotEmpty, reason: '$f');
      for (final r in rules) {
        expect(r.missingText, endsWith('.'));
        expect(r.createLabel, isNotEmpty);
        expect(r.createRoute, isNotEmpty);
      }
    }
  });

  test('field text for an investment account explains the INR rule', () {
    final p = PrereqRules.forField(const Need.account(kinds: {GroupKind.investment}, currency: 'INR'));
    expect(p.missingText, contains('INR investment account'));
  });
}
