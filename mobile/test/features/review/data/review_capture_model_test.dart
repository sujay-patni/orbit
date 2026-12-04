import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/capture/data/capture_reads.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/review/data/review_capture_model.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

CapturePeriodSummary count(int value) => CapturePeriodSummary(toReview: value, itemIds: const [], couldNotRead: 0);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  ReviewCaptureModel? model;
  final month = YearMonth(2026, 10);

  Future<void> until(bool Function() condition) async {
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (!condition()) {
      if (DateTime.now().isAfter(end)) {
        fail('Capture count did not settle');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  int? readyCount() => switch (model!.state.value) {
    SectionReady<int>(:final value) => value,
    _ => null,
  };

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_review_capture');
    db = OrbitDatabase(NativeDatabase.memory());
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
  });
  tearDown(() async {
    await model?.dispose();
    model = null;
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test('canonical period count includes last millisecond, excludes next period, refreshes on dismissal', () async {
    final period = monthPeriod(month, runtime.settings.value);
    final repo = CaptureRepository(
      db,
      runtime.boundary,
      runtime.datasetGeneration,
    );
    CaptureMessage sms(int at, String id) => CaptureMessage(
      sourceKind: CaptureSourceKind.sms,
      sourceApp: 'sms',
      sender: 'VM-HDFCBK',
      body: 'Rs.180.00 spent on HDFC Bank Card x4321 at CAFE $id',
      receivedAt: at,
      deliveryKey: id,
    );
    await repo.intake([
      sms(period.startEpoch - 1, 'before'),
      sms(period.startEpoch, 'start'),
      sms(period.endEpoch - 1, 'last'),
      sms(period.endEpoch, 'after'),
    ], expectedGeneration: 0);
    model = ReviewCaptureModel(runtime, month);
    await until(() => readyCount() == 2);
    expect(
      model!.forPeriod(
        monthPeriod(month.plusMonths(1), runtime.settings.value),
      ),
      isA<SectionUnavailable<int>>(),
    );
    final open = await repo.openItems();
    final item = open.firstWhere((i) => i.occurredAt == period.startEpoch);
    await repo.dismiss(
      item.id,
      expectedRevision: item.revision,
      expectedGeneration: 0,
    );
    await until(() => readyCount() == 1);
    // The settings change selects a different range; use F1's result as the reference.
    runtime.settings.value = runtime.settings.value.copyWith(
      monthStartDay: 25,
      monthStartWeekend: 'prevFriday',
    );
    final changed = monthPeriod(month, runtime.settings.value);
    final expected = await CaptureReads(db).periodSummary(changed.startEpoch, changed.endEpoch - 1);
    await until(() => readyCount() == expected.toReview);
    expect(model!.forPeriod(changed), isA<SectionReady<int>>());
  });

  test(
    'superseded month and dataset reads cannot publish old counts',
    () async {
      final reads = <Completer<CapturePeriodSummary>>[];
      model = ReviewCaptureModel(
        runtime,
        month,
        readPeriod: (_, _) {
          final pending = Completer<CapturePeriodSummary>();
          reads.add(pending);
          return pending.future;
        },
      );
      final published = <int>[];
      model!.state.addListener(() {
        if (readyCount() case final n?) {
          published.add(n);
        }
      });
      await until(() => reads.length == 1);
      model!.selectMonth(month.plusMonths(1));
      reads[0].complete(count(99));
      await until(() => reads.length == 2);
      runtime.datasetGeneration.value++;
      reads[1].complete(count(88));
      await until(() => reads.length == 3);
      reads[2].complete(count(3));
      await until(() => readyCount() == 3);
      expect(published, [3]);
    },
  );

  test('recovery blocks reads and unavailable remains distinct from a real zero; retry recovers', () async {
    runtime.startup.value = const StartupRecovering();
    var calls = 0;
    model = ReviewCaptureModel(
      runtime,
      month,
      readPeriod: (_, _) async {
        calls++;
        if (calls == 1) throw StateError('synthetic private raw error');
        return count(0);
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(calls, 0);
    expect(readyCount(), isNull);
    runtime.startup.value = const StartupReady();
    await until(
      () =>
          model!.state.value is SectionUnavailable<int> &&
          (model!.state.value as SectionUnavailable<int>).reason == ReviewCaptureModel.unavailable,
    );
    expect(readyCount(), isNull);
    await model!.refresh();
    expect(readyCount(), 0);
  });

  test('disposing an in-flight reader prevents publication and later subscriptions', () async {
    final pending = Completer<CapturePeriodSummary>();
    var calls = 0, notifications = 0;
    model = ReviewCaptureModel(
      runtime,
      month,
      readPeriod: (_, _) {
        calls++;
        return pending.future;
      },
    );
    model!.state.addListener(() => notifications++);
    await until(() => calls == 1);
    await model!.dispose();
    pending.complete(count(9));
    runtime.datasetGeneration.value++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(notifications, 0);
    expect(calls, 1);
  });
}
