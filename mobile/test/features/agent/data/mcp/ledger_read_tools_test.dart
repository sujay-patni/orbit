import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/agent/data/mcp/ledger_read_tools.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const unrestricted = AgentCaller(connectionId: 'c', name: 'Synthetic', scopes: {AgentScope.read});
const restricted = AgentCaller(
  connectionId: 'r',
  name: 'Restricted',
  scopes: {AgentScope.read},
  hiddenAccountIds: {'hidden'},
  hideNotes: true,
);
Account account(String id, {String currency = 'INR'}) => Account(
  id: id,
  name: id,
  groupId: 'g',
  currency: currency,
  hidden: false,
  sortOrder: 0,
  note: 'private account note',
);
Tx tx(
  String id, {
  String accountId = 'a',
  String type = TxType.expense,
  String? to,
  int date = 1000,
  int amount = 100,
  int? toAmount,
}) => Tx(
  id: id,
  accountId: accountId,
  type: type,
  toAccountId: to,
  date: date,
  amount: amount,
  toAmount: toAmount,
  categoryId: 'food',
  note: 'private lunch',
  description: 'private description',
  createdAt: date,
  updatedAt: date,
);

void main() {
  late OrbitData data;
  late LedgerReadTools reads;
  late int snapshots;
  Future<Map<String, Object?>> call(
    String name,
    Map<String, Object?> args, {
    AgentCaller caller = unrestricted,
  }) async => await reads.tools.singleWhere((t) => t.name == name).handler(args, caller) as Map<String, Object?>;

  setUp(() {
    snapshots = 0;
    data = OrbitData(
      groups: const [],
      categories: const [],
      recurring: const [],
      currencies: const [],
      accounts: [
        account('a'),
        account('hidden'),
        account('usd', currency: 'USD'),
      ],
      txs: [
        tx('income', type: TxType.income, amount: 1000),
        tx('expense'),
        tx('transfer', type: TxType.transfer, to: 'hidden'),
        tx('secret', accountId: 'hidden'),
      ],
    );
    reads = LedgerReadTools(() async {
      snapshots++;
      return data;
    }, today: () => LocalDate(2026, 11, 13));
  });

  test('balances use the full ledger but expose only allowed accounts and notes', () async {
    final out = await call('orbit_list_accounts', {}, caller: restricted);
    expect(out['asOf'], '2026-11-13');
    final rows = out['accounts'] as List<Map<String, Object?>>;
    expect(rows.map((a) => a['id']), ['a', 'usd']);
    expect(rows.first['balanceMinor'], 800); // +1000 income -100 expense -100 transfer
    expect(rows.first['currency'], 'INR');
    expect(rows.last['currency'], 'USD');
    expect(rows.every((a) => a['note'] == ''), true);
    expect(jsonEncode(out), isNot(contains('hidden')));
    expect(jsonEncode(out), isNot(contains('private')));
  });

  test('hidden transfers disappear and notes are redacted before returning entries', () async {
    final out = await call('orbit_list_transactions', {}, caller: restricted);
    final rows = out['transactions'] as List<Map<String, Object?>>;
    expect(rows.map((t) => t['id']), ['income', 'expense']);
    expect(rows.every((t) => t['note'] == '' && t['description'] == ''), true);
    expect(jsonEncode(out), isNot(contains('hidden')));
    expect(jsonEncode(out), isNot(contains('private')));
    final selected = await call('orbit_list_transactions', {'account_id': 'hidden'}, caller: restricted);
    expect(selected['transactions'], isEmpty);
  });

  test('search cannot probe hidden notes through result existence', () async {
    await expectLater(
      call('orbit_list_transactions', {'text': 'private'}, caller: restricted),
      throwsA(isA<AgentRefusal>()),
    );
    expect(snapshots, 0);
    expect((await call('orbit_list_transactions', {'text': 'LUNCH'}))['transactions'], hasLength(4));
  });

  test('date filters are inclusive start, exclusive end and pages deterministic for ties', () async {
    data = data.copyWith(txs: [tx('c', date: 2000), tx('a'), tx('b'), tx('z', date: 3000)]);
    final first = await call('orbit_list_transactions', {'from_epoch_ms': 1000, 'to_epoch_ms': 3000, 'limit': 2});
    expect((first['transactions'] as List<Map<String, Object?>>).map((t) => t['id']), ['c', 'b']);
    expect(first['nextOffset'], 2);
    final second = await call('orbit_list_transactions', {
      'from_epoch_ms': 1000,
      'to_epoch_ms': 3000,
      'limit': 2,
      'offset': 2,
    });
    expect((second['transactions'] as List<Map<String, Object?>>).single['id'], 'a');
    expect(second['nextOffset'], isNull);
    expect(snapshots, 2);
  });

  test('invalid arguments fail before reading and output is capped', () async {
    for (final args in <Map<String, Object?>>[
      {'limit': 0},
      {'limit': 201},
      {'limit': '10'},
      {'offset': -1},
      {'offset': null},
      {'from_epoch_ms': 1.5},
      {'from_epoch_ms': 9007199254740992},
      {'from_epoch_ms': 2, 'to_epoch_ms': 1},
      {'account_id': ''},
      {'unsupported': true},
    ]) {
      await expectLater(call('orbit_list_transactions', args), throwsA(isA<AgentRefusal>()));
    }
    await expectLater(call('orbit_list_accounts', {'as_of': '2026-02-30'}), throwsA(isA<AgentRefusal>()));
    expect(snapshots, 0);
    data = data.copyWith(txs: [for (var i = 0; i < 220; i++) tx('t$i')]);
    final page = await call('orbit_list_transactions', {'limit': 200});
    expect(page['transactions'], hasLength(200));
    expect(page['nextOffset'], 200);
  });

  test('malformed ledger balances produce unavailable, never a misleading zero', () async {
    data = data.copyWith(
      txs: [tx('bad', type: TxType.transfer, to: 'usd')],
    );
    await expectLater(call('orbit_list_accounts', {}), throwsA(isA<AgentRefusal>()));
  });

  test('lookup and recurring reads keep paging, privacy and date units', () async {
    data = data.copyWith(
      categories: [
        const Category(id: 'food', name: 'Food', type: 'expense', parentId: null, sortOrder: 0, archived: false),
      ],
      tags: [
        const Tag(id: 'trip', name: 'Trip', sortOrder: 0),
        const Tag(id: 'system_prepayment', name: 'Reserved', sortOrder: 0),
      ],
      recurring: [
        const Recurring(
          id: 'visible',
          type: 'expense',
          accountId: 'a',
          amount: 500,
          frequency: 'monthly',
          nextDate: 20000,
          note: 'private template note',
          description: 'private template description',
        ),
        const Recurring(
          id: 'hidden-template',
          type: 'expense',
          accountId: 'hidden',
          amount: 500,
          frequency: 'monthly',
          nextDate: 20000,
        ),
        const Recurring(
          id: 'hidden-transfer',
          type: 'transfer',
          accountId: 'a',
          toAccountId: 'hidden',
          amount: 500,
          frequency: 'monthly',
          nextDate: 20000,
        ),
      ],
    );
    final categories = await call('orbit_list_categories', {});
    expect((categories['categories'] as List<Map<String, Object?>>).single['id'], 'food');
    final tags = await call('orbit_list_tags', {});
    expect((tags['tags'] as List<Map<String, Object?>>).single['id'], 'trip');
    final templates = await call('orbit_list_recurring', {}, caller: restricted);
    final row = (templates['recurring'] as List<Map<String, Object?>>).single;
    expect(row['id'], 'visible');
    expect(row['nextEpochDay'], 20000);
    expect(row['currency'], 'INR');
    expect(jsonEncode(templates), isNot(contains('private')));
    expect(jsonEncode(templates), isNot(contains('hidden')));
  });

  test('each call obtains a fresh snapshot and propagates restore unavailability', () async {
    expect((await call('orbit_list_transactions', {}))['transactions'], hasLength(4));
    data = data.copyWith(txs: []);
    expect((await call('orbit_list_transactions', {}))['transactions'], isEmpty);
    reads = LedgerReadTools(() async => throw const AgentRefusal('Restore in progress.'));
    await expectLater(call('orbit_list_transactions', {}), throwsA(isA<AgentRefusal>()));
  });
}
