import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_entry_writes.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/presentation/agent_desktop_service.dart';
import 'package:orbit/features/agent/presentation/agent_routes.dart';
import 'package:orbit/features/agent/presentation/agent_screens.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/security_host.dart';

import '../../../app/shell_test.dart' show FakePrivacy, FakeAuth;
import '../../../support/ledger_fixture.dart' show Fx;
import '../../more/more_test_host.dart';
import 'agent_desktop_service_test.dart' show Notice;

void main() {
  late MoreTestHost host;
  late AgentDesktopService service;
  late FakeAuth auth;
  // Same bounded widget-pump/real-I/O drain pattern used by wave23 trading screens.
  Future<void> flush(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  Future<T?> drive<T>(WidgetTester t, Future<T> Function() action) async {
    bool done = false;
    T? value;
    Object? error;
    unawaited(
      action().then(
        (v) {
          value = v;
          done = true;
        },
        onError: (Object e) {
          error = e;
          done = true;
        },
      ),
    );
    for (var i = 0; i < 60 && !done; i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(done, true, reason: 'Operation must drain while both timer zones advance');
    if (error != null) Error.throwWithStackTrace(error!, StackTrace.current);
    return value;
  }

  Future<void> boot(WidgetTester t, {String route = 'agents', bool actualRegistry = false}) async {
    host = MoreTestHost();
    auth = FakeAuth();
    await host.boot(
      t,
      route: route,
      groups: const [Fx.group],
      accounts: const [Fx.cash, Fx.bank],
      categories: const [Fx.food],
      securityPreferences: SecurityPreferences(MemoryKeyValueStore()),
      windowPrivacy: FakePrivacy(),
      authenticator: auth,
      seed: () async {
        service = actualRegistry
            ? AgentDesktopService.of(host.runtime)
            : AgentDesktopService(host.runtime, notice: Notice(), observeLifecycle: false);
      },
      testRoutes: actualRegistry
          ? {
              for (final pattern in RouteTable.patterns.where((p) => p.startsWith('agents') || p == 'pcManager'))
                pattern: (context, route) {
                  final match = RouteTable.match(RouteSettings(name: route.name, arguments: route.arguments))!;
                  return match.$1(context, match.$2);
                },
            }
          : {...agentRoutes, 'agents': orbitRoute((c, r) => AgentsScreen(service: service), tab: 'more')},
    );
    await flush(t);
  }

  Future<void> tap(WidgetTester t, String label) async {
    final finder = find.text(label);
    await t.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(finder.last);
    await t.pumpAndSettle();
    await t.tap(finder.last);
    await flush(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await t.runAsync(service.disposeService);
    await t.runAsync(() => AgentDesktopService.disposeFor(host.runtime));
    await host.close(t);
  }

  testWidgets('More Agents tile and legacy pcManager alias open the actual registered default-off screen', (t) async {
    await boot(t, route: 'more', actualRegistry: true);
    try {
      expect(find.text('Agents'), findsOneWidget);
      expect(find.text('PC Manager'), findsNothing);
      await tap(t, 'Agents');
      expect(host.nav.current, 'agents');
      expect(find.text('Agent access'), findsOneWidget);
      expect(find.text('Connect an agent'), findsOneWidget);
      expect(find.byType(Switch).first.evaluate().single.widget, isA<Switch>().having((s) => s.value, 'off', false));
      expect(service.enabled, false);
      await t.tap(find.byTooltip('Back'));
      await flush(t);
      expect(host.nav.current, 'more');
      unawaited(host.nav.push<void>('pcManager'));
      await flush(t);
      expect(host.nav.current, 'pcManager');
      expect(find.text('Agent access'), findsOneWidget);
      expect(service.enabled, false);
      expect(find.textContaining('PC access is not available yet'), findsNothing);
      await t.tap(find.byTooltip('Back'));
      await flush(t);
      expect(host.nav.current, 'more');
    } finally {
      await close(t);
    }
  });

  testWidgets('History lists agent changes and Undo on the phone reverts one once', (t) async {
    await boot(t);
    try {
      final added = await drive(t, () async {
        final connections = AgentConnectionStore.forRuntime(host.runtime);
        final writer = (await connections.create(
          name: 'Synthetic UI writer',
          scopes: {AgentScope.read, AgentScope.write},
          expectedGeneration: host.runtime.datasetGeneration.value,
        )).connection;
        final writes = AgentEntryWrites(host.store, connections);
        final p = await writes.preview(writer, {
          'type': 'expense',
          'account_id': 'cash',
          'amount': 45000,
          'date': '2026-11-04',
          'category_id': 'food',
        }, expectedGeneration: host.runtime.datasetGeneration.value);
        return writes.commit(writer, previewId: p['previewId']! as String, requestKey: 'ui-1');
      });
      final entryId = (added!['entryIds']! as List).single as String;
      await tap(t, 'History');
      expect(host.nav.current, 'agents/history');
      expect(find.textContaining('Added expense'), findsOneWidget);
      expect(find.textContaining('Synthetic UI writer · '), findsOneWidget);
      await tap(t, 'Undo');
      expect(find.text('Undo this change?'), findsOneWidget);
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Undo')));
      await flush(t);
      await drive(t, () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await flush(t);
      expect(find.textContaining(' · Undone'), findsOneWidget);
      expect(find.textContaining('Undid: Added expense'), findsOneWidget);
      expect(find.textContaining('You, on the phone'), findsOneWidget);
      final trash = await drive(t, () => host.store.dao.allTrash());
      expect(trash!.map((r) => r.id), [entryId]);
      expect(find.widgetWithText(TextButton, 'Undo'), findsNothing);
    } finally {
      await close(t);
    }
  });

  testWidgets('create key once, persist privacy options, revisit and revoke through real store', (t) async {
    await boot(t);
    try {
      expect(service.enabled, false);
      expect(RouteTable.specIn(agentRoutes, 'agents').bar, false);
      await tap(t, 'Connect an agent');
      await t.enterText(find.byType(TextField), 'Synthetic UI agent');
      await tap(t, 'Hide notes and descriptions');
      await tap(t, 'Create key');
      expect(find.byKey(const ValueKey('agent-one-time-key')), findsOneWidget);
      final store = AgentConnectionStore.forRuntime(host.runtime);
      final all = (await drive(t, () => store.all(expectedGeneration: 0)))!;
      expect(all.single.hideNotes, true);
      await tap(t, 'Done');
      expect(find.byKey(const ValueKey('agent-one-time-key')), findsNothing);
      await tap(t, 'Synthetic UI agent');
      expect(find.byKey(const ValueKey('agent-one-time-key')), findsNothing);
      await tap(t, 'Revoke connection');
      final revoked = (await drive(t, () => store.all(expectedGeneration: 0)))!;
      expect(revoked.single.revokedAt, isNotNull);
    } finally {
      await close(t);
    }
  });

  testWidgets('pending create cannot reveal a key after background and resume', (t) async {
    await boot(t);
    final release = Completer<void>();
    Future<void>? held;
    try {
      await tap(t, 'Connect an agent');
      await t.enterText(find.byType(TextField), 'Synthetic deferred agent');
      final createKey = find.text('Create key');
      await t.scrollUntilVisible(createKey, 200, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(createKey);
      await t.pumpAndSettle();
      final entered = Completer<void>();
      held = host.runtime.boundary.read(() async {
        entered.complete();
        await release.future;
      });
      await entered.future;
      await t.tap(createKey);
      await t.pump();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      release.complete();
      await drive(t, () => held!);
      await flush(t);
      expect(find.byKey(const ValueKey('agent-one-time-key')), findsNothing);
      expect(find.textContaining('Key hidden.'), findsOneWidget);
      final store = AgentConnectionStore.forRuntime(host.runtime);
      expect((await drive(t, () => store.all(expectedGeneration: 0)))!.single.name, 'Synthetic deferred agent');
      await tap(t, 'Revoke connection');
      expect((await drive(t, () => store.all(expectedGeneration: 0)))!.single.revokedAt, isNotNull);
    } finally {
      if (!release.isCompleted) release.complete();
      if (held != null) await drive(t, () => held!);
      await close(t);
    }
  });

  testWidgets('explicit unlocked UI enable works, foreground app lock keeps access, stop is explicit', (t) async {
    await boot(t);
    try {
      await t.tap(find.byType(Switch).first);
      await flush(t);
      expect(service.enabled, true);
      expect(find.textContaining('adb forward'), findsOneWidget);
      final security = SecurityHost.of(t.element(find.text('Agent access')));
      expect(await drive(t, () => security.changePolicy(security.snapshot.policy!.copyWith(lockEnabled: true))), true);
      auth.answer = false;
      security.lockNow();
      await flush(t);
      expect(security.contentAllowed, false);
      expect(service.enabled, true);
      await drive(t, service.disable);
      expect(service.enabled, false);
    } finally {
      await close(t);
    }
  });
}
