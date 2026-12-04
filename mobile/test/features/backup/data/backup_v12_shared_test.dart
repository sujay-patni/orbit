// Portable backup v12 (0.6 F4 shared accounts, R1 allocation 4 Dec 2026): global people, groups per shared account,
// `account:<id>` keys and assignments ride the existing `sharedSources` module. v7–v11 files with 0.5-format records
// still restore and are upgraded (people made global, identity links merged); pre-release "With friends" records
// (v10–v11) are refused with a clear message; an older file claiming newer records is damaged; a v11 reader refuses
// v12; an invalid split blocks restore. Synthetic data only.
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_codec.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../shared_money/sources_test_kit.dart';

const _tripAccount = Account(id: 'trip', name: 'Trip fund', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 4);
final _trip = SourceKind.account('trip');
const _a = Counterparty(id: 'a', name: 'Friend A');
const _b = Counterparty(id: 'b', name: 'Friend B');
final _flat = Counterparty(id: 'flat', source: SourceKind.account('trip'), name: 'Flat', group: true);

void main() {
  late World world;
  late BillSplit split;

  setUp(() {
    final (bill, s) = SourcesEngine.splitBill(
      id: 'b1',
      source: _trip,
      title: 'Dinner',
      date: day(2026, 11, 2),
      currency: 'INR',
      total: 100000,
      method: SplitMethod.equal,
      participants: const [(null, 1), ('a', 1), ('b', 1)],
      groupId: 'flat',
      categoryId: 'food',
      bankAccountId: 'hdfc',
    );
    split = s;
    world = World(
      SourcesSnapshot(
        bindings: bindings,
        counterparties: [_a, _b, _flat],
        members: const [
          GroupMember(groupId: 'flat', counterpartyId: 'a'),
          GroupMember(groupId: 'flat', counterpartyId: 'b'),
        ],
        assignments: [
          Assignment(id: 'as1', source: _trip, counterpartyId: 'a', amount: 2500, currency: 'INR', date: 20000),
        ],
      ),
      [],
    );
    world.apply(SourcesEngine.plan(world.snapshot, bill, world.txs));
    world.snapshot = SourcesEngine.withSplit(world.snapshot, 'b1', split);
  });

  OrbitData ledgerData() => ledger(world.txs, accounts: [hdfc, splitwise, splitkaro, borrow, _tripAccount]);
  List<Map<String, dynamic>> rows(SourcesSnapshot s) => [
    for (final o in SourcesCodec.objects(s)) jsonDecode(jsonEncode(o)) as Map<String, dynamic>,
  ];

  String document(int version, List<Map<String, dynamic>> shared) {
    final o = jsonDecode(
      Backup.toJson(ledgerData(), const Settings(), modules: {SourcesCodec.name: shared}),
    ) as Map<String, dynamic>;
    return jsonEncode(o..['version'] = version);
  }

  test('this writer is v12', () => expect(Backup.version, 12));

  test('v12 round trip keeps people, groups, splits and assignments exactly', () {
    final s = world.snapshot;
    SourcesEngine.validate(s, ledgerData());
    final text = document(12, rows(s));
    final back = Backup.forRestore(text).modules[SourcesCodec.name]!;
    final restored = SourcesModule.fromBackup(back);
    expect(restored.findings, isEmpty);
    expect(SourcesModule.staticFindings(restored, ledgerData()), isEmpty);
    final decoded = SourcesCodec.decode(restored.rows);
    expect(SourcesCodec.encode(decoded), SourcesCodec.encode(s));
    expect(decoded.splitOf('b1'), split);
    expect(decoded.membersOf('flat').map((c) => c.id), ['a', 'b']);
    expect(decoded.counterparty('a')!.source, isNull, reason: 'people are global');
    expect(decoded.counterparty('flat')!.source, _trip);
    expect(decoded.assignments.single.amount, 2500);
    // The group bill is between you and the group; the assignment is with Friend A.
    final balances = SourcesEngine.balances(decoded);
    expect({for (final b in balances) b.counterpartyId: b.amount}, {'flat': 100000 - 33334, 'a': 2500});
  });

  test('v7 to v11 files with 0.5-format records restore, upgraded: people global, links merged', () {
    final older = [
      {'kind': 'binding', 'id': 'splitwise', 'accountId': 'splitwise'},
      {'kind': 'binding', 'id': 'splitkaro', 'accountId': 'splitkaro'},
      {
        'kind': 'counterparty',
        'id': 'sw1',
        'source': 'splitwise',
        'name': 'Ravi S',
        'group': false,
        'externalId': 'user:7',
        'archived': false,
      },
      {
        'kind': 'counterparty',
        'id': 'k1',
        'source': 'splitkaro',
        'name': 'Ravi',
        'group': false,
        'externalId': null,
        'archived': false,
      },
      {
        'kind': 'link',
        'id': 'L1',
        'name': 'Ravi',
        'counterpartyIds': ['sw1', 'k1'],
      },
    ];
    for (final v in [7, 8, 9, 10, 11]) {
      final modules = Backup.forRestore(document(v, older)).modules;
      final restored = SourcesModule.fromBackup(modules[SourcesCodec.name]!);
      expect(restored.findings, isEmpty, reason: 'v$v');
      final s = SourcesCodec.decode(restored.rows);
      expect(s.people.map((p) => (p.id, p.name, p.source, p.externalId)), [('sw1', 'Ravi', null, 'user:7')]);
      expect(SourcesCodec.encode(s).keys.any((k) => k.startsWith('link:')), isFalse, reason: 'never written back');
    }
  });

  test('pre-release With friends records are refused with a clear message, in any version', () {
    final friends = [
      {'kind': 'binding', 'id': 'friends', 'accountId': 'friends'},
      {
        'kind': 'counterparty',
        'id': 'f1',
        'source': 'friends',
        'name': 'Friend',
        'group': false,
        'externalId': null,
        'archived': false,
      },
    ];
    for (final v in [10, 11, 12]) {
      for (final o in friends) {
        expect(
          () => Backup.forRestore(document(v, [o])),
          throwsA(predicate((e) => '$e'.contains('With friends'))),
          reason: 'v$v ${o['kind']}',
        );
      }
    }
  });

  test('an older file claiming newer records is damaged', () {
    // Members and splits exist only from v10.
    for (final o in rows(world.snapshot).where(SourcesCodec.isF4Record)) {
      expect(() => Backup.forRestore(document(9, [o])), throwsA(anything), reason: '${o['kind']}');
    }
    // Assignments, account:<id> keys and people without an app exist only from v12.
    final v12Only = rows(world.snapshot).where(SourcesCodec.isSharedAccountsRecord).toList();
    expect(v12Only.map((o) => o['kind']).toSet(), containsAll(<String>['assignment', 'counterparty', 'bill']));
    for (final v in [9, 10, 11]) {
      for (final o in v12Only) {
        expect(() => Backup.forRestore(document(v, [o])), throwsA(anything), reason: 'v$v ${o['kind']}');
      }
    }
    Backup.forRestore(document(12, rows(world.snapshot)));
  });

  test('a v11 reader refuses a v12 file with the update message', () {
    final o = jsonDecode(document(12, rows(world.snapshot))) as Map<String, dynamic>;
    expect(
      () => Backup.checkVersion(o, supported: 11),
      throwsA(predicate((e) => '$e'.contains('newer version of Orbit'))),
    );
    Backup.checkVersion(o);
  });

  test('an unknown record kind is damage, never silently skipped', () {
    final unknown = {'kind': 'future', 'id': 'x'};
    expect(
      SourcesModule.fromBackup([...rows(world.snapshot), unknown]).findings.single.code,
      'shared_sources_integrity',
    );
  });

  test('invalid split, member or assignment data blocks restore', () {
    final good = rows(world.snapshot);
    Map<String, dynamic> splitRow() => good.firstWhere((o) => o['kind'] == 'split');
    List<Map<String, dynamic>> withRow(String kind, Map<String, dynamic> changed) => [
      for (final o in good)
        if (o['kind'] == kind) changed else o,
    ];

    final wrongShares = jsonDecode(jsonEncode(splitRow())) as Map<String, dynamic>;
    ((wrongShares['participants'] as List)[1] as Map<String, dynamic>)['share'] = 1;
    final twice = jsonDecode(jsonEncode(splitRow())) as Map<String, dynamic>;
    (twice['participants'] as List)[2] = (twice['participants'] as List)[1];
    final missing = jsonDecode(jsonEncode(splitRow())) as Map<String, dynamic>;
    ((missing['participants'] as List)[1] as Map<String, dynamic>)['who'] = 'missing';
    final method = {...splitRow(), 'method': 'weights'};
    final orphan = {...splitRow(), 'id': 'nope'};
    final assignment = good.firstWhere((o) => o['kind'] == 'assignment');

    for (final bad in [
      for (final s in [wrongShares, twice, missing, method, orphan]) withRow('split', s),
      withRow('assignment', {...assignment, 'amount': 0}),
      withRow('assignment', {...assignment, 'counterpartyId': 'missing'}),
      withRow('assignment', {...assignment, 'currency': 'USD'}),
      withRow('assignment', {...assignment, 'amount': '2500'}),
    ]) {
      final restored = SourcesModule.fromBackup(bad);
      final findings = restored.findings.isNotEmpty
          ? restored.findings
          : SourcesModule.staticFindings(restored, ledgerData());
      expect(findings.single.code, 'shared_sources_integrity', reason: '$bad');
    }
    // A member that is a group.
    final badMember = [
      for (final o in good)
        if (o['kind'] == 'member' && o['counterpartyId'] == 'a')
          {...o, 'id': 'flat|flat', 'counterpartyId': 'flat'}
        else
          o,
    ];
    expect(SourcesModule.staticFindings(SourcesModule.fromBackup(badMember), ledgerData()), isNotEmpty);
  });

  test('the store round-trips v12 records; capture writes 0.5 rows upgraded', () async {
    final db = OrbitDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await OrbitDao(db).replaceAll(
      ledgerData().copyWith(
        groups: const [AccountGroup(id: 'g', name: 'Test', kind: GroupKind.bank, sortOrder: 0)],
      ),
    );
    await SourcesStore(db).put(world.snapshot);
    final module = SourcesModule(db);
    final captured = await module.capture();
    expect(captured.rows, SourcesCodec.encode(world.snapshot));
    // 0.5 rows written straight into the table (as an older app left them) are captured in the new format.
    await SourcesStore(db).replaceRows({
      ...captured.rows,
      'counterparty:old': jsonEncode({
        'kind': 'counterparty',
        'id': 'old',
        'source': 'splitkaro',
        'name': 'Old friend',
        'group': false,
        'externalId': null,
        'archived': false,
      }),
    });
    final again = await module.capture();
    expect((jsonDecode(again.rows['counterparty:old']!) as Map<String, Object?>)['source'], isNull);
  });
}
