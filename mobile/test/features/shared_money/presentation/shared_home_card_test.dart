// F5 people Home card: pure state → card, plus the lazy model on a synthetic runtime. No real data.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_client.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/shared_home_card.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';

import '../../../support/ledger_fixture.dart';
import '../splitwise_fake.dart';

final _today = LocalDate(2026, 11, 17);
const _sw = SourceBinding(kind: SourceKind.splitwise, accountId: 'sw');

SourcesUiReady _ready({
  SourcesSnapshot snapshot = const SourcesSnapshot(bindings: [_sw]),
  List<CounterpartyBalance> balances = const [],
}) => SourcesUiReady(snapshot, Fx.ledger(), 1, const SharedSnapshot(), balances, const {});

ReviewItem _open(String id) => ReviewItem(
  id: '$id@v1',
  kind: ReviewKind.newBill,
  incoming: ImportedBill(
    externalId: id,
    remoteVersion: 'v1',
    kind: BillKind.bill,
    title: 'x',
    date: 1,
    currency: 'INR',
    total: 1,
    paid: 0,
    owed: 1,
    counterpartyExternalId: null,
  ),
);

void main() {
  test('loading, damaged and empty states never show 0', () {
    expect(PeopleHomeCard.from(const SourcesLoading(), _today), isA<HomeCardLoading>());
    expect(PeopleHomeCard.from(const SourcesUnavailable('bad'), _today), isA<HomeCardUnavailable>());
    final empty = PeopleHomeCard.from(_ready(snapshot: const SourcesSnapshot()), _today);
    expect(empty, isA<HomeCardNotSetUp>());
    expect((empty as HomeCardNotSetUp).target, isA<PushRoute>());
  });

  test('to receive and to pay add the same direction across apps, never netted; other currencies noted', () {
    final card = PeopleHomeCard.from(
      _ready(
        balances: const [
          CounterpartyBalance(source: SourceKind.splitwise, counterpartyId: 'a', currency: 'INR', amount: 60000),
          CounterpartyBalance(source: SourceKind.borrow, counterpartyId: 'a', currency: 'INR', amount: 500000),
          CounterpartyBalance(source: SourceKind.splitkaro, counterpartyId: 'b', currency: 'INR', amount: -30000),
          CounterpartyBalance(source: SourceKind.splitwise, counterpartyId: 'c', currency: 'USD', amount: 1000),
        ],
      ),
      _today,
    ) as HomeCardReady;
    expect(card.lines.map((l) => (l.label, (l.value as HomeAmount).minor)), [
      ('To receive', 560000),
      ('To pay', 30000),
    ]);
    expect(card.coverage, 'Other currencies in People');
    expect(card.attention, isEmpty);
    expect(card.freshness, isNull);
  });

  test('open Splitwise changes become one attention item; freshness only when not synced today', () {
    final s = SourcesSnapshot(bindings: const [_sw], reviews: [_open('1'), _open('2')]);
    final today = _today.startOfDayEpochMs + 3600000;
    var card = PeopleHomeCard.from(_ready(snapshot: s), _today, syncedAt: today) as HomeCardReady;
    expect(card.attention.single.text, '2 Splitwise changes to review');
    expect(card.attention.single.target, isA<PushRoute>());
    expect(card.freshness, isNull);
    card = PeopleHomeCard.from(_ready(snapshot: s), _today, syncedAt: today - 3 * 86400000) as HomeCardReady;
    expect(card.freshness, 'Splitwise synced 3 days ago');
  });

  test('the model reads nothing until Home listens, then follows the data', () async {
    final l = await TestLedger.open(data: Fx.ledger());
    addTearDown(l.close);
    final prefs = MemoryKeyValueStore();
    final model = PeopleCardModel(
      l.runtime,
      today: () => _today,
      sync: SplitwiseSync(keys: SplitwiseKeyStore(prefs, FakeCipher()), client: SplitwiseClient(FakeSplitwise())),
    );
    expect(model.value, isA<HomeCardLoading>());
    var seen = <HomeCardState>[];
    void listener() => seen.add(model.value);
    model.addListener(listener);
    Future<void> until(bool Function(HomeCardState) ok) async {
      for (var i = 0; i < 200 && !ok(model.value); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    await until((v) => v is HomeCardNotSetUp);
    expect(model.value, isA<HomeCardNotSetUp>());
    await SourcesRepository(l.store).saveRecords(
      0,
      (s) => s.copyWith(
        counterparties: const [Counterparty(id: 'k', name: 'Friend A')],
      ),
    );
    await until((v) => v is HomeCardReady);
    expect((model.value as HomeCardReady).lines.first.label, 'To receive');
    model.removeListener(listener);
    expect(model.value, isA<HomeCardLoading>());
    seen = [];
    await SourcesUiAdapter.of(l.runtime).dispose();
  });
}
