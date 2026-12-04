import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_entry_writes.dart';
import 'package:orbit/features/agent/data/agent_history.dart';
import 'package:orbit/features/agent/data/agent_runtime_mcp_read_endpoint.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

/// F11 P2 wave33: budget amount through orbit_preview_budget + orbit_commit (F3 budgets, shared w.saveBudget).
void main() {
  late TestLedger ledger;
  late AgentConnectionStore connections;
  late AgentRuntimeMcpReadEndpoint endpoint;
  late AgentEntryWrites writes;
  late IssuedAgentConnection agent;
  late int now;
  var ids = 0;
  final nov = YearMonth(2026, 11), dec = YearMonth(2026, 12);

  const food = Budget(id: 'b-food', categoryId: 'food', amount: 500000, sortOrder: 1);
  const all = Budget(id: 'b-all', categoryId: null, amount: 2000000, sortOrder: 0);
  const weekly = Category(
    id: 'weekly',
    name: 'Weekly',
    type: TxType.expense,
    parentId: null,
    sortOrder: 3,
    archived: false,
  );
  const weeklyBudget = Budget(id: 'b-weekly', categoryId: 'weekly', amount: 100000, sortOrder: 2);

  setUp(() async {
    ledger = await TestLedger.open(data: Fx.ledger(categories: const [Fx.food, weekly]));
    for (final b in [food, all, weeklyBudget]) {
      await ledger.dao.upsertBudget(b);
    }
    await ledger.db.transaction(
      () => BudgetStore.putPlanInTransaction(
        ledger.db,
        const BudgetPlan.forNewBudget('b-weekly', kind: BudgetPeriodKind.weekly),
      ),
    );
    connections = AgentConnectionStore.forRuntime(ledger.runtime);
    agent = await connections.create(
      name: 'Synthetic budgeter',
      scopes: {AgentScope.read, AgentScope.write, AgentScope.trash},
      expectedGeneration: 0,
    );
    now = 0;
    endpoint = AgentRuntimeMcpReadEndpoint(
      ledger.runtime,
      connections: connections,
      limiter: AgentRateLimiter(elapsedMilliseconds: () => now),
    );
    writes = AgentEntryWrites(ledger.store, connections, clock: () => Fx.now, newId: () => 'w-${ids++}');
    endpoint.attachWrites(writes);
    endpoint.setAccessEnabled(true);
  });
  tearDown(() => ledger.close());

  Future<Map<String, Object?>> call(String tool, Map<String, Object?> args) async {
    now += 2000;
    final r = await endpoint.handle(
      McpHttpRequest(
        'POST',
        {
          'Authorization': 'Bearer ${agent.key}',
          'MCP-Protocol-Version': McpServer.modern,
          'Mcp-Method': 'tools/call',
          'Mcp-Name': tool,
        },
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {
            '_meta': {
              'io.modelcontextprotocol/protocolVersion': McpServer.modern,
              'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
            },
            'name': tool,
            'arguments': args,
          },
        }),
      ),
    );
    expect(r.status, 200);
    return (r.body!['result'] as Map).cast<String, Object?>();
  }

  Map<String, Object?> ok(Map<String, Object?> res) {
    expect(res['isError'], false, reason: '${res['content']}');
    return (res['structuredContent'] as Map).cast<String, Object?>();
  }

  String refusal(Map<String, Object?> res) {
    expect(res['isError'], true);
    return ((res['content'] as List).single as Map)['text'] as String;
  }

  Future<Map<String, Object?>> commit(String previewId, String key) =>
      call('orbit_commit', {'preview_id': previewId, 'request_key': key});
  Future<Budget> stored(String id) async => (await ledger.dao.snapshot()).budgets.singleWhere((b) => b.id == id);

  test('default amount: preview saves nothing; commit changes it from next month on, once, with history', () async {
    final p = ok(await call('orbit_preview_budget', {'category_id': 'food', 'amount': 600000}));
    expect(p['summary'], contains('Food'));
    expect(p['summary'], contains('from 2026-12 on'));
    expect(await stored('b-food'), food);
    final c = ok(await commit(p['previewId']! as String, 'b-1'));
    expect(c['status'], 'saved');
    final b = await stored('b-food');
    expect((b.amountFor(nov), b.amountFor(dec)), (500000, 600000));
    final h = (await AgentHistoryStore(ledger.db).page()).single;
    expect((h.tool, h.entryIds.isEmpty, h.summary.startsWith('Set budget: Food')), ('orbit_set_budget', true, true));
    expect(ok(await commit(p['previewId']! as String, 'b-1'))['status'], 'already_saved');
    expect(await stored('b-food'), b);
  });

  test('one month only, and the overall budget without category_id', () async {
    final p = ok(await call('orbit_preview_budget', {'amount': 2500000, 'month': '2026-11'}));
    expect(p['summary'], startsWith('All '));
    ok(await commit(p['previewId']! as String, 'b-1'));
    final b = await stored('b-all');
    expect((b.amountFor(YearMonth(2026, 10)), b.amountFor(nov), b.amountFor(dec)), (2000000, 2500000, 2000000));
  });

  test('refusals: unknown budget, weekly budget, bad month / amount / argument, changed since preview', () async {
    for (final (args, message) in <(Map<String, Object?>, String)>[
      ({'category_id': 'travel', 'amount': 1}, AgentEntryWrites.unknownBudget),
      ({'category_id': 'weekly', 'amount': 1}, 'Weekly budgets can only be changed in Orbit on the phone.'),
      ({'amount': 1, 'month': '2026-13'}, 'month must be yyyy-MM.'),
      ({'amount': 1, 'month': 'November'}, 'month must be yyyy-MM.'),
      ({'amount': 0}, 'amount must be a positive integer in minor units.'),
      ({'amount': 1, 'period': 'weekly'}, 'Unsupported argument.'),
    ]) {
      expect(refusal(await call('orbit_preview_budget', args)), message, reason: '$args');
    }
    final p = ok(await call('orbit_preview_budget', {'category_id': 'food', 'amount': 600000}));
    await ledger.dao.upsertBudget(food.copyWith(amount: 450000));
    expect(refusal(await commit(p['previewId']! as String, 'b-1')), LedgerStore.changedMessage);
    expect(await stored('b-food'), food.copyWith(amount: 450000));
    expect(await AgentHistoryStore(ledger.db).page(), isEmpty);
  });

  test('undo restores the budget row (agent and phone); refused once changed on the phone', () async {
    final first = ok(
      await commit(
        ok(await call('orbit_preview_budget', {'category_id': 'food', 'amount': 600000}))['previewId']! as String,
        'b-1',
      ),
    );
    final u = ok(await call('orbit_preview_undo', {'history_id': first['historyId']}));
    expect(ok(await commit(u['previewId']! as String, 'u-1'))['status'], 'saved');
    expect(await stored('b-food'), food);

    final second = ok(
      await commit(
        ok(await call('orbit_preview_budget', {'amount': 2500000, 'month': '2026-11'}))['previewId']! as String,
        'b-2',
      ),
    );
    expect(await writes.undoFromPhone(second['historyId']! as String, expectedGeneration: 0), isNull);
    expect(await stored('b-all'), all);

    final third = ok(
      await commit(
        ok(await call('orbit_preview_budget', {'category_id': 'food', 'amount': 700000}))['previewId']! as String,
        'b-3',
      ),
    );
    final changed = await stored('b-food');
    await ledger.dao.upsertBudget(changed.copyWith(amount: 1));
    expect(
      await writes.undoFromPhone(third['historyId']! as String, expectedGeneration: 0),
      AgentEntryWrites.changedSince,
    );
  });
}
