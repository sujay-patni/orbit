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

import '../../../support/ledger_fixture.dart';

class _OwnedGuards extends LedgerGuards {
  const _OwnedGuards(this.owned);
  final Set<String> owned;
  @override
  Future<String?> trashIssue(List<String> ids) async => ids.any(owned.contains) ? 'Owned elsewhere.' : null;
}

/// F11 P2 wave31: orbit_preview_trash / orbit_preview_undo (Trash permission) + orbit_commit.
void main() {
  late TestLedger ledger;
  late AgentConnectionStore connections;
  late AgentRuntimeMcpReadEndpoint endpoint;
  late IssuedAgentConnection trasher, writer;
  late int now;
  var ids = 0;

  setUp(() async {
    ledger = await TestLedger.open(
      data: Fx.ledger(
        txs: [
          Fx.tx('t1'),
          Fx.tx('t2'),
          Fx.tx('t-bank', account: 'bank'),
          Fx.tx('t-owned'),
        ],
      ),
    );
    connections = AgentConnectionStore.forRuntime(ledger.runtime);
    trasher = await connections.create(
      name: 'Synthetic trasher',
      scopes: {AgentScope.read, AgentScope.write, AgentScope.trash},
      hiddenAccountIds: {'bank'},
      expectedGeneration: 0,
    );
    writer = await connections.create(
      name: 'Synthetic writer',
      scopes: {AgentScope.read, AgentScope.write},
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

  McpHttpRequest request(String key, String method, [Map<String, Object?> params = const {}]) => McpHttpRequest(
    'POST',
    {
      'Authorization': 'Bearer $key',
      'MCP-Protocol-Version': McpServer.modern,
      'Mcp-Method': method,
      if (method == 'tools/call') 'Mcp-Name': '${params['name']}',
    },
    jsonEncode({
      'jsonrpc': '2.0',
      'id': 1,
      'method': method,
      'params': {
        '_meta': {
          'io.modelcontextprotocol/protocolVersion': McpServer.modern,
          'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
        },
        ...params,
      },
    }),
  );
  Future<McpHttpResponse> raw(String tool, Map<String, Object?> args, String key) async {
    now += 2000;
    return endpoint.handle(request(key, 'tools/call', {'name': tool, 'arguments': args}));
  }

  Future<Map<String, Object?>> call(String tool, Map<String, Object?> args, {String? key}) async {
    final r = await raw(tool, args, key ?? trasher.key);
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

  Future<Map<String, Object?>> previewAndCommit(
    String tool,
    Map<String, Object?> args,
    String key, {
    String? as,
  }) async {
    final p = ok(await call(tool, args, key: as));
    return ok(await call('orbit_commit', {'preview_id': p['previewId'], 'request_key': key}, key: as));
  }

  Future<Set<String>> live() async => {for (final t in (await ledger.dao.snapshot()).txs) t.id};
  Future<Set<String>> bin() async => {for (final t in await ledger.dao.allTrash()) t.id};
  Future<List<AgentChange>> history() => AgentHistoryStore(ledger.db).page();
  const lunch = {
    'type': 'expense',
    'account_id': 'cash',
    'amount': 45000,
    'date': '2026-11-04',
    'category_id': 'food',
    'note': 'Synthetic',
  };

  test('trash tools are listed only with the Trash permission and refused without it', () async {
    Future<List<String>> names(String key) async {
      final list = ((await endpoint.handle(request(key, 'tools/list'))).body!['result'] as Map)['tools'] as List;
      return [for (final t in list) (t as Map)['name'] as String];
    }

    expect(await names(trasher.key), containsAll(['orbit_preview_trash', 'orbit_preview_undo']));
    expect(await names(writer.key), isNot(contains('orbit_preview_trash')));
    final hints =
        (((await endpoint.handle(request(trasher.key, 'tools/list'))).body!['result'] as Map)['tools'] as List)
                .cast<Map<String, Object?>>()
                .singleWhere((t) => t['name'] == 'orbit_preview_trash')['annotations']
            as Map;
    expect(hints['destructiveHint'], true);
    final r = await raw('orbit_preview_trash', {
      'entry_ids': ['t1'],
    }, writer.key);
    expect((r.status, (r.body!['error'] as Map)['code']), (400, -32602));
    expect(await bin(), isEmpty);
  });

  test('trash: preview moves nothing; commit moves once with history; undo restores; replays are once', () async {
    final p = ok(
      await call('orbit_preview_trash', {
        'entry_ids': ['t1', 't2'],
      }),
    );
    expect(p['summary'], '2 entries');
    expect(await bin(), isEmpty);
    final c = ok(await call('orbit_commit', {'preview_id': p['previewId'], 'request_key': 'tr-1'}));
    expect((c['status'], (c['entryIds']! as List).join(',')), ('saved', 't1,t2'));
    expect(await bin(), {'t1', 't2'});
    expect(await live(), isNot(contains('t1')));
    final h = (await history()).single;
    expect((h.tool, h.entryIds.join(','), h.summary), ('orbit_move_to_trash', 't1,t2', 'Moved to Trash: 2 entries'));
    expect(
      ok(await call('orbit_commit', {'preview_id': p['previewId'], 'request_key': 'tr-1'}))['status'],
      'already_saved',
    );

    final u = await previewAndCommit('orbit_preview_undo', {'history_id': c['historyId']}, 'un-1');
    expect(u['status'], 'saved');
    expect(await bin(), isEmpty);
    expect(await live(), containsAll(['t1', 't2']));
    final rows = await history();
    final undo = rows.singleWhere((r) => r.tool == 'orbit_undo');
    expect((undo.undoOf, undo.entryIds.join(',')), (c['historyId'], 't1,t2'));
    expect(rows.singleWhere((r) => r.id == c['historyId']).undone, true);
    // Undone once: a second undo and an undo of the undo are refused.
    expect(
      refusal(await call('orbit_preview_undo', {'history_id': c['historyId']})),
      'This change was already undone.',
    );
    expect(refusal(await call('orbit_preview_undo', {'history_id': undo.id})), 'An undo cannot be undone.');
  });

  test('trash refusals: hidden, missing, owned, bad arguments, changed since preview', () async {
    for (final (args, message) in <(Map<String, Object?>, String)>[
      (
        {
          'entry_ids': ['t-bank'],
        },
        AgentEntryWrites.unknownEntry,
      ),
      (
        {
          'entry_ids': ['missing'],
        },
        AgentEntryWrites.unknownEntry,
      ),
      ({'entry_ids': <String>[]}, 'entry_ids must be a list of 1–100 entry ids.'),
      ({'entry_ids': List.generate(101, (i) => 'x$i')}, 'entry_ids must be a list of 1–100 entry ids.'),
      (
        {
          'entry_ids': ['t1'],
          'all': true,
        },
        'Unsupported argument.',
      ),
    ]) {
      expect(refusal(await call('orbit_preview_trash', args)), message, reason: '$args');
    }
    ledger.store.guards = const _OwnedGuards({'t-owned'});
    expect(
      refusal(
        await call('orbit_preview_trash', {
          'entry_ids': ['t1', 't-owned'],
        }),
      ),
      AgentEntryWrites.linkedMessage,
    );
    final p = ok(
      await call('orbit_preview_trash', {
        'entry_ids': ['t1'],
      }),
    );
    final t1 = (await ledger.dao.txsByIds(['t1'])).single;
    await ledger.dao.upsertTx(t1.copyWith(note: 'Edited on the phone', updatedAt: t1.updatedAt + 1));
    expect(
      refusal(await call('orbit_commit', {'preview_id': p['previewId'], 'request_key': 'tr-x'})),
      LedgerStore.changedMessage,
    );
    expect(await bin(), isEmpty);
    expect(await history(), isEmpty);
  });

  test('undo an added entry (to Trash) and an edit (previous values); refused once changed on the phone', () async {
    final added = await previewAndCommit('orbit_preview_entry', lunch, 'a-1');
    final entryId = (added['entryIds']! as List).single as String;
    final edited = await previewAndCommit('orbit_preview_edit', {'entry_id': 't1', 'note': 'Agent note'}, 'e-1');

    final undoEdit = await previewAndCommit('orbit_preview_undo', {'history_id': edited['historyId']}, 'u-1');
    expect(undoEdit['status'], 'saved');
    expect((await ledger.dao.txsByIds(['t1'])).single.note, '');
    final undoAdd = await previewAndCommit('orbit_preview_undo', {'history_id': added['historyId']}, 'u-2');
    expect(undoAdd['entryIds'], [entryId]);
    expect(await bin(), {entryId});

    // Changed on the phone after the agent's edit: undo refused, nothing touched.
    final e2 = await previewAndCommit('orbit_preview_edit', {'entry_id': 't2', 'note': 'Agent note'}, 'e-2');
    final t2 = (await ledger.dao.txsByIds(['t2'])).single;
    await ledger.dao.upsertTx(t2.copyWith(note: 'Phone note', updatedAt: t2.updatedAt + 1));
    expect(refusal(await call('orbit_preview_undo', {'history_id': e2['historyId']})), AgentEntryWrites.changedSince);
    final a2 = await previewAndCommit('orbit_preview_entry', lunch, 'a-2');
    final id2 = (a2['entryIds']! as List).single as String;
    final stored = (await ledger.dao.txsByIds([id2])).single;
    await ledger.dao.upsertTx(stored.copyWith(amount: 50000, updatedAt: stored.updatedAt + 1));
    expect(refusal(await call('orbit_preview_undo', {'history_id': a2['historyId']})), AgentEntryWrites.changedSince);
    expect((await ledger.dao.txsByIds(['t2'])).single.note, 'Phone note');
  });

  test('undo is limited to own changes and needs the Trash permission; refusals use no write slot', () async {
    final added = await previewAndCommit('orbit_preview_entry', lunch, 'a-1', as: writer.key);
    expect(refusal(await call('orbit_preview_undo', {'history_id': added['historyId']})), 'Unknown change.');
    expect(refusal(await call('orbit_preview_undo', {'history_id': 'nope'})), 'Unknown change.');
    final r = await raw('orbit_preview_undo', {'history_id': added['historyId']}, writer.key);
    expect(r.status, 400);
    // Permission removed between preview and commit: refused in the block.
    final mine = await previewAndCommit('orbit_preview_entry', lunch, 'a-2');
    final p = ok(await call('orbit_preview_undo', {'history_id': mine['historyId']}));
    await connections.updateOptions(
      trasher.connection.id,
      name: 'Synthetic trasher',
      scopes: {AgentScope.read, AgentScope.write},
      hiddenAccountIds: {'bank'},
      hideNotes: false,
      askOnPhone: false,
      expectedGeneration: 0,
    );
    expect(
      refusal(await call('orbit_commit', {'preview_id': p['previewId'], 'request_key': 'u-1'})),
      AgentEntryWrites.noTrash,
    );
    expect((await history()).where((h) => h.tool == 'orbit_undo'), isEmpty);
    // Only this connection's one add used a write slot: 29 more saves fit, the next does not.
    for (var i = 0; i < 29; i++) {
      final a = await previewAndCommit('orbit_preview_entry', lunch, 'n-$i');
      expect(a['status'], 'saved');
    }
    final over = ok(await call('orbit_preview_entry', lunch));
    expect(
      refusal(await call('orbit_commit', {'preview_id': over['previewId'], 'request_key': 'n-29'})),
      AgentEntryWrites.writeLimitMessage,
    );
  });

  test('phone undo: any connection, hidden accounts no limit, refused when changed, applied once', () async {
    final writes = AgentEntryWrites(ledger.store, connections, newId: () => 'p-${ids++}');
    final added = await previewAndCommit('orbit_preview_entry', lunch, 'a-1', as: writer.key);
    final entryId = (added['entryIds']! as List).single as String;
    expect(await writes.undoFromPhone(added['historyId']! as String, expectedGeneration: 0), isNull);
    expect(await bin(), {entryId});
    final rows = await history();
    final undo = rows.singleWhere((r) => r.tool == 'orbit_undo');
    expect(
      (undo.connectionId, undo.connectionName, undo.undoOf),
      (AgentEntryWrites.phoneConnectionId, AgentEntryWrites.phoneName, added['historyId']),
    );
    expect(rows.singleWhere((r) => r.id == added['historyId']).undone, true);
    // Retried from the phone: same source, nothing written again.
    expect(await writes.undoFromPhone(added['historyId']! as String, expectedGeneration: 0), isNull);
    expect((await history()).where((r) => r.tool == 'orbit_undo'), hasLength(1));
    // An agent cannot undo the phone's undo, nor the change again.
    expect(refusal(await call('orbit_preview_undo', {'history_id': undo.id})), 'Unknown change.');

    // The trasher hides 'bank', but the owner can undo its trash of a bank entry made by another route.
    final unhidden = await connections.create(
      name: 'Bank trasher',
      scopes: {AgentScope.read, AgentScope.write, AgentScope.trash},
      expectedGeneration: 0,
    );
    final trashed = await previewAndCommit(
      'orbit_preview_trash',
      {
        'entry_ids': ['t-bank'],
      },
      'tr-1',
      as: unhidden.key,
    );
    expect(await writes.undoFromPhone(trashed['historyId']! as String, expectedGeneration: 0), isNull);
    expect(await live(), contains('t-bank'));

    final edited = await previewAndCommit('orbit_preview_edit', {'entry_id': 't1', 'note': 'Agent note'}, 'e-1');
    final t1 = (await ledger.dao.txsByIds(['t1'])).single;
    await ledger.dao.upsertTx(t1.copyWith(note: 'Phone note', updatedAt: t1.updatedAt + 1));
    expect(
      await writes.undoFromPhone(edited['historyId']! as String, expectedGeneration: 0),
      AgentEntryWrites.changedSince,
    );
    expect(await writes.undoFromPhone('missing', expectedGeneration: 0), 'Unknown change.');
  });
}
