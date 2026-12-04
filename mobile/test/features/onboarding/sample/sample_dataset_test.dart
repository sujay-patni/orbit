import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/app/sample_startup.dart' show seedSample;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/investments/data/investment_store.dart';
import 'package:orbit/features/onboarding/domain/setup_presets.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';
import 'package:orbit/features/onboarding/sample/sample_seed.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

SampleProfile _profile(String currency, {bool investments = false}) => SampleProfile(
  currency: currencyChoice(currency)!,
  grouping: Settings.groupingThousands,
  today: LocalDate(2026, 11, 29),
  investments: investments,
);

class _CaptureMustStayDisconnected extends NoCaptureBridge {
  @override
  Stream<void> get arrivals => throw StateError('Sample startup must not subscribe to capture.');
}

void main() {
  test('the profile and ledger are repeatable and use exact minor units in the chosen currency', () {
    final first = _profile('EUR');
    final parsed = SampleProfile.decode(first.encode());
    final ledger = sampleLedger(first);
    expect(parsed.encode(), first.encode());
    expect(
      Backup.toJson(sampleLedger(parsed), const Settings(), exportedAt: 0),
      Backup.toJson(ledger, const Settings(), exportedAt: 0),
    );
    expect(ledger.accounts.every((a) => a.currency == 'EUR'), isTrue);
    expect(ledger.currencies.single.code, 'EUR');
    expect(
      ledger.txs.where((t) => t.type == TxType.income).fold<int>(0, (total, t) => total + t.amount),
      810000,
    );
  });

  test('leaving removes only sample files and retries a failure before clearing the launch marker', () async {
    final root = Directory.systemTemp.createTempSync('orbit_sample_launcher');
    addTearDown(() => root.deleteSync(recursive: true));
    final real = File('${root.path}/orbit.db')..writeAsBytesSync([1, 3, 5, 7], flush: true);
    final sample = File('${root.path}/orbit_sample.db');
    final files = Directory('${root.path}/sample');
    String? marker;
    var settings = 'sample configuration';
    var clearCount = 0;
    var interrupted = true;
    final launcher = SampleLauncher(
      sampleDatabase: sample,
      sampleFiles: files,
      readMarker: () async => marker,
      writeMarker: (value) async => marker = value,
      clearSampleSettings: () async {
        clearCount++;
        settings = '';
      },
      resumeRealSetup: () async {
        if (interrupted) throw StateError('Simulated interruption before resuming setup');
      },
    );
    final profile = _profile('EUR');
    await launcher.enter(profile);
    sample.writeAsBytesSync([2, 4, 6]);
    final wal = File('${sample.path}-wal')..writeAsBytesSync([0]);
    files.createSync();
    File('${files.path}/example').writeAsStringSync('sample only');
    expect((await launcher.resolve())?.encode(), profile.encode());
    expect(clearCount, 0);
    expect(sample.existsSync(), isTrue);
    expect(real.readAsBytesSync(), [1, 3, 5, 7]);

    await launcher.leave();
    await expectLater(launcher.resolve(), throwsStateError);
    expect(marker, 'discard');
    expect(settings, isEmpty);
    expect(sample.existsSync(), isFalse);
    expect(wal.existsSync(), isFalse);
    expect(files.existsSync(), isFalse);
    expect(real.readAsBytesSync(), [1, 3, 5, 7]);

    interrupted = false;
    expect(await launcher.resolve(), isNull);
    expect(marker, isNull);
    expect(real.readAsBytesSync(), [1, 3, 5, 7]);

    marker = 'unexpected';
    await expectLater(launcher.resolve(), throwsFormatException);
    expect(marker, 'unexpected');
  });

  test('sample seed is coherent and only runs once across startups', () async {
    final db = OrbitDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final prefs = SettingsStore(MemoryKeyValueStore());
    final profile = _profile('EUR', investments: true);
    final dao = OrbitDao(db);
    await expectLater(
      seedSample(db, profile, initializeSettings: (_) async => throw StateError('Interrupted settings commit')),
      throwsStateError,
    );
    expect((await dao.snapshot()).accounts, isEmpty);
    await seedSample(db, profile, initializeSettings: prefs.save);
    final before = await dao.snapshot();
    expect(before.currencies.single.code, 'EUR');
    expect(before.budgets, hasLength(1));
    expect(await db.select(db.goals).get(), hasLength(1));
    expect(await db.select(db.paperRecords).get(), hasLength(1));
    final sources = await SourcesStore(db).snapshot();
    expect(sources.people, hasLength(2));
    expect(sources.counterparties.where((c) => c.group), hasLength(1));
    // §18.12: only the five account types; Unaccounted is an account in Accounts; one Shared account per default.
    expect(
      before.groups.map((g) => (g.kind, g.name)),
      [for (final c in GroupKind.choices) c],
    );
    final groupOf = {for (final g in before.groups) g.id: g.kind};
    expect(before.accounts.singleWhere((a) => a.name == 'Unaccounted').groupId, isNotNull);
    expect(groupOf[before.accounts.singleWhere((a) => a.name == 'Unaccounted').groupId], GroupKind.bank);
    expect(
      [
        for (final a in before.accounts)
          if (groupOf[a.groupId] == GroupKind.shared) a.name,
      ],
      ['Splitwise', 'Splitkaro', 'Borrow'],
    );
    expect(before.accounts.where((a) => a.name == 'With friends'), isEmpty);
    expect({for (final b in sources.bindings) b.kind}, SourceKind.defaults.toSet());
    expect(sources.splits.single.myShare, 2100);
    expect(sources.roles, hasLength(2));
    expect(
      (await InvestmentStore(db).snapshot()).trades,
      isEmpty,
      reason: 'investments require existing rupee accounts',
    );
    expect((await prefs.load()).digitGrouping, Settings.groupingThousands);

    final edited = before.accounts.first.copyWith(name: 'Edited sample account');
    await dao.upsertAccount(edited);
    await prefs.save(const Settings(digitGrouping: Settings.groupingIndian));
    await seedSample(db, profile, initializeSettings: prefs.save);
    expect((await dao.snapshot()).accounts, contains(edited));
    expect((await prefs.load()).digitGrouping, Settings.groupingIndian);
  });

  test('INR sample investments are optional and produce valid linked entries', () async {
    final db = OrbitDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final prefs = SettingsStore(MemoryKeyValueStore());
    await seedSample(db, _profile('INR', investments: true), initializeSettings: prefs.save);
    final book = await InvestmentStore(db).snapshot();
    final ledger = await OrbitDao(db).snapshot();
    final trade = book.trades.single;
    expect(trade.grossPaise, 70000);
    expect(ledger.txs.map((t) => t.id), containsAll(trade.legs.map((l) => l.txId)));
  });

  test('sample runtime refuses backup and restore without opening backup storage', () async {
    final root = Directory.systemTemp.createTempSync('orbit_sample_runtime');
    addTearDown(() => root.deleteSync(recursive: true));
    final db = OrbitDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final runtime = await OrbitRuntime.create(
      db,
      root,
      sampleMode: true,
      settingsFile: MemoryKeyValueStore(),
      captureBridge: _CaptureMustStayDisconnected(),
    );
    await runtime.start();
    expect(runtime.startup.value, isA<StartupReady>());
    expect(runtime.capturePasses, 0);
    final refused = isA<StateError>().having((e) => e.message, 'message', sampleUnavailable);
    await expectLater(runtime.backups.runNow(), throwsA(refused));
    await expectLater(runtime.backups.snapshotBeforeImport(), throwsA(refused));
    await expectLater(runtime.backups.readForRestore([]), throwsA(refused));
    expect(
      await runtime.gateway.commit('unused'),
      isA<RestoreBlocked>().having((r) => r.reason, 'reason', sampleUnavailable),
    );
    expect(runtime.backups.localDir.existsSync(), isFalse);
  });
}
