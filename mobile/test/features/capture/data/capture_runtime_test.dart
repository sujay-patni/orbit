// F1 startup / resume hook (R1, 13 Nov): startup never waits on capture; skipped while capture is off.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';

import '../../../support/ledger_fixture.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

/// Holds every drain until released, to prove startup does not wait for it.
class _SlowBridge extends NoCaptureBridge {
  _SlowBridge();
  final release = Completer<void>();
  var drains = 0;
  @override
  Future<List<QueuedMessage>> drain(int max) async {
    drains++;
    await release.future;
    return const [];
  }
}

/// Emits native arrival events on demand.
class _ArrivingBridge extends NoCaptureBridge {
  _ArrivingBridge();
  final _arrivals = StreamController<void>.broadcast();
  var drains = 0;
  void arrive() => _arrivals.add(null);
  Future<void> close() => _arrivals.close();
  @override
  Stream<void> get arrivals => _arrivals.stream;
  @override
  Future<List<QueuedMessage>> drain(int max) async {
    drains++;
    return const [];
  }
}

class _QueuedBridge extends _ArrivingBridge {
  final queue = <QueuedMessage>[
    const QueuedMessage(
      12,
      CaptureMessage(
        sourceKind: CaptureSourceKind.sms,
        sourceApp: 'sms',
        sender: 'VM-HDFCBK',
        body: 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901',
        receivedAt: 1767225600000,
        deliveryKey: 'synthetic-queued-sms',
      ),
    ),
  ];
  final acked = <int>[];
  final firstDrainStarted = Completer<void>();
  Completer<void>? firstDrain;
  var sourceSyncs = 0;

  @override
  Future<void> setSources(Set<String> packages) async => sourceSyncs++;

  @override
  Future<List<QueuedMessage>> drain(int max) async {
    if (++drains == 1) {
      firstDrainStarted.complete();
      await firstDrain?.future;
    }
    return queue.take(max).toList();
  }

  @override
  Future<void> ack(List<int> ids) async {
    acked.addAll(ids);
    queue.removeWhere((item) => ids.contains(item.queueId));
  }
}

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('orbit_capture_runtime');
    db = OrbitDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<OrbitRuntime> runtime(CaptureBridge bridge, {MemoryKeyValueStore? prefs}) => OrbitRuntime.create(
    db,
    tmp,
    settingsFile: prefs ?? MemoryKeyValueStore(),
    backupPrefs: MemoryKeyValueStore(),
    cipher: _Cipher(),
    captureBridge: bridge,
  );

  Future<void> enableCapture([CaptureSettings settings = const CaptureSettings(enabled: true)]) => db
      .into(db.captureRecords)
      .insert(
        CaptureRecordRow(
          recordKey: CaptureCodec.settingsKey,
          json: jsonEncode(CaptureCodec.encodeSettings(settings)),
        ),
      );

  test('startup is ready while a capture drain is still running', () async {
    await enableCapture();
    final bridge = _SlowBridge();
    final r = await runtime(bridge);
    await r.start().timeout(const Duration(seconds: 5));
    expect(r.startup.value, isA<StartupReady>());
    await pumpEventQueue();
    expect(bridge.drains, 1);
    r.processCapture(); // a second trigger while one pass runs waits for it, then runs one more pass
    r.processCapture();
    await pumpEventQueue();
    expect(bridge.drains, 1);
    bridge.release.complete();
    await r.captureIdle;
    await r.captureIdle;
    expect(bridge.drains, 2);
  });

  test('a message arriving while Orbit is open is drained without opening the inbox', () async {
    await enableCapture();
    final bridge = _ArrivingBridge();
    final r = await runtime(bridge);
    await r.start();
    await r.captureIdle;
    expect(bridge.drains, 1);
    bridge.arrive();
    await pumpEventQueue();
    await r.captureIdle;
    expect(bridge.drains, 2);
    await bridge.close();
  });

  test('first launch after upgrade refreshes Scapia SMS senders before draining', () async {
    await enableCapture(const CaptureSettings(enabled: true, smsEnabled: true, sources: {'scapia'}));
    final bridge = _ScapiaBridge();
    final r = await runtime(bridge);
    await r.start();
    await r.captureIdle;
    expect(bridge.sendersAtDrain, {'SCAPIA', 'FEDBNK', 'FEDFIB', 'FEDSCP'});
    expect(bridge.permissionRequests, 0);
  });

  test('capture off: nothing is drained; a dataset change triggers a pass', () async {
    final bridge = _SlowBridge()..release.complete();
    final r = await runtime(bridge);
    await r.start();
    await r.captureIdle;
    expect(bridge.drains, 0);
    await enableCapture();
    r.datasetGeneration.value++;
    await r.captureIdle;
    expect(bridge.drains, 1);
  });

  test('saved Features Off pauses startup, arrival and replacement; On resumes the existing queue', () async {
    const config = CaptureSettings(enabled: true, smsEnabled: true, sources: {'hdfc'});
    await enableCapture(config);
    final bridge = _QueuedBridge();
    addTearDown(bridge.close);
    final prefs = MemoryKeyValueStore({'modules': 'capture:off'});
    final r = await runtime(bridge, prefs: prefs);
    final store = LedgerStore(r);
    addTearDown(store.dispose);
    var saves = 0;
    r.captureAfterIntake = () async => saves++;
    await r.start();
    bridge.arrive();
    r.processCapture();
    r.datasetGeneration.value++;
    await pumpEventQueue();
    expect(r.capturePasses, 0);
    expect(bridge.sourceSyncs, 0);
    expect(bridge.drains, 0);
    expect(bridge.acked, isEmpty);
    expect(bridge.queue, hasLength(1));
    expect(await db.select(db.captureEvents).get(), isEmpty);
    expect(saves, 0);

    await store.updateSettings(r.settings.value.copyWith(modules: 'capture:on'));
    await r.captureIdle;
    expect(await prefs.getString('modules'), 'capture:on');
    expect(bridge.acked, [12]);
    expect(bridge.queue, isEmpty);
    expect(await db.select(db.captureEvents).get(), hasLength(1));
    expect(saves, 1);
    expect((await CaptureRepository(db, r.boundary, r.datasetGeneration).config()).settings, config);
  });

  test('a posted recurring entry triggers a new capture pass', () async {
    await enableCapture();
    final bridge = _ArrivingBridge();
    addTearDown(bridge.close);
    final r = await runtime(bridge);
    await r.start();
    await r.captureIdle;
    expect(bridge.drains, 1);

    final dao = OrbitDao(db);
    await dao.replaceAll(Fx.ledger());
    await pumpEventQueue();
    await r.captureIdle;
    expect(bridge.drains, 1, reason: 'ordinary ledger rows do not trigger capture');

    final occurrence = Fx.tx('schedule-occurrence').copyWith(recurringId: 'schedule');
    await dao.upsertTx(occurrence);
    await pumpEventQueue();
    await r.captureIdle;
    expect(bridge.drains, 2);
  });

  test('turning Capture Off during a drain leaves read rows unacknowledged until re-enabled', () async {
    await enableCapture();
    final bridge = _QueuedBridge()..firstDrain = Completer<void>();
    addTearDown(bridge.close);
    final r = await runtime(bridge);
    final store = LedgerStore(r);
    addTearDown(store.dispose);
    var saves = 0;
    r.captureAfterIntake = () async => saves++;
    await r.start();
    await bridge.firstDrainStarted.future;
    await store.updateSettings(r.settings.value.copyWith(modules: 'capture:off'));
    bridge.firstDrain!.complete();
    await r.captureIdle;
    expect(bridge.acked, isEmpty);
    expect(bridge.queue, hasLength(1));
    expect(await db.select(db.captureEvents).get(), isEmpty);
    expect(saves, 0);

    await store.updateSettings(r.settings.value.copyWith(modules: 'capture:on'));
    await r.captureIdle;
    expect(bridge.drains, 2);
    expect(bridge.acked, [12]);
    expect(await db.select(db.captureEvents).get(), hasLength(1));
    expect(saves, 1);
  });

  test('restore publishes the portable Capture choice and resumes only after an enabled replacement', () async {
    await enableCapture();
    final bridge = _ArrivingBridge();
    addTearDown(bridge.close);
    final prefs = MemoryKeyValueStore();
    final r = await runtime(bridge, prefs: prefs);
    await r.start();
    await r.captureIdle;
    expect(bridge.drains, 1);

    Future<void> restore(String modules) async {
      final snapshot = await r.storage.capture();
      final incoming = RestoreSnapshot(
        snapshot.data,
        snapshot.settings.copyWith(modules: modules),
        snapshot.trashCount,
        modules: snapshot.modules,
        trashFingerprint: snapshot.trashFingerprint,
      );
      final prepared = await r.gateway.prepare(RestoreCandidate('Synthetic Capture restore', incoming, true));
      expect(await r.gateway.commit(prepared.token), isA<RestoreSuccess>());
      await r.captureIdle;
      expect(await prefs.getString('modules'), modules);
    }

    await restore('capture:off');
    expect(bridge.drains, 1);
    await restore('capture:on');
    expect(bridge.drains, 2);
  });

  test('no bridge passed (test harnesses): capture does no work, even when enabled', () async {
    await enableCapture();
    final r = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await r.start();
    r.processCapture();
    r.datasetGeneration.value++;
    await r.captureIdle;
    expect(r.startup.value, isA<StartupReady>());
    expect(r.capturePasses, 0);
  });

  test('a failing bridge never breaks startup', () async {
    await enableCapture();
    final r = await runtime(_ThrowingBridge());
    await r.start();
    await r.captureIdle;
    expect(r.startup.value, isA<StartupReady>());
  });
}

class _ThrowingBridge extends NoCaptureBridge {
  @override
  Future<List<QueuedMessage>> drain(int max) async => throw StateError('channel down');
}

class _ScapiaBridge extends NoCaptureBridge {
  Set<String> senders = {'SCAPIA', 'FEDBNK', 'FEDFIB'};
  Set<String>? sendersAtDrain;
  int permissionRequests = 0;

  @override
  Future<void> setSmsSenders(Set<String> codes) async => senders = codes;

  @override
  Future<void> requestSmsPermission() async => permissionRequests++;

  @override
  Future<List<QueuedMessage>> drain(int max) async {
    sendersAtDrain = senders;
    return const [];
  }
}
