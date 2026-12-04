import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_app.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/lock_controller.dart';
import 'package:orbit/features/security/presentation/security_host.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../app/shell_test.dart' show FakePrivacy, FakeAuth;

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

class _Store extends MemoryKeyValueStore {
  bool fail = false;
  int writes = 0;
  Completer<void>? gate;
  @override
  Future<void> write(Map<String, Object?> values) async {
    writes++;
    await gate?.future;
    if (fail) throw StateError('synthetic disk refusal');
    await super.write(values);
  }
}

class _Auth extends FakeAuth {
  Completer<bool>? pending;
  @override
  Future<bool> authenticate() async {
    calls++;
    return pending == null ? answer : pending!.future;
  }
}

void main() {
  late _Store store;
  late FakePrivacy privacy;
  late _Auth auth;
  late SecurityHostState host;
  Future<void> boot(WidgetTester t, {SecurityPolicy? policy}) async {
    late Directory tmp;
    late OrbitDatabase db;
    late OrbitRuntime runtime;
    store = _Store();
    privacy = FakePrivacy();
    auth = _Auth();
    await t.runAsync(() async {
      tmp = Directory.systemTemp.createTempSync('orbit_privacy');
      final raw = sqlite3.open('${tmp.path}/orbit.db');
      final sql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();
      for (final line in sql.split('\n')) {
        if (line.startsWith('CREATE') || line.startsWith('INSERT')) raw.execute(line);
      }
      raw.execute('PRAGMA user_version = 13');
      raw.close();
      db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
      runtime = await OrbitRuntime.create(
        db,
        tmp,
        settingsFile: MemoryKeyValueStore(),
        backupPrefs: MemoryKeyValueStore(),
        cipher: _Cipher(),
      );
      await runtime.start();
      if (policy != null) await SecurityPreferences(store).save(policy);
    });
    await t.pumpWidget(
      OrbitApp(
        runtime: runtime,
        securityPreferences: SecurityPreferences(store),
        privacy: privacy,
        authenticator: auth,
      ),
    );
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pumpAndSettle();
    host = t.state<SecurityHostState>(find.byType(SecurityHost));
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await InvestmentRepository.of(runtime).dispose();
      await db.close();
      tmp.deleteSync(recursive: true);
    });
  }

  testWidgets('privacy listener updates a navigator page on non-amount policy changes', (t) async {
    await boot(t);
    var updates = 0;
    void changed() => updates++;
    host.changes.addListener(changed);
    t
        .widget<OrbitShell>(find.byType(OrbitShell, skipOffstage: false).last)
        .nav
        .key
        .currentState!
        .push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: ListenableBuilder(
                listenable: host.changes,
                builder: (_, _) => Text('Grace ${host.snapshot.policy!.graceMillis}'),
              ),
            ),
          ),
        );
    await t.pumpAndSettle();
    expect(host.sdkInt, 35);
    expect(find.text('Grace 30000'), findsOneWidget);
    expect(await host.changePolicy(host.snapshot.policy!.copyWith(graceMillis: 60000)), isTrue);
    await t.pumpAndSettle();
    expect(find.text('Grace 60000'), findsOneWidget);
    expect(updates, greaterThanOrEqualTo(2));
    expect(host.message, isNull);
    host.changes.removeListener(changed);
  });
  for (final authenticated in [false, true]) {
    testWidgets('privacy save failure fails closed (${authenticated ? 'authenticated' : 'direct'})', (t) async {
      await boot(t);
      final before = host.snapshot.policy!;
      store.fail = true;
      final next = authenticated ? before.copyWith(lockEnabled: true) : before.copyWith(hideAmounts: true);
      expect(await host.changePolicy(next), isFalse);
      await t.pumpAndSettle();
      expect(host.snapshot.policy, before);
      expect(host.snapshot.phase, LockPhase.error);
      expect(host.contentAllowed, isFalse);
      expect(host.busy, isFalse);
      expect(host.message, 'Privacy settings could not be saved. Close and reopen Orbit to retry.');
      expect(find.text(host.message!), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(privacy.captures.last.secureWindow, isTrue);
      expect(auth.calls, authenticated ? 1 : 0);
    });
  }
  testWidgets('cancelled policy authentication leaves no invented error message', (t) async {
    await boot(t, policy: SecurityPolicy(lockEnabled: true));
    auth.answer = false;
    final writes = store.writes, before = host.snapshot.policy!;
    expect(await host.changePolicy(before.copyWith(allowScreenshots: true)), isFalse);
    await t.pumpAndSettle();
    expect(store.writes, writes);
    expect(host.snapshot.policy, before);
    expect(host.message, isNull);
    expect(find.textContaining('Not changed:'), findsNothing);
  });
  testWidgets('policy writes gate private content and reject overlapping changes', (t) async {
    await boot(t, policy: SecurityPolicy(allowScreenshots: true));
    expect(privacy.captures.last.secureWindow, isFalse);
    final gate = Completer<void>();
    store.gate = gate;
    final saving = host.changePolicy(host.snapshot.policy!.copyWith(hideAmounts: true));
    await t.pump();
    expect(host.busy, isTrue);
    expect(host.contentAllowed, isFalse);
    expect(privacy.captures.last.secureWindow, isTrue);
    expect(await host.changePolicy(host.snapshot.policy!.copyWith(allowScreenshots: false)), isFalse);
    gate.complete();
    expect(await saving, isTrue);
    await t.pumpAndSettle();
    expect(host.contentAllowed, isTrue);
    expect(host.snapshot.policy!.hideAmounts, isTrue);
    expect(host.snapshot.policy!.allowScreenshots, isTrue);
  });
  testWidgets('screen lock during authenticated save cannot resurrect private content', (t) async {
    await boot(t, policy: SecurityPolicy(lockEnabled: true));
    final gate = Completer<void>();
    store.gate = gate;
    final saving = host.changePolicy(host.snapshot.policy!.copyWith(allowScreenshots: true));
    await t.pump();
    expect(host.busy, isTrue);
    privacy.screenOff!();
    await t.pump();
    gate.complete();
    expect(await saving, isFalse);
    await t.pumpAndSettle();
    expect(host.snapshot.phase, LockPhase.error);
    expect(host.contentAllowed, isFalse);
    expect(host.message, 'Reopen Orbit to use the updated privacy settings.');
    expect(privacy.captures.last.secureWindow, isTrue);
  });
  testWidgets('authenticated policy waits for foreground before starting persistence', (t) async {
    await boot(t, policy: SecurityPolicy(lockEnabled: true));
    final result = Completer<bool>();
    auth.pending = result;
    final writes = store.writes;
    final saving = host.changePolicy(host.snapshot.policy!.copyWith(allowScreenshots: true));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    result.complete(true);
    await t.pump();
    expect(store.writes, writes);
    expect(host.contentAllowed, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(await saving, isTrue);
    await t.pumpAndSettle();
    expect(store.writes, writes + 1);
    expect(host.snapshot.policy!.allowScreenshots, isTrue);
    expect(host.contentAllowed, isTrue);
  });
}
