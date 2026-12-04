import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:doorbell/doorbell.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/agent/data/agent_gateway_catalog.dart';
import 'package:orbit/features/agent/data/agent_gateway_read_adapter.dart';
import 'package:orbit/features/agent/data/agent_gateway_store.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show TxType;
import 'package:sqlite3/sqlite3.dart' as raw;

import '../../../support/ledger_fixture.dart';
import 'agent_gateway_fixture.dart';

const _gateway = (issuer: 'https://synthetic.invalid', installId: 'synthetic-install');
const _grant = 'synthetic-grant';
const _client = 'synthetic-client';

CallContext _context(String id, {String grant = _grant, String client = _client, List<String>? scopes}) => CallContext(
  grant: CallGrant(grantId: grant, clientId: client, scopes: scopes ?? const [agentGatewayReadScope]),
  requestId: id,
  deadline: DateTime.now().add(const Duration(minutes: 1)),
);

void main() {
  late TestLedger ledger;
  late AgentGatewayStore store;
  late AgentGatewayReadAdapter adapter;
  late DateTime now;
  late bool eligible;

  setUp(() async {
    ledger = await TestLedger.open(
      data: Fx.ledger(
        txs: [
          Fx.tx('cash-entry').copyWith(note: 'synthetic hidden text'),
          Fx.tx('bank-entry', account: Fx.bank.id),
          Fx.tx('transfer-entry', type: TxType.transfer, to: Fx.bank.id, category: null),
        ],
      ),
    );
    now = DateTime(2026, 11, 30);
    eligible = true;
    store = AgentGatewayStore(gatewayRuntime(ledger.runtime), clock: () => now);
    adapter = AgentGatewayReadAdapter(
      store: store,
      gateway: _gateway,
      limiter: AgentRateLimiter(),
      eligible: () => eligible,
    );
  });
  tearDown(() => ledger.close());

  Future<void> stage() async {
    expect(
      await store.stage(
        _gateway,
        id: _grant,
        clientId: _client,
        clientLabel: 'Synthetic client',
        accounts: {Fx.cash.id},
        hideNotes: true,
        generation: 0,
        eligible: () => eligible,
      ),
      isTrue,
    );
  }

  Future<void> activate() async {
    expect(await store.activate(_grant, 0, () => eligible), isTrue);
  }

  test('the five-tool catalog uses real structured results and a positive account allowlist', () async {
    await stage();
    await activate();
    final catalog = orbitGatewayCatalog(audit: true, read: adapter.read);
    expect(catalog.app.id, 'app.orbit.audit');
    expect(orbitGatewayCatalog(audit: false, read: adapter.read).app.id, 'app.orbit');
    expect(catalog.scopes.single.id, agentGatewayReadScope);
    expect(catalog.resources, isEmpty);
    expect(catalog.tools.map((t) => t.name), [
      'orbit_list_accounts',
      'orbit_list_transactions',
      'orbit_list_categories',
      'orbit_list_tags',
      'orbit_list_recurring',
    ]);
    // The gateway shares the USB tool text, including non-Latin-1 characters (G2 PLAN §9.3).
    expect(catalog.tools.map((t) => t.description).join('\n'), contains('1–200'));
    for (final tool in catalog.tools) {
      expect(tool.maxPageSize, 200);
      expect(tool.annotations.readOnly && tool.annotations.idempotent, isTrue);
      expect(tool.scope, agentGatewayReadScope);
      final context = _context(tool.name);
      expect(await adapter.authorize(context), isTrue);
      final result = await tool.handler({}, context);
      expect(validateJson(result, tool.outputSchema!), isEmpty, reason: tool.name);
      final encoded = jsonEncode(result);
      switch (tool.name) {
        case 'orbit_list_accounts':
          expect(encoded, contains('"id":"cash"'));
          expect(encoded, isNot(contains('"id":"bank"')));
        case 'orbit_list_transactions':
          expect(encoded, contains('cash-entry'));
          for (final value in ['bank-entry', 'transfer-entry', 'synthetic hidden text']) {
            expect(encoded, isNot(contains(value)));
          }
          await expectLater(
            tool.handler({'text': 'hidden'}, context),
            throwsA(isA<ToolRefusal>()),
          );
      }
    }

    await ledger.runtime.boundary.mutate(
      () => ledger.db.customStatement('UPDATE accounts SET hidden = 1 WHERE id = ?', [Fx.cash.id]),
    );
    final context = _context('account hidden after approval');
    expect(await adapter.authorize(context), isTrue);
    final result = await adapter.read('orbit_list_accounts', {}, context) as Map<String, Object?>;
    expect(result['accounts'], isEmpty);
  });

  test('staged, foreign, forged and development grants fail closed and limits are per runtime', () async {
    await stage();
    expect(await adapter.authorize(_context('staged')), isFalse);
    expect(await store.activate(_grant, 0, () => false), isFalse);
    await activate();
    expect(await store.current(_grant, (issuer: 'https://other.invalid', installId: _gateway.installId), 0), isNull);
    expect(await adapter.authorize(_context('forged', client: 'other')), isFalse);
    expect(await adapter.authorize(_context('empty scope', scopes: [])), isFalse);
    expect(await adapter.authorize(_context('development', grant: 'dev')), isFalse);

    final limiter = AgentRateLimiter(elapsedMilliseconds: () => 0);
    AgentGatewayReadAdapter newSession() =>
        AgentGatewayReadAdapter(store: store, gateway: _gateway, limiter: limiter, eligible: () => eligible);
    final session = newSession();
    final admissions = await Future.wait([for (var i = 0; i < 61; i++) session.authorize(_context('call $i'))]);
    expect(admissions.where((allowed) => allowed), hasLength(60));
    expect(await newSession().authorize(_context('after reconnect')), isFalse);
  });

  test('a completed result loses egress eligibility before asynchronous revocation finishes', () async {
    await stage();
    await activate();
    final context = _context('egress');
    expect(await adapter.authorize(context), isTrue);
    expect(await adapter.read('orbit_list_accounts', {}, context), isA<Map<String, Object?>>());
    expect(adapter.canSend(context), isTrue);
    final revocation = store.revoke(_grant, 0);
    expect(adapter.canSend(context), isFalse);
    await revocation;
    expect(await adapter.authorize(_context('next call')), isFalse);
  });

  test('Restore fences egress synchronously and clears both device-only tables', () async {
    await stage();
    await activate();
    final context = _context('before restore');
    expect(await adapter.authorize(context), isTrue);
    await store.record((await store.current(_grant, _gateway, 0))!, 'synthetic-input', GatewayReadOutcome.failed, 0);
    final snapshot = await ledger.runtime.storage.capture();
    final prepared = await ledger.runtime.gateway.prepare(RestoreCandidate('Synthetic replacement', snapshot, true));
    final entered = Completer<void>(), release = Completer<void>();
    final blocked = ledger.runtime.boundary.read(() async {
      entered.complete();
      await release.future;
    });
    await entered.future;
    final pending = ledger.runtime.gateway.commit(prepared.token);
    try {
      expect(ledger.runtime.replacingDataset.value, isTrue);
      expect(ledger.runtime.datasetGeneration.value, 0);
      expect(adapter.canSend(context), isFalse);
    } finally {
      release.complete();
      await blocked;
    }
    expect(await pending, isA<RestoreSuccess>());
    expect(ledger.runtime.replacingDataset.value, isFalse);
    expect(ledger.runtime.datasetGeneration.value, 1);
    expect(await ledger.db.select(ledger.db.agentRemoteGrants).get(), isEmpty);
    expect(await ledger.db.select(ledger.db.agentRemoteActivity).get(), isEmpty);
  });

  test('activity only retains a bounded set of safe metadata', () async {
    await stage();
    await activate();
    final policy = (await store.current(_grant, _gateway, 0))!;
    for (var i = 0; i < 201; i++) {
      await store.record(policy, 'synthetic-private-input', GatewayReadOutcome.failed, 0);
    }
    final rows = await store.activity(0);
    expect(rows, hasLength(AgentGatewayStore.activityLimit));
    expect(rows.map((row) => row.tool).toSet(), {'request'});
    expect(rows.map((row) => row.clientLabel).toSet(), {'Synthetic client'});
    now = now.add(const Duration(days: 31));
    expect(await store.activity(0), isEmpty);
    await store.record(policy, 'orbit_list_tags', GatewayReadOutcome.delivered, 0);
    final retained = await ledger.db.select(ledger.db.agentRemoteActivity).get();
    expect(retained.single.tool, 'orbit_list_tags');
  });

  test('the v13-to-v16 app upgrade preserves ledger data and adds both tables', () async {
    // Test the installed database already opened by TestLedger: v13 goes through v14, v15 and v16.
    expect((await ledger.db.customSelect('PRAGMA user_version').getSingle()).data.values.single, 16);
    expect(await ledger.db.select(ledger.db.agentRemoteGrants).get(), isEmpty);
    expect(await ledger.db.select(ledger.db.agentRemoteActivity).get(), isEmpty);
    expect((await ledger.dao.snapshot()).accounts.map((account) => account.id), contains(Fx.cash.id));
  });

  test('v15 migration adds only device policy tables and preserves existing ledger rows', () async {
    final original = await ledger.dao.snapshot();
    final fixture = await File(ledger.path).copy('${ledger.dir.path}/v15.db');
    final sqlite = raw.sqlite3.open(fixture.path);
    try {
      sqlite.execute('DROP TABLE agent_remote_grants');
      sqlite.execute('DROP TABLE agent_remote_activity');
      sqlite.execute('PRAGMA user_version = 15');
    } finally {
      sqlite.close();
    }
    final upgraded = OrbitDatabase(NativeDatabase(fixture));
    try {
      await openChecked(upgraded);
      expect((await upgraded.customSelect('PRAGMA user_version').getSingle()).data.values.single, 16);
      expect(await upgraded.select(upgraded.agentRemoteGrants).get(), isEmpty);
      expect(await upgraded.select(upgraded.agentRemoteActivity).get(), isEmpty);
      expect(
        (await upgraded.select(upgraded.accounts).get()).map((account) => account.id),
        unorderedEquals(original.accounts.map((account) => account.id)),
      );
    } finally {
      await upgraded.close();
    }
  });
}
