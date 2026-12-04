import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide RestoreReceipt, Recurring;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/backup_crypto.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';

final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

/// Stands in for the Keystore key: AES-GCM with a fixed in-memory key.
class FakeKeyWrap implements BackupKeyWrap {
  final _aes = AesGcm.with256bits();
  final _key = SecretKey(List.generate(32, (i) => 255 - i));
  @override
  Future<({Uint8List iv, Uint8List data})> wrap(Uint8List key) async {
    final box = await _aes.encrypt(key, secretKey: _key);
    return (iv: Uint8List.fromList(box.nonce), data: Uint8List.fromList([...box.cipherText, ...box.mac.bytes]));
  }

  /// Return a read-only buffer to match the Android platform channel.
  @override
  Future<Uint8List> unwrap(Uint8List iv, Uint8List wrapped) async => Uint8List.fromList(
    await _aes.decrypt(
      SecretBox(wrapped.sublist(0, wrapped.length - 16), nonce: iv, mac: Mac(wrapped.sublist(wrapped.length - 16))),
      secretKey: _key,
    ),
  ).asUnmodifiableView();
}

class FakeFolder implements BackupFolder {
  final files = <String, Uint8List>{};
  bool fail = false;
  final taken = <String>[];
  @override
  Future<void> take(String tree) async => taken.add(tree);
  @override
  Future<void> release(String tree) async => taken.remove(tree);
  @override
  Future<String?> name(String tree) async => 'Synthetic Drive';
  @override
  Future<void> write(String tree, String name, Uint8List bytes) async {
    if (fail) throw StateError('the folder refused a new file');
    files[name] = bytes;
  }

  @override
  Future<void> rotate(String tree, String prefix, int keep) async {
    final names = files.keys.where((n) => n.startsWith(prefix) && n.endsWith('.orbk')).toList()
      ..sort((a, b) => b.compareTo(a));
    for (final n in names.skip(keep)) {
      files.remove(n);
    }
  }
}

const group = AccountGroup(id: 'g', name: 'Synthetic bank', kind: GroupKind.bank, sortOrder: 0);
const account = Account(id: 'a', name: 'Synthetic account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const inr = Currency(code: 'INR', name: 'Synthetic rupees', symbol: 'INR ', rate: 1, main: true);
Tx tx(String id) =>
    Tx(id: id, type: TxType.income, date: 1700000000000, accountId: 'a', amount: 100, createdAt: 1, updatedAt: 1);
OrbitData data(List<Tx> txs) => OrbitData(
  groups: const [group],
  accounts: const [account],
  categories: const [],
  txs: txs,
  recurring: const [],
  currencies: const [inr],
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitDao dao;
  late MemoryKeyValueStore prefs;
  late FakeFolder folder;
  late AutoBackup backups;
  late RestoreMutationBoundary boundary;
  var ready = true;
  var now = DateTime(2026, 11, 5, 21, 0, 0).millisecondsSinceEpoch;
  const settings = Settings(carryOver: true);

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_auto');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in _roomSql.split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) raw.execute(line);
    }
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    dao = OrbitDao(db);
    await dao.replaceAll(data([tx('t1')]));
    prefs = MemoryKeyValueStore();
    folder = FakeFolder();
    boundary = RestoreMutationBoundary();
    ready = true;
    now = DateTime(2026, 11, 5, 21, 0, 0).millisecondsSinceEpoch;
    backups = AutoBackup(
      dao: dao,
      prefs: prefs,
      localDir: Directory('${tmp.path}/backups'),
      settings: () async => settings,
      modules: PortableModules.create(db),
      boundary: boundary,
      recoveryReady: () => ready,
      keyWrap: FakeKeyWrap(),
      folder: folder,
      clock: () => now,
    );
    await backups.refresh();
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  List<String> local() => backups.localBackups().map((f) => f.uri.pathSegments.last).toList();

  test('without a passphrase, runNow refuses and records the problem', () async {
    await expectLater(backups.runNow(), throwsStateError);
    // Report the missing key to the caller before recording the outcome.
    expect(backups.status.lastError, isNull);
    expect(backups.status.banner(true, LocalDate(2026, 11, 5)), 'Automatic backups are off. Tap to set them up.');
  });

  test('refused while a restore is still being recovered', () async {
    ready = false;
    await expectLater(
      backups.runNow(),
      throwsA(isA<StateError>().having((e) => e.message, 'message', AutoBackup.restorePending)),
    );
  });

  test(
    'daily backup: encrypted, verified, opens with the passphrase and without (same salt), copied to the folder',
    () async {
      await backups.setPassphrase('synthetic passphrase');
      await backups.setFolder('content://synthetic/tree/primary%3ABackups');
      await backups.runNow();
      final name = local().single;
      expect(name, 'orbit-auto-20261105-210000.orbk');
      final bytes = File('${backups.localDir.path}/$name').readAsBytesSync();
      expect(BackupCrypto.isEncrypted(bytes), isTrue);
      expect(BackupCrypto.header(bytes).iterations, BackupCrypto.defaultIterations);
      final (d1, _) = await backups.readWithModules(bytes);
      expect(d1.txs.single.id, 't1');
      expect(Backup.fromJson(await BackupCrypto.decrypt(bytes, 'synthetic passphrase')).settings!.carryOver, isTrue);
      expect(folder.files.keys, [name]);
      expect(backups.status.lastSuccessAt, now);
      expect(backups.status.lastError, isNull);
      expect(backups.status.folderName, 'Synthetic Drive');
      expect(backups.status.banner(true, LocalDate(2026, 11, 5)), isNull);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('keeps the newest 10 locally and in the folder', () async {
    await backups.setPassphrase('synthetic passphrase');
    await backups.setFolder('content://synthetic/tree/x');
    for (var i = 0; i < 12; i++) {
      now += 1000;
      await backups.runNow();
    }
    expect(local(), hasLength(AutoBackup.keep));
    expect(local().first, 'orbit-auto-20261105-210012.orbk');
    expect(folder.files, hasLength(AutoBackup.keep));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a folder failure keeps the local backup and shows the folder problem', () async {
    await backups.setPassphrase('synthetic passphrase');
    await backups.setFolder('content://synthetic/tree/x');
    folder.fail = true;
    await backups.runNow();
    expect(local(), hasLength(1));
    expect(backups.status.lastError, AutoBackup.folderError);
    expect(backups.status.banner(true, LocalDate(2026, 11, 5)), 'The last backup had a problem. Tap to check.');
    await backups.setFolder('content://synthetic/tree/y');
    expect(backups.status.lastError, isNull, reason: 'the error was about the old folder');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('stale reminder after 3 days; dismissing hides it for a week', () async {
    await backups.setPassphrase('synthetic passphrase');
    await backups.runNow();
    expect(backups.status.banner(true, LocalDate(2026, 11, 7)), isNull);
    expect(
      backups.status.banner(true, LocalDate(2026, 11, 8)),
      'Last backup 3 days ago. Open Orbit daily or tap to back up now.',
    );
    expect(backups.status.banner(false, LocalDate(2026, 11, 8)), isNull);
    await backups.hideBanner();
    expect(backups.status.bannerHiddenUntil, LocalDate.today().epochDay + 7);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a file with another salt needs its passphrase', () async {
    await backups.setPassphrase('synthetic passphrase');
    final salt = BackupCrypto.newSalt();
    final other = await BackupCrypto.encrypt(
      Backup.toJson(data([tx('x')]), const Settings()),
      await BackupCrypto.deriveKey('another passphrase', salt, iterations: 1000),
      salt,
      1000,
    );
    await expectLater(backups.readWithModules(other), throwsA(isA<NeedsPassphrase>()));
    expect((await backups.readWithModules(other, passphrase: 'another passphrase')).$1.txs.single.id, 'x');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('pre-restore copy: JSON without a passphrase, encrypted with one, newest 3 kept', () async {
    final plain = await backups.snapshotBeforeImport();
    expect(plain.path, endsWith('.json'));
    expect(Backup.fromJson(plain.readAsStringSync()).txs.single.id, 't1');
    await backups.setPassphrase('synthetic passphrase');
    for (var i = 0; i < 4; i++) {
      now += 1000;
      await backups.snapshotBeforeImport();
    }
    final pre = local().where((n) => n.startsWith(AutoBackup.preImport)).toList();
    expect(pre, hasLength(AutoBackup.keepPreImport));
    expect(pre.every((n) => n.endsWith('.orbk')), isTrue);
    expect(backups.latestPreImport()!.uri.pathSegments.last, pre.first);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('Undo port: a committed restore leaves the baseline copy; it holds the old data', () async {
    final prefsPort = _Prefs();
    final storage = OrbitRestoreStorage(
      db,
      prefsPort,
      backups.undoPort(),
      RestoreJournal(Directory('${tmp.path}/restore-journal'), _PlainCipher()),
      boundary,
      modules: PortableModules.create(db),
      clock: () => now,
    );
    final gateway = RestoreCoordinator(storage);
    final p = await gateway.prepare(
      RestoreCandidate('Synthetic', RestoreSnapshot(data([tx('new')]), const Settings(), 0), true),
    );
    expect(await gateway.commit(p.token), isA<RestoreSuccess>());
    expect((await dao.snapshot()).txs.single.id, 'new');
    final undo = backups.latestPreImport()!;
    expect(Backup.fromJson(undo.readAsStringSync()).txs.single.id, 't1');
  });

  test('settings written by earlier Orbit releases (base64 salt/key, int iterations) are read as they are', () async {
    final salt = Uint8List.fromList(List.generate(16, (i) => i));
    final key = await BackupCrypto.deriveKey('legacy fixture passphrase', salt, iterations: 1000);
    final w = await FakeKeyWrap().wrap(key);
    await prefs.write({
      'salt': base64.encode(salt),
      'iterations': 1000,
      'wrappedKey': base64.encode(w.data),
      'wrapIv': base64.encode(w.iv),
      'lastSuccessAt': now - 86400000,
    });
    await backups.refresh();
    expect(backups.status.configured, isTrue);
    await backups.runNow();
    final bytes = File('${backups.localDir.path}/${local().first}').readAsBytesSync();
    expect(BackupCrypto.header(bytes).iterations, 1000);
    expect(BackupCrypto.header(bytes).salt, salt);
    expect(Backup.fromJson(await BackupCrypto.decrypt(bytes, 'legacy fixture passphrase')).txs.single.id, 't1');
  });
}

class _Prefs implements RestoreSettingsPort {
  Settings value = const Settings();
  @override
  Future<Settings> load() async => value;
  @override
  Future<void> saveChecked(Settings s) async => value = s;
}

class _PlainCipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}
