import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_entry_writes.dart';
import 'package:orbit/features/agent/data/agent_history.dart';
import 'package:orbit/features/agent/data/agent_runtime_mcp_read_endpoint.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

/// Another feature owns [owned] (shared expense, trade, goal, captured bill): it refuses to trash them.
class _OwnedGuards extends LedgerGuards {
  const _OwnedGuards(this.owned);
  final Set<String> owned;
  @override
  Future<String?> trashIssue(List<String> ids) async => ids.any(owned.contains) ? 'Owned elsewhere.' : null;
}

/// F11 P2 wave30: recategorise / retag / edit note through orbit_preview_edit + orbit_commit.
void main() {
  late TestLedger ledger;
  late AgentConnectionStore connections;
  late AgentRuntimeMcpReadEndpoint endpoint;
  late IssuedAgentConnection writer;
  late int now;
  var ids = 0;

  const travel = Category(
    id: 'travel',
    name: 'Travel',
    type: TxType.expense,
    parentId: null,
    sortOrder: 1,
    archived: false,
  );
  const salary = Category(
    id: 'salary',
    name: 'Salary',
    type: TxType.income,
    parentId: null,
    sortOrder: 2,
    archived: false,
  );

  setUp(() async {
    ledger = await TestLedger.open(
      data: Fx.ledger(
        txs: [
          Fx.tx('t1'),
          Fx.tx('t-bank', account: 'bank'),
          Fx.tx('t-move', type: TxType.transfer, category: null, to: 'bank'),
          Fx.tx('t-owned'),
        ],
        categories: const [Fx.food, travel, salary],
      ),
    );
    connections = AgentConnectionStore.forRuntime(ledger.runtime);
    writer = await connections.create(
      name: 'Synthetic writer',
      scopes: {AgentScope.read, AgentScope.write},
      hiddenAccountIds: {'bank'},
      expectedGeneration: 0,
    );
    now = 0;
    endpoint = AgentRuntimeMcpReadEndpoint(
      ledger.runtime,
      connections: connections,
      limiter: AgentRateLimiter(elapsedMilliseconds: () => now),
    );
    endpoint.attachWrites(AgentEntryWrites(ledger.store, connections, newId: () => 'w-${ids++}'));
    endpoint.setAccessEnabled(true);
  });
  tearDown(() => ledger.close());

  McpHttpRequest request(String key, Map<String, Object?> params) => McpHttpRequest(
    'POST',
    {
      'Authorization': 'Bearer $key',
      'MCP-Protocol-Version': McpServer.modern,
      'Mcp-Method': 'tools/call',
      'Mcp-Name': '${params['name']}',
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
        ...params,
      },
    }),
  );
  Future<Map<String, Object?>> call(String tool, Map<String, Object?> args, {String? key}) async {
    now += 2000;
    final r = await endpoint.handle(request(key ?? writer.key, {'name': tool, 'arguments': args}));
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

  Future<Map<String, Object?>> edit(Map<String, Object?> args) => call('orbit_preview_edit', args);
  Future<Map<String, Object?>> commit(String id, String key) =>
      call('orbit_commit', {'preview_id': id, 'request_key': key});
  Future<Tx> entry(String id) async => (await ledger.dao.txsByIds([id])).single;
  Future<List<AgentChange>> history() => AgentHistoryStore(ledger.db).page();

  test('preview edit saves nothing; commit recategorises, retags and edits the note once', () async {
    final before = await entry('t1');
    final p = ok(
      await edit({
        'entry_id': 't1',
        'category_id': 'travel',
        'tags': ['trip'],
        'note': 'Synthetic taxi',
      }),
    );
    expect(p['summary'], contains('category Food → Travel'));
    expect(p['summary'], contains('tags none → Trip'));
    expect(p['summary'], contains('note changed'));
    expect(await entry('t1'), before);
    expect(await history(), isEmpty);

    final saved = ok(await commit(p['previewId']! as String, 'e-1'));
    expect(saved['status'], 'saved');
    expect(saved['entryIds'], ['t1']);
    final after = await entry('t1');
    expect(
      (after.categoryId, after.tags, after.note, after.amount, after.accountId),
      ('travel', 'trip', 'Synthetic taxi', before.amount, before.accountId),
    );
    final h = (await history()).single;
    expect((h.tool, h.requestKey, h.entryIds.join(',')), ('orbit_edit_entry', 'e-1', 't1'));
    expect(h.summary, startsWith('Edited '));
    expect(h.before, {'entry_id': 't1', 'category_id': 'food', 'tags': '', 'note': ''});
    expect(h.after, {'entry_id': 't1', 'category_id': 'travel', 'tags': 'trip', 'note': 'Synthetic taxi'});

    expect(ok(await commit(p['previewId']! as String, 'e-1'))['status'], 'already_saved');
    expect(refusal(await commit(p['previewId']! as String, 'e-2')), startsWith('Preview not found'));
    expect(await history(), hasLength(1));

    // Tags [] clears them; only what was asked changes.
    final clear = ok(await edit({'entry_id': 't1', 'tags': <String>[]}));
    ok(await commit(clear['previewId']! as String, 'e-3'));
    final cleared = await entry('t1');
    expect((cleared.tags, cleared.categoryId, cleared.note), ('', 'travel', 'Synthetic taxi'));
  });

  test('an entry changed after the preview is refused, and the refusal uses no write slot', () async {
    final p = ok(await edit({'entry_id': 't1', 'note': 'Agent note'}));
    final stored = await entry('t1');
    await ledger.dao.upsertTx(stored.copyWith(note: 'Changed on the phone', updatedAt: stored.updatedAt + 1));
    expect(refusal(await commit(p['previewId']! as String, 'c-1')), LedgerStore.changedMessage);
    expect((await entry('t1')).note, 'Changed on the phone');
    expect(await history(), isEmpty);
    // A fresh preview of the new state saves; 30 real saves fit in the hour, so the refusal took no slot.
    for (var i = 0; i < 30; i++) {
      final next = ok(await edit({'entry_id': 't1', 'note': 'Agent note $i'}));
      expect(ok(await commit(next['previewId']! as String, 'n-$i'))['status'], 'saved');
    }
    final over = ok(await edit({'entry_id': 't1', 'note': 'One too many'}));
    expect(refusal(await commit(over['previewId']! as String, 'n-30')), AgentEntryWrites.writeLimitMessage);
  });

  test('refusals: unknown or hidden entry, transfer category, wrong category type, tags, arguments', () async {
    final before = await ledger.dao.snapshot();
    for (final (args, message) in <(Map<String, Object?>, Object)>[
      ({'entry_id': 'missing', 'note': 'x'}, AgentEntryWrites.unknownEntry),
      ({'entry_id': 't-bank', 'note': 'x'}, AgentEntryWrites.unknownEntry),
      ({'entry_id': 't-move', 'category_id': 'travel'}, AgentEntryWrites.unknownEntry), // to-side hidden
      ({'entry_id': 't1'}, 'Give at least one of category_id, tags or note.'),
      ({'entry_id': 't1', 'amount': 5}, 'Unsupported argument.'),
      ({'entry_id': 't1', 'tags': 'trip'}, 'tags must be a list of at most 50 tag ids.'),
      (
        {
          'entry_id': 't1',
          'tags': ['system_prepayment'],
        },
        'Unknown tag.',
      ),
      (
        {
          'entry_id': 't1',
          'tags': ['nope'],
        },
        'A selected tag is no longer available. Choose your tags again before saving.',
      ),
      ({'entry_id': 't1', 'category_id': 'salary'}, contains('no longer available')),
      ({'entry_id': 't1', 'note': 'x' * 501}, 'note must be text of at most 500 characters.'),
    ]) {
      expect(refusal(await edit(args)), message, reason: '$args');
    }
    await connections.updateOptions(
      writer.connection.id,
      name: 'Synthetic writer',
      scopes: {AgentScope.read, AgentScope.write},
      hiddenAccountIds: const {},
      hideNotes: true,
      askOnPhone: false,
      expectedGeneration: 0,
    );
    expect(refusal(await edit({'entry_id': 't-move', 'category_id': 'travel'})), 'A transfer has no category.');
    expect(refusal(await edit({'entry_id': 't1', 'note': 'x'})), contains('cannot see notes'));
    expect((await ledger.dao.snapshot()).txs, before.txs);
    expect(await history(), isEmpty);
  });

  test('entries another feature owns (shared, trade, goal, captured) are refused at preview and commit', () async {
    ledger.store.guards = const _OwnedGuards({'t-owned'});
    expect(refusal(await edit({'entry_id': 't-owned', 'note': 'x'})), AgentEntryWrites.linkedMessage);
    ledger.store.guards = const _OwnedGuards({});
    final p = ok(await edit({'entry_id': 't-owned', 'note': 'x'}));
    ledger.store.guards = const _OwnedGuards({'t-owned'});
    expect(refusal(await commit(p['previewId']! as String, 'o-1')), AgentEntryWrites.linkedMessage);
    expect((await entry('t-owned')).note, '');
    expect(await history(), isEmpty);
  });

  test('hiding the account after the preview refuses the commit', () async {
    final p = ok(await edit({'entry_id': 't1', 'note': 'x'}));
    await connections.updateOptions(
      writer.connection.id,
      name: 'Synthetic writer',
      scopes: {AgentScope.read, AgentScope.write},
      hiddenAccountIds: {'cash', 'bank'},
      hideNotes: false,
      askOnPhone: false,
      expectedGeneration: 0,
    );
    expect(refusal(await commit(p['previewId']! as String, 'h-1')), AgentEntryWrites.unknownEntry);
    expect(await history(), isEmpty);
  });
}
