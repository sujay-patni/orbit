import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide RestoreReceipt, Recurring;
import 'package:orbit/core/database/table_roles.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

/// Tests restore against a Room v13 database, real journal files, and in-memory
/// settings/Undo ports and an in-memory AES-GCM key in place of the Android Keystore (same file format).
/// "Crash" = abandoning a storage instance mid-protocol and recovering with a fresh one over the same files.
/// The Keystore itself and a journal written by the previous Orbit release on a device are P7 device checks.

final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

class TestCipher implements JournalCipher {
  final _aes = AesGcm.with256bits();
  final _key = SecretKey(List.generate(32, (i) => i * 3));
  @override
  Future<Uint8List> seal(Uint8List plain) async {
    final box = await _aes.encrypt(plain, secretKey: _key);
    return Uint8List.fromList([1, ...box.nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  @override
  Future<Uint8List> open(Uint8List sealed) async {
    if (sealed.length <= 13 || sealed[0] != 1) throw const FormatException('Unsupported restore journal format');
    final body = sealed.sublist(13);
    return Uint8List.fromList(
      await _aes.decrypt(
        SecretBox(
          body.sublist(0, body.length - 16),
          nonce: sealed.sublist(1, 13),
          mac: Mac(body.sublist(body.length - 16)),
        ),
        secretKey: _key,
      ),
    );
  }
}

class Prefs implements RestoreSettingsPort {
  Settings value = const Settings(accountPickerGrouped: false);
  int failNext = 0;
  @override
  Future<Settings> load() async => value;
  @override
  Future<void> saveChecked(Settings settings) async {
    if (failNext > 0) {
      failNext--;
      throw StateError('synthetic settings failure');
    }
    value = settings;
  }
}

class Undo implements RestoreUndoPort {
  final files = <String>[];
  Future<void> Function() onSave = () async {};
  @override
  Future<String> saveBaseline() async {
    await onSave();
    final name = 'undo-${const Uuid().v4()}';
    files.add(name);
    return name;
  }

  @override
  void delete(String name) => files.remove(name);
}

const group = AccountGroup(id: 'g', name: 'Synthetic bank', kind: GroupKind.bank, sortOrder: 0);
const account = Account(id: 'a', name: 'Synthetic account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const inr = Currency(code: 'INR', name: 'Synthetic rupees', symbol: 'INR ', rate: 1, main: true);
Tx tx(String id, [int amount = 100]) =>
    Tx(id: id, type: TxType.income, date: 1700000000000, accountId: 'a', amount: amount, createdAt: 1, updatedAt: 1);
OrbitData data(List<Tx> txs, {List<Recurring> recurring = const []}) => OrbitData(
  groups: const [group],
  accounts: const [account],
  categories: const [],
  txs: txs,
  recurring: recurring,
  currencies: const [inr],
);

void main() {
  late Directory tmp, dir;
  late OrbitDatabase db;
  late OrbitDao dao;
  late Prefs prefs;
  late Undo undo;
  late RestoreMutationBoundary boundary;
  final cipher = TestCipher();
  final now = DateTime(2026, 10, 29, 12).millisecondsSinceEpoch;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('orbit_restore');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in _roomSql.split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) raw.execute(line);
    }
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    dao = OrbitDao(db);
    dir = Directory('${tmp.path}/restore-journal');
    prefs = Prefs();
    undo = Undo();
    boundary = RestoreMutationBoundary();
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  OrbitRestoreStorage storage() =>
      OrbitRestoreStorage(db, prefs, undo, RestoreJournal(dir, cipher), boundary, clock: () => now);
  List<String> journalFiles() => dir.existsSync() ? dir.listSync().map((e) => e.uri.pathSegments.last).toList() : [];
  Future<List<String>> txIds() async => (await dao.snapshot()).txs.map((t) => t.id).toList();

  Future<void> seedBaseline() async {
    await dao.replaceAll(data([tx('old-1')]));
    await dao.putTrashRows([TrashedTx(id: 'old-2', json: jsonEncode(Backup.txJson(tx('old-2', 250))), deletedAt: 5)]);
    prefs.value = const Settings(carryOver: false, accountPickerGrouped: false);
  }

  RestoreCandidate candidate(List<Tx> txs, {Settings settings = const Settings(carryOver: true)}) =>
      RestoreCandidate('Synthetic backup', RestoreSnapshot(data(txs), settings, 0), true);

  test('a v7 internal journal restores exactly even when the same portable data would be upgraded', () async {
    final difference = tx('old-1').copyWith(date: 1, note: 'Difference');
    final baseline = data([difference]);
    await dao.replaceAll(baseline);
    final oldTrash = [
      TrashedTx(id: 'old-2', json: jsonEncode(Backup.txJson(tx('old-2', 250))), deletedAt: 5),
    ];
    await dao.putTrashRows(oldTrash);
    final journal = RestoreJournal(dir, cipher);
    const operation = 'synthetic-v7';
    final oldJson = jsonDecode(Backup.toJson(baseline, prefs.value)) as Map<String, dynamic>;
    oldJson['version'] = 7;
    await journal.write(operation, {
      'baseline': jsonEncode(oldJson),
      'baselineLocal': {'accountPickerGrouped': false},
      'baselineModules': <String, Object>{},
      'trash': [
        for (final row in oldTrash) [row.id, row.json, row.deletedAt],
      ],
      'oldReceipt': null,
      'undo': 'synthetic-v7-undo',
    });
    await journal.setPhase(operation, RestoreJournal.rollingBack);
    await dao.replaceAll(data([tx('new')]));

    await storage().recoverBeforeStartup();

    final restored = await dao.snapshot();
    expect(restored.txs, [difference]);
    expect(restored.categories, isEmpty);
    final exactTrash = (await dao.allTrash()).single;
    expect((exactTrash.id, exactTrash.json, exactTrash.deletedAt), (oldTrash.single.id, oldTrash.single.json, 5));
    expect(journalFiles(), isEmpty);
    final portable = Backup.forRestore(jsonEncode(oldJson));
    expect(portable.data.txs.single.categoryId, SystemCategories.openingIncome);
  });

  test('success replaces rows and settings, keeps Undo and clears the journal', () async {
    await seedBaseline();
    final gateway = RestoreCoordinator(storage());
    final p = await gateway.prepare(candidate([tx('new')]));
    expect(p.preview.trashCount, 1);
    expect(await gateway.commit(p.token), isA<RestoreSuccess>());
    expect(await txIds(), ['new']);
    expect(await dao.allTrash(), isEmpty);
    expect((await dao.restoreReceipt())!.candidateFingerprint, p.preview.candidateFingerprint);
    expect(prefs.value.carryOver, isTrue);
    expect(prefs.value.accountPickerGrouped, isFalse, reason: 'local picker layout survives');
    expect(undo.files, hasLength(1));
    expect(journalFiles(), isEmpty);
  });

  test(
    'R0 gate 3: a clean 0.4.2 (v6) backup with a module restores through the real protocol into a file upgraded to 14',
    () async {
      expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.single, orbitSchemaVersion);
      // backup.json's v6 cases are stress fixtures (every module section is deliberately invalid), so the clean
      // Use the version 6 ledger from modules.json and a module section with no findings.
      final cases = ((jsonDecode(File('test/golden/modules.json').readAsStringSync()) as Map)['cases'] as List)
          .cast<Map<String, dynamic>>()
          .where(
            (c) =>
                (c['snapshotFindings'] as List).isEmpty &&
                (c['rows'] as Map).isNotEmpty &&
                // Goals findings depend on today's date, so they are recomputed now rather than read from the file.
                (c['module'] == GoalsModule.moduleName
                    ? PortableModules.findings(
                        PortableModules.fromBackup(
                          c['module'] as String,
                          (c['records'] as List).cast<Map<String, dynamic>>(),
                        ),
                        Backup.fromJson(c['ledger'] as String),
                      ).isEmpty
                    : (c['findings'] as List).isEmpty),
          );
      final modules = PortableModules.create(db);
      final restoredModules = <String>{};
      for (final c in cases) {
        final ledger = jsonDecode(c['ledger'] as String) as Map<String, dynamic>;
        final text = jsonEncode({
          ...ledger,
          'version': 6,
          'modules': {c['module']: c['records']},
        });
        final backup = Backup.fromJson(text);
        final incoming = [for (final e in Backup.modules(text).entries) PortableModules.fromBackup(e.key, e.value)];
        for (final m in modules) {
          await m.replace(const {}); // each case starts from the plain baseline
        }
        await seedBaseline();
        final before = await txIds();
        final gateway = RestoreCoordinator(
          OrbitRestoreStorage(
            db,
            prefs,
            undo,
            RestoreJournal(dir, cipher),
            boundary,
            modules: modules,
            clock: () => now,
          ),
        );
        final p = await gateway.prepare(
          RestoreCandidate(
            'Synthetic 0.4.2 backup',
            RestoreSnapshot(backup, const Settings(), 0, modules: incoming),
            true,
          ),
        );
        final r = await gateway.commit(p.token);
        if (r is! RestoreSuccess) {
          expect(await txIds(), before, reason: 'a refused restore changes nothing');
          continue; // the ledger itself may carry deliberate integrity findings
        }
        // Due recurring entries are added by the restore itself (tested above), so the backup's are a subset.
        expect((await dao.snapshot()).txs.map((t) => t.id).toSet(), containsAll(backup.txs.map((t) => t.id)));
        for (final m in modules) {
          final want = incoming.where((i) => i.name == m.name).firstOrNull?.rows ?? const <String, String>{};
          // Compare decoded rows: goals re-serialises its records in its own key order.
          // Its events also embed the goal as JSON text (snapshotJson), so that is decoded too.
          Object? deep(Object? v) => v is Map
              ? v.map((k, x) => MapEntry(k, k == 'snapshotJson' && x is String ? deep(jsonDecode(x)) : deep(x)))
              : v;
          Map<String, Object?> decoded(Map<String, String> rows) =>
              rows.map((k, v) => MapEntry(k, deep(jsonDecode(v))));
          final got = decoded((await m.capture()).rows);
          final expected = decoded(want);
          expect(got.keys.toSet(), expected.keys.toSet(), reason: m.name);
          for (final k in got.keys) {
            // A field the module has no column for (the fixtures' "surprise") is not kept; every stored field matches.
            final g = got[k]! as Map, e = expected[k]! as Map;
            expect(g, {for (final f in g.keys) f: e[f]}, reason: '${m.name} $k');
            expect(e.keys.toSet().difference(g.keys.toSet()), everyElement('surprise'), reason: '${m.name} $k');
          }
        }
        expect(journalFiles(), isEmpty);
        restoredModules.add(c['module'] as String);
      }
      // A 0.4.2 backup can only carry the modules 0.4.2 had; modules added in 0.5 are covered by their own tests.
      const modules042 = {'savedSearches', 'goals', 'categorisationRules', 'sharedExpenses', 'investments'};
      expect(PortableModules.names, containsAll(modules042));
      expect(restoredModules, containsAll(modules042), reason: 'every 0.4.2 module type, goals included');
      // ignore: avoid_print
      print('R0 gate 3: restored 0.4.2 backups with module ${restoredModules.toList()..sort()}');
    },
  );

  test('a write inside the final window is stale and keeps newer data and the previous Undo', () async {
    await seedBaseline();
    undo.files.add('previous-undo');
    final gateway = RestoreCoordinator(storage());
    final p = await gateway.prepare(candidate([tx('new')]));
    undo.onSave = () => db.into(db.txs).insert(OrbitDao.txRow(tx('sneaked-in'))); // lands after the pre-stage check
    expect(await gateway.commit(p.token), isA<RestoreStale>());
    expect((await txIds()).toSet(), {'old-1', 'sneaked-in'});
    expect(undo.files, ['previous-undo']);
    expect(await dao.restoreReceipt(), isNull);
    expect(journalFiles(), isEmpty);
  });

  test('settings failure rolls back rows, recycle bin, settings and receipt', () async {
    await seedBaseline();
    final trashBefore = await dao.allTrash();
    final gateway = RestoreCoordinator(storage());
    final p = await gateway.prepare(candidate([tx('new')]));
    prefs.failNext = 1;
    expect(await gateway.commit(p.token), isA<RestoreFailed>());
    expect(await txIds(), ['old-1']);
    expect(
      (await dao.allTrash()).map((t) => (t.id, t.json, t.deletedAt)),
      trashBefore.map((t) => (t.id, t.json, t.deletedAt)),
    );
    expect(await dao.restoreReceipt(), isNull);
    expect(prefs.value.carryOver, isFalse);
    expect(undo.files, isEmpty);
    expect(journalFiles(), isEmpty);
  });

  // ---- Table roles (R0b) ----
  {
    // Synthetic stand-ins for a feature's tables: one device-only, one kept-local.
    Future<void> roleTables() async {
      await db.customStatement('CREATE TABLE r0_device_only (id TEXT NOT NULL PRIMARY KEY)');
      await db.customStatement('CREATE TABLE r0_local_kept (id TEXT NOT NULL PRIMARY KEY)');
      await db.customStatement("INSERT INTO r0_device_only VALUES ('pairing-1')");
      await db.customStatement("INSERT INTO r0_local_kept VALUES ('capture-1')");
    }

    Future<int> count(String table) async =>
        (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle()).read<int>('n');
    OrbitRestoreStorage roleStorage() => OrbitRestoreStorage(
      db,
      prefs,
      undo,
      RestoreJournal(dir, cipher),
      boundary,
      clock: () => now,
      deviceOnlyTables: const {'r0_device_only'},
    );

    test('table roles: a restore empties device-only tables and keeps local ones', () async {
      await seedBaseline();
      await roleTables();
      final gateway = RestoreCoordinator(roleStorage());
      final p = await gateway.prepare(candidate([tx('new')]));
      expect(await gateway.commit(p.token), isA<RestoreSuccess>());
      expect(await count('r0_device_only'), 0);
      expect(await count('r0_local_kept'), 1);
    });

    test('table roles: a restore rolled back after the database commit leaves device-only tables empty', () async {
      await seedBaseline();
      await roleTables();
      final gateway = RestoreCoordinator(roleStorage());
      final p = await gateway.prepare(candidate([tx('new')]));
      prefs.failNext = 1;
      expect(await gateway.commit(p.token), isA<RestoreFailed>());
      expect(await txIds(), ['old-1']);
      expect(await count('r0_device_only'), 0, reason: 'pair again after any restore attempt that replaced data');
      expect(await count('r0_local_kept'), 1);
    });

    test('table roles: a restore that never replaces data leaves device-only tables alone', () async {
      await seedBaseline();
      await roleTables();
      final gateway = RestoreCoordinator(roleStorage());
      final p = await gateway.prepare(
        candidate([
          const Tx(id: 'x', type: TxType.income, date: 1, accountId: 'missing', amount: 1, createdAt: 1, updatedAt: 1),
        ]),
      );
      expect(await gateway.commit(p.token), isA<RestoreBlocked>());
      expect(await count('r0_device_only'), 1);
    });

    test('table roles: the app storage clears exactly TableRoles.deviceOnly', () {
      expect(storage().deviceOnlyTables, TableRoles.deviceOnly);
    });
  }

  test('blocking findings never stage', () async {
    await seedBaseline();
    final gateway = RestoreCoordinator(storage());
    final bad = tx('x');
    final p = await gateway.prepare(
      candidate([
        Tx(
          id: bad.id,
          type: bad.type,
          date: bad.date,
          accountId: 'missing',
          amount: bad.amount,
          createdAt: 1,
          updatedAt: 1,
        ),
      ]),
    );
    expect(await gateway.commit(p.token), isA<RestoreBlocked>());
    expect(undo.files, isEmpty);
    expect(journalFiles(), isEmpty);
    expect(await txIds(), ['old-1']);
  });

  Future<(RestoreJournalHandle, RestoreSnapshot)> staged(OrbitRestoreStorage s, RestoreSnapshot incoming) async {
    final baseline = await s.capture();
    return (await s.stage('op-${const Uuid().v4()}', baseline, incoming), baseline);
  }

  test('crash after staging discards the candidate', () async {
    await seedBaseline();
    final trashBefore = (await dao.allTrash()).length;
    await staged(storage(), RestoreSnapshot(data([tx('new')]), const Settings(carryOver: true), 0));
    expect(journalFiles(), isNotEmpty);
    await storage().recoverBeforeStartup();
    expect(await txIds(), ['old-1']);
    expect((await dao.allTrash()).length, trashBefore);
    expect(prefs.value.carryOver, isFalse);
    expect(undo.files, isEmpty);
    expect(journalFiles(), isEmpty);
  });

  test('crash after the database commit finishes settings and keeps Undo', () async {
    await seedBaseline();
    final s = storage();
    final incoming = RestoreSnapshot(data([tx('new')]), const Settings(carryOver: true), 0);
    final (handle, baseline) = await staged(s, incoming);
    expect(
      await s.replaceIfUnchanged(
        RestorePreviewService.fingerprint(baseline),
        incoming,
        RestoreReceipt(operationId: handle.operationId, candidateFingerprint: 'fp'),
      ),
      isTrue,
    );
    await storage().recoverBeforeStartup();
    expect(await txIds(), ['new']);
    expect(prefs.value.carryOver, isTrue);
    expect(prefs.value.accountPickerGrouped, isFalse);
    expect(undo.files, hasLength(1));
    expect(journalFiles(), isEmpty);
  });

  test('crash during rollback restores the baseline on restart, twice', () async {
    await seedBaseline();
    final trashBefore = (await dao.allTrash()).map((t) => (t.id, t.json, t.deletedAt)).toList();
    final s = storage();
    final incoming = RestoreSnapshot(data([tx('new')]), const Settings(carryOver: true), 0);
    final (handle, baseline) = await staged(s, incoming);
    await s.replaceIfUnchanged(
      RestorePreviewService.fingerprint(baseline),
      incoming,
      RestoreReceipt(operationId: handle.operationId, candidateFingerprint: 'fp'),
    );
    prefs.failNext = 1; // the rollback's own settings write fails: process "dies" mid-rollback
    await expectLater(s.rollback(handle), throwsStateError);
    expect(journalFiles(), isNotEmpty);
    await storage().recoverBeforeStartup();
    await storage().recoverBeforeStartup(); // recovery of recovery is a no-op
    expect(await txIds(), ['old-1']);
    expect((await dao.allTrash()).map((t) => (t.id, t.json, t.deletedAt)).toList(), trashBefore);
    expect(await dao.restoreReceipt(), isNull);
    expect(prefs.value.carryOver, isFalse);
    expect(undo.files, isEmpty);
    expect(journalFiles(), isEmpty);
  });

  test('a corrupt journal fails closed and touches nothing', () async {
    await seedBaseline();
    dir.createSync(recursive: true);
    File('${dir.path}/broken.journal').writeAsBytesSync([1, 2, 3]);
    await expectLater(storage().recoverBeforeStartup(), throwsA(anything));
    expect(await txIds(), ['old-1']);
  });

  test('an active phase without its payload fails closed', () async {
    await seedBaseline();
    dir.createSync(recursive: true);
    File('${dir.path}/op-x.phase').writeAsStringSync(RestoreJournal.staged);
    await expectLater(storage().recoverBeforeStartup(), throwsStateError);
    File('${dir.path}/op-x.phase').writeAsStringSync(RestoreJournal.complete);
    await storage().recoverBeforeStartup();
    expect(journalFiles(), isEmpty);
  });

  test('the journal is encrypted at rest', () async {
    await seedBaseline();
    await staged(storage(), RestoreSnapshot(data([tx('new')]), const Settings(), 0));
    final file = dir.listSync().whereType<File>().firstWhere((f) => f.path.endsWith('.journal'));
    final text = latin1.decode(file.readAsBytesSync());
    expect(text.contains('Synthetic account'), isFalse);
    expect(text.contains('old-1'), isFalse);
  });

  test('journal payload keeps keys compatible with older Orbit releases', () async {
    await seedBaseline();
    final (handle, _) = await staged(storage(), RestoreSnapshot(data([tx('new')]), const Settings(carryOver: true), 0));
    final p = await RestoreJournal(dir, cipher).read(handle.operationId);
    expect(p.keys.toSet(), {
      'format',
      'operationId',
      'baseline',
      'baselineLocal',
      'baselineModules',
      'trash',
      'oldReceipt',
      'target',
      'undo',
    });
    expect(p['format'], 1);
    expect(Backup.fromJson(p['baseline'] as String).txs.single.id, 'old-1');
    expect((p['trash'] as List).single, ['old-2', isA<String>(), 5]);
    expect(Backup.settingsFrom((p['target'] as Map).cast<String, dynamic>()).carryOver, isTrue);
    expect(RestoreJournal(dir, cipher).phase(handle.operationId), RestoreJournal.staged);
  });

  test('due recurring entries are previewed once and committed once', () async {
    await seedBaseline();
    final due = Recurring(
      id: 'r',
      type: TxType.expense,
      accountId: 'a',
      amount: 50,
      frequency: Frequency.daily,
      nextDate: now - 2 * 86400000,
    );
    final incoming = RestoreCandidate(
      'Synthetic backup',
      RestoreSnapshot(data([tx('new')], recurring: [due]), const Settings(), 0),
      true,
    );
    final gateway = RestoreCoordinator(storage());
    final p = await gateway.prepare(incoming);
    expect(p.preview.generatedRecurringCount, 3);
    expect(await gateway.commit(p.token), isA<RestoreSuccess>());
    final after = await dao.snapshot();
    expect(after.txs, hasLength(4));
    expect(after.recurring.single.nextDate, greaterThan(now));
  });
}
