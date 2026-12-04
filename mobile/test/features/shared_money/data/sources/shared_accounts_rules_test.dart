// 0.6 F4 PLAN §18.10/§18.11: a Shared account named like a default is bound to it on the first save (never a
// second account), and an account with people's records cannot leave the Shared type. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/shared_accounts.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const _sharedGroup = AccountGroup(id: 'sh', name: 'Shared', kind: GroupKind.shared, sortOrder: 1);
const _borrow = Account(id: 'my-borrow', name: 'Borrow', groupId: 'sh', currency: 'INR', hidden: false, sortOrder: 5);
const _trip = Account(id: 'trip', name: 'Trip fund', groupId: 'sh', currency: 'INR', hidden: false, sortOrder: 6);

void main() {
  late TestLedger l;
  late SourcesRepository repo;

  setUp(() async {
    final base = Fx.ledger(txs: const []);
    l = await TestLedger.open(
      data: base.copyWith(groups: [...base.groups, _sharedGroup], accounts: [...base.accounts, _borrow, _trip]),
    );
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    repo = SourcesRepository(l.store);
  });
  tearDown(() => l.close());

  test('a Shared account named like a default is that default; any other Shared account is its own ledger', () async {
    final ledger = await l.dao.snapshot();
    final accounts = SharedAccounts.of(SourcesSnapshot.empty, ledger);
    expect(
      {for (final a in accounts) a.account.id: a.kind},
      {
        'my-borrow': SourceKind.borrow,
        'trip': SourceKind.account('trip'),
      },
    );
    // The first save binds it; nothing new is created and a later setup reuses the owner's account.
    expect(
      await repo.saveRecords(
        0,
        (s) => s.copyWith(
          counterparties: const [Counterparty(id: 'p', name: 'Friend A')],
        ),
      ),
      isNull,
    );
    expect((await repo.load()).accountOf(SourceKind.borrow), 'my-borrow');
    final (result, created) = await repo.createSourceAccount(
      0,
      SourceKind.borrow,
      currency: 'INR',
      expectedBinding: 'my-borrow',
    );
    expect(result, isNot(isA<Refused>()));
    expect(created, isNull);
    expect((await l.dao.snapshot()).accounts.where((a) => a.name == 'Borrow'), hasLength(1));
  });

  test('an account with people\'s records cannot leave Shared; one without records can', () async {
    final messages = <String>[];
    final sub = l.store.messages.listen(messages.add);
    addTearDown(sub.cancel);
    expect(
      await repo.saveRecords(
        0,
        (s) => s.copyWith(
          counterparties: [Counterparty(id: 'tg', source: SourceKind.account('trip'), name: 'Trip', group: true)],
        ),
      ),
      isNull,
    );
    await l.store.saveAccount(_trip.copyWith(groupId: 'g'));
    await l.settle();
    expect(messages, [SourcesGuards.leaveSharedMessage]);
    expect((await l.dao.snapshot()).accounts.singleWhere((a) => a.id == 'trip').groupId, 'sh');

    await l.store.saveAccount(_borrow.copyWith(groupId: 'g'));
    await l.settle();
    expect((await l.dao.snapshot()).accounts.singleWhere((a) => a.id == 'my-borrow').groupId, 'g');
  });
}
