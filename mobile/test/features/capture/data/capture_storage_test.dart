// Synthetic settings and messages only. No device or Android permissions are used here.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/features/capture/data/capture_module.dart';
import 'package:orbit/features/capture/data/payment_key.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/taught_pattern.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const _hint = AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '4321');
const _account = Account(
  id: 'bank',
  name: 'Synthetic bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const _data = OrbitData(
  groups: [AccountGroup(id: 'g', name: 'Synthetic group', kind: GroupKind.bank, sortOrder: 0)],
  accounts: [_account],
  categories: [],
  txs: [],
  recurring: [],
  currencies: [Currency(code: 'INR', name: 'Rupee', symbol: 'INR', rate: 1, main: true)],
);

CaptureConfig _config() => CaptureConfig(
  settings: const CaptureSettings(enabled: true, sources: {'hdfc', 'gpay'}, smsEnabled: true),
  mappings: {_hint.code: const AccountMapping(_hint, 'bank')},
  trusted: const {'rule-1': TrustedRule('rule-1', 2, 10000)},
  dismissed: {hashedKey('synthetic-payment')},
);

const _taughtText = 'Rs 250.00 debited from A/c XX1234 to shop@ybl. Ref ABC12345.';

MessageSpan _taughtSpan(String value) {
  final start = _taughtText.indexOf(value);
  return (start: start, end: start + value.length);
}

List<String> _taughtTokens() => TaughtPattern.teach(
  _taughtText,
  fields: {
    TaughtField.amount: _taughtSpan('250.00'),
    TaughtField.account: _taughtSpan('1234'),
    TaughtField.merchant: _taughtSpan('shop@ybl'),
    TaughtField.reference: _taughtSpan('ABC12345'),
  },
  direction: PaymentDirection.debit,
  baseCurrency: 'INR',
)!.tokenCodes;

const _smsSource = CaptureSource(
  id: 'src-1',
  kind: CaptureSourceKind.sms,
  code: 'XYZBNK',
  label: 'Example Bank',
  createdAt: 1794484800000,
);
const _appSource = CaptureSource(
  id: 'src-2',
  kind: CaptureSourceKind.notification,
  code: 'com.example.wallet',
  label: 'Example Wallet',
  createdAt: 1794484800001,
);

CapturePattern _pattern(String id, {String sourceId = 'src-1', List<String>? tokens}) => CapturePattern(
  id: id,
  sourceId: sourceId,
  tokens: tokens ?? _taughtTokens(),
  direction: PaymentDirection.debit,
  accountKind: AccountKind.bank,
  createdAt: 1794484800002,
  hits: 3,
);

CaptureConfig _taughtConfig({Map<String, CapturePattern>? patterns}) {
  final base = _config();
  return CaptureConfig(
    settings: base.settings,
    mappings: base.mappings,
    trusted: base.trusted,
    dismissed: base.dismissed,
    customSources: {_smsSource.id: _smsSource, _appSource.id: _appSource},
    patterns: patterns ?? {'pat-1': _pattern('pat-1')},
  );
}

Map<String, dynamic> _json(String text) => jsonDecode(text) as Map<String, dynamic>;

void main() {
  group('custom sources and taught formats (backup v9)', () {
    test('sources and patterns round trip without digits or slot values', () {
      final original = _taughtConfig();
      final rows = CaptureCodec.encode(original);
      final decoded = CaptureCodec.decode(rows);
      expect(decoded.customSources, original.customSources);
      expect(decoded.patterns, original.patterns);
      expect(CaptureCodec.encode(decoded), rows);
      final stored = rows[CaptureCodec.patternKey('pat-1')]!;
      for (final value in ['250', '1234', 'shop@ybl', 'ABC12345']) {
        expect(stored, isNot(contains(value)), reason: value);
      }
      final compiled = decoded.patternsFor('src-1').single.compile()!;
      final read = compiled.read(
        const CaptureMessage(
          sourceKind: CaptureSourceKind.sms,
          sourceApp: 'sms',
          sender: 'VM-XYZBNK',
          receivedAt: 1,
          body: 'Rs 99.50 debited from A/c XX9876 to cafe@okaxis. Ref ZZZ98765.',
        ),
        issuer: _smsSource.issuer,
        baseCurrency: 'INR',
      )!;
      expect((read.amount, read.account?.last4, read.counterparty), (9950, '9876', 'cafe@okaxis'));
      expect(read.account?.issuer, 'custom.src-1');
    });

    test('malformed sources and patterns are refused, never half-read', () {
      Map<String, String> withRecord(Map<String, Object?> record) => {
        ...CaptureCodec.encode(_taughtConfig()),
        CaptureCodec.key(record.cast<String, dynamic>()): jsonEncode(record),
      };
      final source = CaptureCodec.encodeSource(
        const CaptureSource(id: 'src-9', kind: CaptureSourceKind.sms, code: 'ABCBNK', label: 'A', createdAt: 0),
      );
      final pattern = CaptureCodec.encodePattern(_pattern('pat-9'));
      for (final bad in <Map<String, Object?>>[
        {...source, 'code': 'abc bank'},
        {...source, 'code': 'XYZBNK'}, // duplicate of src-1
        {...source, 'sourceKind': 'email'},
        {...source, 'label': ''},
        {...source, 'extra': true},
        {...source, 'createdAt': -1},
        {...source, 'sourceKind': 'notification', 'code': 'not a package'},
        {...pattern, 'tokens': <String>[]},
        {
          ...pattern,
          'tokens': ['lit:Paid', 'ws', 'lit:250'],
        },
        {
          ...pattern,
          'tokens': ['lit:Paid', 'ws', 'field:amount', 'ws', 'field:amount'],
        },
        {
          ...pattern,
          'tokens': ['lit:Paid', 'ws', 'field:account'],
        },
        {
          ...pattern,
          'tokens': ['lit:Paid', 'ws', 'regex:.*'],
        },
        {...pattern, 'direction': 'sideways'},
        {...pattern, 'hits': -1},
        {...pattern, 'id': 'bad id'},
        {...pattern, 'version': 2},
      ]) {
        expect(() => CaptureCodec.decode(withRecord(bad)), throwsFormatException, reason: '$bad');
      }
    });

    test('a source holds at most 20 taught formats', () {
      final twenty = {for (var i = 0; i < 20; i++) 'pat-$i': _pattern('pat-$i')};
      expect(CaptureCodec.decode(CaptureCodec.encode(_taughtConfig(patterns: twenty))).patterns, hasLength(20));
      final more = {...twenty, 'pat-20': _pattern('pat-20')};
      expect(() => CaptureCodec.decode(CaptureCodec.encode(_taughtConfig(patterns: more))), throwsFormatException);
    });

    test('a v9 file is refused by a v8-only reader with the newer-version message', () {
      final v9 = _json(Backup.toJson(_data, const Settings(), exportedAt: 0));
      expect(v9['version'], greaterThanOrEqualTo(9)); // F4 writes v10; capture records are the same
      expect(
        () => Backup.checkVersion(v9, supported: 8),
        throwsA(
          predicate(
            (e) => '$e'.contains('This backup was made by a newer version of Orbit. Update Orbit to restore it.'),
          ),
        ),
      );
      Backup.checkVersion(v9);
      expect(
        () => Backup.fromJson(jsonEncode({...v9, 'version': Backup.version + 1})),
        throwsA(predicate((e) => '$e'.contains('newer version of Orbit'))),
      );
    });

    test('a pre-v9 file cannot carry sources or taught formats', () {
      final records = [
        for (final v in CaptureCodec.encode(_taughtConfig()).values) jsonDecode(v) as Map<String, dynamic>,
      ];
      final doc = _json(Backup.toJson(_data, const Settings(), modules: {'capture': records}, exportedAt: 0));
      expect(Backup.modules(jsonEncode(doc))['capture'], hasLength(records.length));
      for (final v in [7, 8]) {
        expect(() => Backup.modules(jsonEncode({...doc, 'version': v})), throwsException, reason: 'v$v');
        expect(() => Backup.fromJson(jsonEncode({...doc, 'version': v})), throwsException, reason: 'v$v');
      }
    });
  });

  group('portable settings validation', () {
    test('all settings, mappings, trust and hashed dismissals round trip', () {
      final original = _config();
      final decoded = CaptureCodec.decode(CaptureCodec.encode(original));
      expect(decoded.settings, original.settings);
      expect(decoded.mappings, original.mappings);
      expect(decoded.trusted, original.trusted);
      expect(decoded.dismissed, original.dismissed);
      expect(CaptureCodec.encode(decoded), CaptureCodec.encode(original));
    });

    test('an absent module is empty and every capture switch defaults off', () {
      final c = CaptureCodec.decode(const {});
      expect(c.settings, const CaptureSettings());
      expect(c.mappings, isEmpty);
      expect(c.trusted, isEmpty);
      expect(c.dismissed, isEmpty);
    });

    test('unknown fields, missing fields, wrong types and unsupported versions block', () {
      final valid = CaptureCodec.encodeSettings(_config().settings);
      final damaged = <Map<String, dynamic>>[
        {...valid, 'body': 'Synthetic message that must not enter a backup'},
        {...valid}..remove('enabled'),
        {...valid, 'enabled': 'true'},
        {
          ...valid,
          'sources': ['hdfc', 1],
        },
        {...valid, 'retentionDays': 0},
        {...valid, 'autoSaveCap': -1},
        {...valid, 'version': 2},
        {...valid, 'kind': 'future-kind'},
        {...CaptureCodec.encodeTrust(const TrustedRule('rule-1', 1, 100)), 'ruleRevision': 0},
        {...CaptureCodec.encodeTrust(const TrustedRule('rule-1', 1, 100)), 'cap': -1},
        {'kind': 'mapping', 'version': 1, 'hint': 'hdfc:unknown:4321', 'accountId': 'bank'},
        {'kind': 'mapping', 'version': 1, 'hint': _hint.code, 'accountId': ''},
        {'kind': 'dismissed', 'version': 1, 'hash': 'unhashed-payment'},
      ];
      for (final record in damaged) {
        final snapshot = CaptureModule.fromBackup([record]);
        expect(snapshot.rows, isEmpty, reason: '$record');
        expect(snapshot.findings.single.code, 'capture_invalid');
        expect(snapshot.findings.single.severity, Severity.blocking);
      }
      for (final raw in ['{', '[]', 'null']) {
        expect(() => CaptureCodec.decode({'settings': raw}), throwsFormatException);
      }
    });

    test('duplicate record identities cannot silently overwrite earlier settings', () {
      final rows = CaptureCodec.encode(_config()).values.map((s) => jsonDecode(s) as Map<String, dynamic>);
      for (final record in rows) {
        expect(CaptureModule.fromBackup([record, record]).findings.single.severity, Severity.blocking);
      }
    });

    test('a database row under the wrong key is refused', () {
      final settings = jsonEncode(CaptureCodec.encodeSettings(const CaptureSettings()));
      expect(() => CaptureCodec.decode({'wrong-key': settings}), throwsFormatException);
    });

    test('only missing or deleted incoming accounts raise mapping warnings', () {
      final snapshot = CaptureModule.fromBackup([CaptureCodec.encodeMapping(const AccountMapping(_hint, 'bank'))]);
      expect(CaptureModule.staticFindings(snapshot, _data), isEmpty);
      for (final data in [
        _data.copyWith(accounts: []),
        _data.copyWith(accounts: [_account.copyWith(deleted: true)]),
      ]) {
        final finding = CaptureModule.staticFindings(snapshot, data).single;
        expect(finding.code, 'capture_mappings');
        expect(finding.severity, Severity.warning);
        expect(finding.sampleIds, [_hint.code]);
      }
    });
  });

  group('real database, backup and restore', () {
    late OrbitDatabase db;
    late CaptureModule module;
    late Directory tmp;
    late _Prefs prefs;
    late _Undo undo;
    late OrbitRestoreStorage storage;
    late List<CaptureEventRow> events;
    late List<CaptureItemRow> items;

    setUp(() async {
      db = OrbitDatabase(NativeDatabase.memory());
      module = CaptureModule(db);
      tmp = Directory.systemTemp.createTempSync('orbit_capture_');
      prefs = _Prefs();
      undo = _Undo();
      storage = OrbitRestoreStorage(
        db,
        prefs,
        undo,
        RestoreJournal(tmp, _SyntheticCipher()),
        RestoreMutationBoundary(),
        modules: PortableModules.create(db),
        clock: () => 1794484800000,
      );
      await OrbitDao(db).replaceAll(_data);
      await module.replace(CaptureCodec.encode(_config()));
      await db
          .into(db.captureEvents)
          .insert(
            const CaptureEventRow(
              id: 'event-1',
              sourceKind: 'notification',
              sourceApp: 'synthetic.bank',
              deliveryKey: 'delivery-1',
              receivedAt: 1794484800000,
              title: 'Synthetic title',
              body: 'Synthetic raw body',
              bodyHash: 'synthetic-hash',
              parseStatus: 'parsed',
              parseJson: '{"synthetic":"parsed"}',
              itemId: 'item-1',
            ),
          );
      await db
          .into(db.captureItems)
          .insert(
            const CaptureItemRow(
              id: 'item-1',
              paymentKey: 'synthetic-payment',
              state: 'new',
              proposalJson: '{"synthetic":"proposal"}',
              matchJson: '{}',
              occurredAt: 1794484800000,
              createdAt: 1794484800000,
              updatedAt: 1794484800000,
              revision: 1,
            ),
          );
      events = await db.select(db.captureEvents).get();
      items = await db.select(db.captureItems).get();
    });
    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    Future<void> expectLocalRowsUnchanged() async {
      expect(await db.select(db.captureEvents).get(), events);
      expect(await db.select(db.captureItems).get(), items);
    }

    Future<PreparedRestore> prepare(String text, RestoreCoordinator coordinator) async => coordinator.prepare(
      RestoreCandidate(
        'Synthetic backup',
        RestoreSnapshot(
          Backup.fromJson(text),
          const Settings(),
          0,
          modules: [for (final e in Backup.modules(text).entries) PortableModules.fromBackup(e.key, e.value)],
        ),
        true,
      ),
    );

    test('portable backup contains settings only, never messages, proposals or matches', () async {
      final rows = await PortableModules.backupRows(PortableModules.create(db));
      final text = Backup.toJson(_data, const Settings(), modules: rows, exportedAt: 0);
      for (final privateValue in [
        'Synthetic raw body',
        'Synthetic title',
        'synthetic-hash',
        'synthetic-payment',
        'event-1',
        'item-1',
        'proposalJson',
        'parseJson',
        'matchJson',
      ]) {
        expect(text, isNot(contains(privateValue)), reason: privateValue);
      }
      final snapshot = PortableModules.fromBackup('capture', Backup.modules(text)['capture']!);
      expect(snapshot.findings, isEmpty);
      expect(snapshot.rows, (await module.capture()).rows);
      await expectLocalRowsUnchanged();
    });

    test('a complete restore restores settings and leaves local inbox evidence untouched', () async {
      const incoming = CaptureConfig(settings: CaptureSettings(sources: {'gpay'}));
      final records = CaptureCodec.encode(incoming).values.map((s) => jsonDecode(s) as Map<String, dynamic>).toList();
      final text = Backup.toJson(_data, const Settings(), modules: {'capture': records}, exportedAt: 0);
      final coordinator = RestoreCoordinator(storage);
      final prepared = await prepare(text, coordinator);
      expect(prepared.preview.canReplace, isTrue);
      expect(await coordinator.commit(prepared.token), isA<RestoreSuccess>());
      expect((await module.capture()).rows, CaptureCodec.encode(incoming));
      await expectLocalRowsUnchanged();
    });

    test('an older v6 backup without capture clears portable settings and keeps local rows', () async {
      final legacy = jsonDecode(Backup.toJson(_data, const Settings(), exportedAt: 0)) as Map<String, dynamic>;
      legacy['version'] = 6;
      legacy.remove('modules');
      final coordinator = RestoreCoordinator(storage);
      final prepared = await prepare(jsonEncode(legacy), coordinator);
      expect(await coordinator.commit(prepared.token), isA<RestoreSuccess>());
      expect((await module.capture()).rows, isEmpty);
      expect(CaptureCodec.decode((await module.capture()).rows).settings, const CaptureSettings());
      await expectLocalRowsUnchanged();
    });

    test('damaged capture blocks the restore before staging or changing any data', () async {
      final baseline = await module.capture();
      final text = Backup.toJson(
        _data,
        const Settings(),
        modules: {
          'capture': [
            {...CaptureCodec.encodeSettings(const CaptureSettings()), 'body': 'Synthetic private text'},
          ],
        },
        exportedAt: 0,
      );
      final coordinator = RestoreCoordinator(storage);
      final prepared = await prepare(text, coordinator);
      expect(prepared.preview.canReplace, isFalse);
      expect(await coordinator.commit(prepared.token), isA<RestoreBlocked>());
      expect(undo.saves, 0);
      expect(tmp.listSync(), isEmpty);
      expect((await module.capture()).rows, baseline.rows);
      expect((await OrbitDao(db).snapshot()).accounts.single.id, 'bank');
      await expectLocalRowsUnchanged();
    });

    test('a failed settings write rolls capture settings back with the ledger', () async {
      final baseline = await module.capture();
      final coordinator = RestoreCoordinator(storage);
      final prepared = await prepare(Backup.toJson(_data, const Settings(), exportedAt: 0), coordinator);
      prefs.failNext = true;
      expect(await coordinator.commit(prepared.token), isA<RestoreFailed>());
      expect((await module.capture()).rows, baseline.rows);
      expect(await OrbitDao(db).restoreReceipt(), isNull);
      await expectLocalRowsUnchanged();
    });

    test('an invalid module replacement validates before deleting current settings', () async {
      final baseline = await module.capture();
      await expectLater(module.replace({'settings': '{}'}), throwsFormatException);
      expect((await module.capture()).rows, baseline.rows);
    });

    List<Map<String, dynamic>> records(CaptureConfig c) => [
      for (final v in CaptureCodec.encode(c).values) jsonDecode(v) as Map<String, dynamic>,
    ];

    Future<RestoreCommitResult> restoreVersion(int version, CaptureConfig incoming) async {
      final doc = _json(Backup.toJson(_data, const Settings(), modules: {'capture': records(incoming)}, exportedAt: 0));
      doc['version'] = version;
      final coordinator = RestoreCoordinator(storage);
      final prepared = await prepare(jsonEncode(doc), coordinator);
      expect(prepared.preview.canReplace, isTrue);
      return coordinator.commit(prepared.token);
    }

    test('a v7 backup restores capture settings and clears custom sources and taught formats', () async {
      await module.replace(CaptureCodec.encode(_taughtConfig()));
      const incoming = CaptureConfig(settings: CaptureSettings(enabled: true, sources: {'gpay'}));
      expect(await restoreVersion(7, incoming), isA<RestoreSuccess>());
      final restored = CaptureCodec.decode((await module.capture()).rows);
      expect(restored.settings, incoming.settings);
      expect(restored.customSources, isEmpty);
      expect(restored.patterns, isEmpty);
      await expectLocalRowsUnchanged();
    });

    test('an F2-only v8 backup restores mappings with no custom sources', () async {
      await module.replace(CaptureCodec.encode(_taughtConfig()));
      final incoming = _config();
      expect(await restoreVersion(8, incoming), isA<RestoreSuccess>());
      final restored = CaptureCodec.decode((await module.capture()).rows);
      expect(restored.mappings, incoming.mappings);
      expect(restored.trusted, incoming.trusted);
      expect(restored.customSources, isEmpty);
      expect(restored.patterns, isEmpty);
      final v8 = _json(Backup.toJson(_data, const Settings(), exportedAt: 0))..['version'] = 8;
      expect(Backup.forRestore(jsonEncode(v8)).warnings, isEmpty);
      await expectLocalRowsUnchanged();
    });

    test('a v9 backup round trips custom sources and taught formats through a real restore', () async {
      await module.replace(CaptureCodec.encode(_taughtConfig()));
      final rows = await PortableModules.backupRows(PortableModules.create(db));
      final text = Backup.toJson(_data, const Settings(), modules: rows, exportedAt: 0);
      expect(_json(text)['version'], greaterThanOrEqualTo(9)); // F4 writes v10
      await module.replace(CaptureCodec.encode(_config()));
      final coordinator = RestoreCoordinator(storage);
      final prepared = await prepare(text, coordinator);
      expect(prepared.preview.canReplace, isTrue);
      expect(await coordinator.commit(prepared.token), isA<RestoreSuccess>());
      final restored = CaptureCodec.decode((await module.capture()).rows);
      expect(restored.customSources, _taughtConfig().customSources);
      expect(restored.patterns, _taughtConfig().patterns);
      await expectLocalRowsUnchanged();
    });

    test('a taught format whose source is missing is dropped with a warning', () async {
      final incoming = _taughtConfig(
        patterns: {
          'pat-1': _pattern('pat-1'),
          'orphan': _pattern('orphan', sourceId: 'gone'),
        },
      );
      final snapshot = PortableModules.fromBackup('capture', records(incoming));
      final findings = CaptureModule.staticFindings(snapshot, _data);
      expect(findings.map((f) => (f.code, f.severity)), [('capture_patterns', Severity.warning)]);
      expect(await restoreVersion(9, incoming), isA<RestoreSuccess>());
      final restored = CaptureCodec.decode((await module.capture()).rows);
      expect(restored.patterns.keys, ['pat-1']);
    });

    test('redelivered notifications are unique by source, delivery key and body hash', () async {
      final duplicate = events.single.copyWith(id: 'event-2');
      await expectLater(db.into(db.captureEvents).insert(duplicate), throwsException);
      await db.into(db.captureEvents).insert(duplicate.copyWith(bodyHash: 'updated-hash'));
      await db.into(db.captureEvents).insert(duplicate.copyWith(id: 'event-3', deliveryKey: 'delivery-2'));
      expect(await db.select(db.captureEvents).get(), hasLength(3));
    });

    test('one payment key cannot create two capture items', () async {
      await expectLater(db.into(db.captureItems).insert(items.single.copyWith(id: 'item-2')), throwsException);
      expect(await db.select(db.captureItems).get(), items);
    });
  });
}

class _Prefs implements RestoreSettingsPort {
  Settings value = const Settings();
  bool failNext = false;
  @override
  Future<Settings> load() async => value;
  @override
  Future<void> saveChecked(Settings settings) async {
    if (failNext) {
      failNext = false;
      throw StateError('Synthetic settings failure');
    }
    value = settings;
  }
}

class _Undo implements RestoreUndoPort {
  int saves = 0;
  @override
  Future<String> saveBaseline() async => 'synthetic-undo-${++saves}';
  @override
  void delete(String name) {}
}

// Fake cipher for synthetic host tests only; the production journal uses the device Keystore.
class _SyntheticCipher implements JournalCipher {
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList(plain);
  @override
  Future<Uint8List> open(Uint8List sealed) async => Uint8List.fromList(sealed);
}
