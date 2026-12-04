import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

class _RefuseSourceAccount extends LedgerGuards {
  @override
  Future<String?> accountIssue(List<Account> accounts) async => 'Account creation refused.';
}

void main() {
  late TestLedger ledger;
  late SourcesRepository repository;
  late int generation;
  setUp(() async {
    ledger = await TestLedger.open(data: Fx.ledger(txs: []));
    repository = SourcesRepository(ledger.store);
    generation = ledger.runtime.datasetGeneration.value;
  });
  tearDown(() => ledger.close());

  test('confirmation creates account and binding once, and unused setup can be undone', () async {
    final (result, account) = await repository.createSourceAccount(
      generation,
      SourceKind.splitwise,
      currency: 'INR',
      expectedBinding: null,
    );
    expect(result, isA<Saved>());
    expect(account?.name, 'Splitwise');
    expect((await repository.load()).accountOf(SourceKind.splitwise), account?.id);
    expect((await ledger.dao.snapshot()).accounts, contains(account));
    final (duplicate, other) = await repository.createSourceAccount(
      generation,
      SourceKind.splitwise,
      currency: 'INR',
      expectedBinding: null,
    );
    expect(duplicate, isA<Saved>());
    expect(other, isNull);
    expect(await repository.undoSourceAccount(generation, SourceKind.splitwise, account!), isA<Saved>());
    expect((await repository.load()).accountOf(SourceKind.splitwise), isNull);
    expect((await ledger.dao.snapshot()).accounts, isNot(contains(account)));
  });

  test('stale setup and name collision cannot create a second account', () async {
    final stale = await repository.createSourceAccount(
      generation + 1,
      SourceKind.splitkaro,
      currency: 'INR',
      expectedBinding: null,
    );
    expect(stale.$1, isA<Refused>());
    await ledger.store.saveAccount(Fx.bank.copyWith(name: 'Splitkaro'));
    final collision = await repository.createSourceAccount(
      generation,
      SourceKind.splitkaro,
      currency: 'INR',
      expectedBinding: null,
    );
    expect(collision.$1, isA<Refused>());
    expect((await repository.load()).accountOf(SourceKind.splitkaro), isNull);
    expect((await ledger.dao.snapshot()).accounts, hasLength(2));
  });

  test('account guard refusal rolls back the account, new group, and binding', () async {
    final before = await ledger.dao.snapshot();
    ledger.store.guards = _RefuseSourceAccount();
    final rejected = await repository.createSourceAccount(
      generation,
      SourceKind.splitwise,
      currency: 'INR',
      expectedBinding: null,
    );
    expect(rejected.$1, isA<Refused>());
    expect((await repository.load()).accountOf(SourceKind.splitwise), isNull);
    final after = await ledger.dao.snapshot();
    expect(after.accounts, before.accounts);
    expect(after.groups, before.groups);
  });

  test('undo refuses after ledger activity and preserves the binding', () async {
    final (created, account) = await repository.createSourceAccount(
      generation,
      SourceKind.splitkaro,
      currency: 'INR',
      expectedBinding: null,
    );
    expect(created, isA<Saved>());
    final id = account!.id;
    final activity = await ledger.store.atomic(generation, (w) async {
      await w.save(SingleEntry(Fx.tx('used', account: id)));
    });
    expect(activity, isA<Saved>());
    expect(await repository.undoSourceAccount(generation, SourceKind.splitkaro, account), isA<Refused>());
    expect((await repository.load()).accountOf(SourceKind.splitkaro), id);
    expect(await ledger.storedTxs(), hasLength(1));
  });

  test('multi-group membership preserves the other members and checks source and generation', () async {
    const person = Counterparty(id: 'person', name: 'Demo Person');
    const other = Counterparty(id: 'other', name: 'Demo Other');
    const first = Counterparty(id: 'first', name: 'First', source: SourceKind.splitkaro, group: true);
    const second = Counterparty(id: 'second', name: 'Second', source: SourceKind.splitkaro, group: true);
    const archived = Counterparty(
      id: 'archived',
      name: 'Old',
      source: SourceKind.splitkaro,
      group: true,
      archived: true,
    );
    // Groups belong to a shared account (§18.3 E), so Splitkaro is set up first.
    final (setup, _) = await repository.createSourceAccount(
      generation,
      SourceKind.splitkaro,
      currency: 'INR',
      expectedBinding: null,
    );
    expect(setup, isA<Saved>());
    expect(
      await repository.saveRecords(
        generation,
        (s) => s.copyWith(
          counterparties: [person, other, first, second, archived],
          members: [const GroupMember(groupId: 'first', counterpartyId: 'other')],
        ),
      ),
      isNull,
    );
    final before = sourcesUiToken(await repository.load());
    expect(
      await SharedMoneyActions.addToGroups(ledger.store, generation, before, person.id, {first.id, second.id}),
      isNull,
    );
    final snapshot = await repository.load();
    expect(snapshot.membersOf(first.id), unorderedEquals([person, other]));
    expect(snapshot.membersOf(second.id), [person]);
    expect(
      await SharedMoneyActions.addToGroups(ledger.store, generation, before, person.id, {first.id, second.id}),
      isNull,
    );
    final now = sourcesUiToken(snapshot);
    expect(await SharedMoneyActions.addToGroups(ledger.store, generation, now, person.id, {archived.id}), isNotNull);
    expect(await SharedMoneyActions.addToGroups(ledger.store, generation + 1, now, person.id, {first.id}), isNotNull);
    expect(await repository.load(), snapshot);
  });
}
