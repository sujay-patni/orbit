// 0.6 F4 Merge people (PLAN §18.3 E): people are global; you choose which records are the same person, never
// guessed from names. Synthetic people only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const _a = Counterparty(id: 'sw7', name: 'Friend A', externalId: 'user:7');
const _b = Counterparty(id: 'p1', name: 'A (loans)');
const _c = Counterparty(id: 'p2', name: 'Friend A');
const _d = Counterparty(id: 'sw8', name: 'Friend B', externalId: 'user:8');
const _old = Counterparty(id: 'p3', name: 'Old', archived: true);
const _g = Counterparty(id: 'g1', source: SourceKind.splitwise, name: 'Flat', group: true, externalId: 'group:1');

void main() {
  late TestLedger l;
  late SourcesRepository repo;

  setUp(() async {
    final base = Fx.ledger();
    l = await TestLedger.open(
      data: base.copyWith(
        accounts: [
          ...base.accounts,
          const Account(id: 'sw', name: 'Splitwise', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 9),
        ],
      ),
    );
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    repo = SourcesRepository(l.store);
    expect(
      await repo.saveRecords(
        0,
        (s) => s.copyWith(
          bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
          counterparties: const [_a, _b, _c, _d, _old, _g],
          members: const [GroupMember(groupId: 'g1', counterpartyId: 'p2')],
        ),
      ),
      isNull,
    );
  });
  tearDown(() => l.close());

  Future<String> token() async => sourcesUiToken(await repo.load());

  test('merges chosen people into the first, with the new name; references follow', () async {
    expect(await SourcesUiActions.merge(l.store, 0, await token(), ['sw7', 'p1', 'p2'], 'Friend A'), isNull);
    final s = await repo.load();
    expect(s.people.map((p) => p.id).toSet(), {'sw7', 'sw8', 'p3'});
    expect(s.counterparty('sw7')!.name, 'Friend A');
    expect(s.counterparty('sw7')!.externalId, 'user:7');
    expect(s.membersOf('g1').map((c) => c.id), ['sw7']);
  });

  test('refuses: one person, two Splitwise people, archived, a group, blank name, stale form', () async {
    final t = await token();
    expect(await SourcesUiActions.merge(l.store, 0, t, ['sw7'], 'X'), isNotNull);
    expect(await SourcesUiActions.merge(l.store, 0, t, ['sw7', 'sw8'], 'X'), 'Two Splitwise people cannot be merged.');
    expect(await SourcesUiActions.merge(l.store, 0, t, ['p1', 'p3'], 'X'), isNotNull);
    expect(await SourcesUiActions.merge(l.store, 0, t, ['p1', 'g1'], 'X'), isNotNull);
    expect(await SourcesUiActions.merge(l.store, 0, t, ['p1', 'p2'], ' '), isNotNull);
    expect(await SourcesUiActions.merge(l.store, 0, t, ['p1', 'p2'], 'A'), isNull);
    expect(await SourcesUiActions.merge(l.store, 0, t, ['sw7', 'sw8'], 'A'), SourcesUiActions.changed);
    expect(await SourcesUiActions.merge(l.store, 99, await token(), ['sw7', 'p1'], 'A'), isNotNull);
    expect((await repo.load()).people, hasLength(4));
  });
}
