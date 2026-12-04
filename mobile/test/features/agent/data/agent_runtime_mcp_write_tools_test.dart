import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_entry_writes.dart';
import 'package:orbit/features/agent/data/agent_history.dart';
import 'package:orbit/features/agent/data/agent_runtime_mcp_read_endpoint.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

/// F11 P2 MCP wiring: orbit_preview_entry / orbit_commit on the runtime endpoint (ruling 33).
void main() {
  late TestLedger ledger;
  late AgentConnectionStore connections;
  late AgentRuntimeMcpReadEndpoint endpoint;
  late IssuedAgentConnection writer, reader;
  late int now;
  var ids = 0;

  setUp(() async {
    ledger = await TestLedger.open();
    connections = AgentConnectionStore(
      ledger.db,
      ledger.runtime.boundary,
      ledger.runtime.datasetGeneration,
      isReady: () => ledger.runtime.startup.value is StartupReady,
    );
    writer = await connections.create(
      name: 'Synthetic writer',
      scopes: {AgentScope.read, AgentScope.write},
      expectedGeneration: 0,
    );
    reader = await connections.create(name: 'Synthetic reader', expectedGeneration: 0);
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

  const lunch = {
    'type': 'expense',
    'account_id': 'cash',
    'amount': 45000,
    'date': '2026-11-04',
    'category_id': 'food',
    'note': 'Synthetic lunch',
  };

  McpHttpRequest request(String method, String key, [Map<String, Object?> params = const {}]) => McpHttpRequest(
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
  Future<McpHttpResponse> call(String tool, Map<String, Object?> args, {String? key}) => endpoint
      .handle(request('tools/call', key ?? writer.key, {'name': tool, 'arguments': args}))
      .timeout(const Duration(seconds: 10));
  Map<String, Object?> result(McpHttpResponse r) {
    expect(r.status, 200);
    return (r.body!['result'] as Map).cast<String, Object?>();
  }

  Map<String, Object?> ok(McpHttpResponse r) {
    final res = result(r);
    expect(res['isError'], false, reason: '${res['content']}');
    return (res['structuredContent'] as Map).cast<String, Object?>();
  }

  String refusal(McpHttpResponse r) {
    final res = result(r);
    expect(res['isError'], true);
    return ((res['content'] as List).single as Map)['text'] as String;
  }

  Future<String> preview([Map<String, Object?> args = lunch]) async =>
      ok(await call('orbit_preview_entry', args))['previewId']! as String;
  Future<McpHttpResponse> commit(String previewId, String key) =>
      call('orbit_commit', {'preview_id': previewId, 'request_key': key});
  Future<int> entries() async => (await ledger.dao.snapshot()).txs.length;
  Future<List<AgentChange>> history() => AgentHistoryStore(ledger.db).page();
  Future<List<String>> toolNames(String key) async {
    final list = result(await endpoint.handle(request('tools/list', key)))['tools']! as List;
    return [for (final t in list) (t as Map)['name'] as String];
  }

  test('tool listing per scope: write tools only for write connections and only once attached', () async {
    expect(await toolNames(reader.key), isNot(contains('orbit_preview_entry')));
    expect(await toolNames(reader.key), hasLength(5));
    final names = await toolNames(writer.key);
    expect(names, hasLength(9));
    expect(names, containsAll(['orbit_preview_entry', 'orbit_commit']));
    final list = result(await endpoint.handle(request('tools/list', writer.key)))['tools']! as List;
    Map<String, Object?> hints(String name) =>
        list.cast<Map<String, Object?>>().singleWhere((t) => t['name'] == name)['annotations'] as Map<String, Object?>;
    expect(hints('orbit_preview_entry')['readOnlyHint'], true);
    expect(hints('orbit_commit')['readOnlyHint'], false);
    expect(hints('orbit_commit')['destructiveHint'], false);

    final bare = AgentRuntimeMcpReadEndpoint(ledger.runtime, connections: connections)..setAccessEnabled(true);
    final plain = result(await bare.handle(request('tools/list', writer.key)))['tools']! as List;
    expect(plain, hasLength(5));
    expect(
      () => bare.attachWrites(AgentEntryWrites(ledger.store, AgentConnectionStore.forRuntime(ledger.runtime))),
      throwsArgumentError,
    );
  });

  test('preview never writes; bad arguments come back as refusal text', () async {
    final before = await entries();
    final p = ok(await call('orbit_preview_entry', lunch));
    expect(p['previewId'], isA<String>());
    expect(p['summary'], contains('Cash'));
    expect(p['expiresInSeconds'], 600);
    expect(await entries(), before);
    expect(await history(), isEmpty);
    expect(
      refusal(await call('orbit_preview_entry', {...lunch, 'type': 'loan'})),
      'type must be expense, income or transfer.',
    );
    expect(refusal(await call('orbit_preview_entry', {...lunch, 'extra': 1})), 'Unsupported argument.');
    expect(refusal(await call('orbit_preview_entry', {...lunch, 'account_id': 'nope'})), 'Unknown account.');
    expect(refusal(await call('orbit_commit', {'preview_id': 'x'})), contains('request_key'));
    expect(refusal(await commit('never-issued', 'k-0')), 'Preview not found or expired. Preview again.');
    expect(await entries(), before);
  });

  test(
    'commit saves once with history; a literal resend and a new preview with the same key are already_saved',
    () async {
      final before = await entries();
      final id = await preview();
      final saved = ok(await commit(id, 'k-1'));
      expect(saved['status'], 'saved');
      final entryIds = (saved['entryIds']! as List).cast<String>();
      expect(entryIds, hasLength(1));
      expect(await entries(), before + 1);
      final h = (await history()).single;
      expect((h.connectionId, h.tool, h.requestKey), (writer.connection.id, 'orbit_add_entry', 'k-1'));

      final resend = ok(await commit(id, 'k-1'));
      expect(resend['status'], 'already_saved');
      expect(resend['entryIds'], entryIds);
      final again = ok(await commit(await preview(), 'k-1'));
      expect(again['status'], 'already_saved');
      expect(again['entryIds'], entryIds);
      expect(await entries(), before + 1);
      expect(await history(), hasLength(1));
      // A used preview with a new key is not a second save.
      expect(refusal(await commit(id, 'k-2')), 'Preview not found or expired. Preview again.');
      expect(await entries(), before + 1);
    },
  );

  test('write limit: 30 commits an hour, the 31st refused as text; previews and reads stay available', () async {
    final before = await entries();
    for (var i = 0; i < 30; i++) {
      now += 2000;
      final id = await preview();
      now += 2000;
      expect(ok(await commit(id, 'k-$i'))['status'], 'saved');
    }
    now += 2000;
    final held = await preview();
    now += 2000;
    expect(refusal(await commit(held, 'k-30')), AgentRuntimeMcpReadEndpoint.writeLimitMessage);
    expect(await entries(), before + 30);
    now += 2000;
    expect(ok(await call('orbit_list_accounts', const {})), isNotEmpty);
    // The refusal consumed no write slot and kept the preview; once the oldest write leaves the hour it saves.
    now = 2 * 2000 + 3600000;
    expect(ok(await commit(held, 'k-30'))['status'], 'saved');
    expect(await entries(), before + 31);
  });

  test('a read-only connection cannot preview or commit; losing write scope refuses the commit', () async {
    final before = await entries();
    for (final r in [
      await call('orbit_preview_entry', lunch, key: reader.key),
      await call('orbit_commit', {'preview_id': 'x', 'request_key': 'k'}, key: reader.key),
    ]) {
      expect(r.status, 400);
      expect((r.body!['error'] as Map)['code'], -32602);
    }
    final id = await preview();
    await connections.updateOptions(
      writer.connection.id,
      name: 'Synthetic writer',
      scopes: {AgentScope.read},
      hiddenAccountIds: const {},
      hideNotes: false,
      askOnPhone: false,
      expectedGeneration: 0,
    );
    expect((await commit(id, 'k-1')).status, 400);
    expect(await entries(), before);
    expect(await history(), isEmpty);
  });

  test('hiding the account after the preview refuses the commit', () async {
    final before = await entries();
    final id = await preview();
    await connections.updateOptions(
      writer.connection.id,
      name: 'Synthetic writer',
      scopes: {AgentScope.read, AgentScope.write},
      hiddenAccountIds: {'cash'},
      hideNotes: false,
      askOnPhone: false,
      expectedGeneration: 0,
    );
    expect(refusal(await commit(id, 'k-1')), 'Unknown account.');
    expect(await entries(), before);
    expect(await history(), isEmpty);
  });

  const move = {
    'type': 'transfer',
    'account_id': 'cash',
    'to_account_id': 'bank',
    'amount': 120000,
    'date': '2026-11-04',
  };
  Future<void> hide(Set<String> accounts) => connections.updateOptions(
    writer.connection.id,
    name: 'Synthetic writer',
    scopes: {AgentScope.read, AgentScope.write},
    hiddenAccountIds: accounts,
    hideNotes: false,
    askOnPhone: false,
    expectedGeneration: 0,
  );

  test('refused commits and already_saved replays use no write slot; real saves do', () async {
    final before = await entries();
    Future<McpHttpResponse> step(Future<McpHttpResponse> Function() f) {
      now += 2000;
      return f();
    }

    for (var i = 0; i < 10; i++) {
      expect(refusal(await step(() => commit('never-issued', 'bad-$i'))), startsWith('Preview not found'));
    }
    // Store refusal AFTER the slot was taken inside the block (destination deleted since the preview): released.
    now += 2000;
    final doomed = ok(await call('orbit_preview_entry', move))['previewId']! as String;
    await ledger.dao.upsertAccount(Fx.bank.copyWith(deleted: true));
    for (var i = 0; i < 5; i++) {
      final text = refusal(await step(() => commit(doomed, 'doomed-$i')));
      expect(text, isNot(AgentRuntimeMcpReadEndpoint.writeLimitMessage));
    }
    await ledger.dao.upsertAccount(Fx.bank);
    // Hidden after the preview: refused in the block before any slot.
    now += 2000;
    final hidden = await preview();
    await hide({'cash'});
    expect(refusal(await step(() => commit(hidden, 'hidden'))), 'Unknown account.');
    await hide(const {});

    now += 2000;
    final first = await preview();
    expect(ok(await step(() => commit(first, 'k-0')))['status'], 'saved');
    for (var i = 0; i < 10; i++) {
      expect(ok(await step(() => commit(first, 'k-0')))['status'], 'already_saved');
    }
    for (var i = 1; i < 30; i++) {
      now += 2000;
      final id = await preview();
      expect(ok(await step(() => commit(id, 'k-$i')))['status'], 'saved');
    }
    now += 2000;
    final held = await preview();
    expect(refusal(await step(() => commit(held, 'k-30'))), AgentRuntimeMcpReadEndpoint.writeLimitMessage);
    // At the limit a replay still answers already_saved (decided before the save block).
    expect(ok(await step(() => commit(first, 'k-0')))['status'], 'already_saved');
    expect(await entries(), before + 30);
    expect(await history(), hasLength(30));
  });

  test('transfer: preview saves nothing, commit saves one transfer once, replay already_saved', () async {
    final before = await entries();
    final p = ok(await call('orbit_preview_entry', move));
    expect(p['summary'], contains('Cash → Bank'));
    expect((p['entry']! as Map)['to_account_id'], 'bank');
    expect(await entries(), before);
    final id = p['previewId']! as String;
    final saved = ok(await commit(id, 't-1'));
    expect(saved['status'], 'saved');
    final entryIds = (saved['entryIds']! as List).cast<String>();
    final tx = (await ledger.dao.txsByIds(entryIds)).single;
    expect(
      (tx.type, tx.accountId, tx.toAccountId, tx.amount, tx.categoryId),
      (TxType.transfer, 'cash', 'bank', 120000, null),
    );
    final h = (await history()).single;
    expect((h.requestKey, h.entryIds.join(',')), ('t-1', entryIds.join(',')));
    expect(ok(await commit(id, 't-1'))['status'], 'already_saved');
    expect(await entries(), before + 1);
  });

  test('transfer refusals: arguments, hidden either side, currencies, hidden after preview', () async {
    final before = await entries();
    for (final (args, message) in <(Map<String, Object?>, String)>[
      ({...move, 'to_account_id': 'cash'}, 'A transfer needs two different accounts.'),
      ({...move}..remove('to_account_id'), 'to_account_id is required for a transfer.'),
      ({...move, 'category_id': 'food'}, 'A transfer has no category.'),
      ({...lunch, 'to_account_id': 'bank'}, 'to_account_id is only for transfers.'),
      ({...move, 'to_account_id': 'nope'}, 'Unknown account.'),
    ]) {
      expect(refusal(await call('orbit_preview_entry', args)), message, reason: '$args');
    }
    await ledger.dao.upsertAccount(
      const Account(id: 'usd', name: 'Dollars', groupId: 'g', currency: 'USD', hidden: false, sortOrder: 2),
    );
    expect(
      refusal(await call('orbit_preview_entry', {...move, 'to_account_id': 'usd'})),
      'Transfers between currencies are not supported yet.',
    );
    for (final side in ['cash', 'bank']) {
      await hide({side});
      expect(refusal(await call('orbit_preview_entry', move)), 'Unknown account.', reason: side);
    }
    await hide(const {});
    final id = ok(await call('orbit_preview_entry', move))['previewId']! as String;
    await hide({'bank'});
    expect(refusal(await commit(id, 't-1')), 'Unknown account.');
    expect(await entries(), before);
    expect(await history(), isEmpty);
  });

  test('a preview is single-use: two concurrent commits with different keys save once and use one slot', () async {
    final before = await entries();
    final id = await preview();
    final results = await Future.wait([commit(id, 'c-1'), commit(id, 'c-2')]);
    final saved = [
      for (final r in results)
        if (result(r)['isError'] == false) ok(r),
    ];
    final refused = [
      for (final r in results)
        if (result(r)['isError'] == true) refusal(r),
    ];
    expect(saved.single['status'], 'saved');
    expect(refused.single, 'This preview is already being saved.');
    expect(await entries(), before + 1);
    expect(await history(), hasLength(1));
    // The used preview is gone; only one write slot was taken: 29 more saves fit in the hour, the next does not.
    expect(refusal(await commit(id, 'c-3')), 'Preview not found or expired. Preview again.');
    for (var i = 0; i < 29; i++) {
      now += 2000;
      final next = await preview();
      now += 2000;
      expect(ok(await commit(next, 'n-$i'))['status'], 'saved');
    }
    now += 2000;
    final over = await preview();
    now += 2000;
    expect(refusal(await commit(over, 'n-29')), AgentRuntimeMcpReadEndpoint.writeLimitMessage);
    expect(await entries(), before + 30);
  });

  test('a commit that saves nothing frees the preview for a retry', () async {
    final id = await preview();
    await hide({'cash'});
    expect(refusal(await commit(id, 'r-1')), 'Unknown account.');
    await hide(const {});
    expect(ok(await commit(id, 'r-2'))['status'], 'saved');
    expect(await history(), hasLength(1));
  });

  test('switching access off drops open previews', () async {
    final id = await preview();
    endpoint
      ..setAccessEnabled(false)
      ..setAccessEnabled(true);
    expect(refusal(await commit(id, 'k-1')), 'Preview not found or expired. Preview again.');
    expect(await history(), isEmpty);
  });
}
