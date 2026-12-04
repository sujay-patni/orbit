// F4: ReviewSharedModel (F5 SharedMonthReport observer) guards. Synthetic data only.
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
import 'package:orbit/features/review/data/review_shared_model.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/shared_money/data/sources/sources_month.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

/// A month report whose needs-review count marks which read produced it.
SharedMonthReady marked(Period period, int mark) =>
    SharedMonthReady(period: period, lines: const [], needsReview: mark);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  ReviewSharedModel? model;
  final month = YearMonth(2026, 10);

  Future<void> until(bool Function() condition, String what) async {
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (!condition()) {
      if (DateTime.now().isAfter(end)) fail('$what did not settle');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  int? readyMark() => switch (model!.state.value) {
    SectionReady(:final value) => value.needsReview,
    _ => null,
  };

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_review_shared');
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

  test('the real F5 read of an empty dataset is ready with no lines, for the selected period only', () async {
    model = ReviewSharedModel(runtime, month);
    await until(() => model!.state.value is SectionReady<SharedMonthReady>, 'first read');
    final period = monthPeriod(month, runtime.settings.value);
    final ready = (model!.forPeriod(period) as SectionReady<SharedMonthReady>).value;
    expect(ready.lines, isEmpty);
    expect(ready.needsReview, 0);
    expect(
      model!.forPeriod(monthPeriod(month.plusMonths(1), runtime.settings.value)),
      isA<SectionUnavailable<SharedMonthReady>>(),
      reason: 'never another month\'s result',
    );
  });

  test('superseded month and dataset reads cannot publish old reports', () async {
    final reads = <(Period, Completer<SharedMonthState>)>[];
    model = ReviewSharedModel(
      runtime,
      month,
      read: (period) {
        final pending = Completer<SharedMonthState>();
        reads.add((period, pending));
        return pending.future;
      },
    );
    final published = <int>[];
    model!.state.addListener(() {
      if (readyMark() case final n?) published.add(n);
    });
    await until(() => reads.length == 1, 'first read');
    model!.selectMonth(month.plusMonths(1));
    reads[0].$2.complete(marked(reads[0].$1, 99));
    await until(() => reads.length == 2, 'second read');
    expect(reads[1].$1, monthPeriod(month.plusMonths(1), runtime.settings.value));
    runtime.datasetGeneration.value++;
    reads[1].$2.complete(marked(reads[1].$1, 88));
    await until(() => reads.length == 3, 'third read');
    reads[2].$2.complete(marked(reads[2].$1, 3));
    await until(() => readyMark() == 3, 'fresh publication');
    expect(published, [3]);
  });

  test('F5 unavailable keeps F5\'s reason; a thrown read is unavailable, never zero; retry recovers', () async {
    var calls = 0;
    model = ReviewSharedModel(
      runtime,
      month,
      read: (period) async {
        calls++;
        if (calls == 1) return const SharedMonthUnavailable(SharedMonthReport.unavailable);
        if (calls == 2) throw StateError('synthetic private raw error');
        return marked(period, 0);
      },
    );
    await until(
      () =>
          calls == 1 &&
          model!.state.value is SectionUnavailable<SharedMonthReady> &&
          (model!.state.value as SectionUnavailable).reason == SharedMonthReport.unavailable,
      'F5 unavailable',
    );
    await model!.refresh();
    expect((model!.state.value as SectionUnavailable).reason, ReviewSharedModel.unavailable);
    await model!.refresh();
    expect(readyMark(), 0);
  });

  test('recovery blocks reads; disposing with a read in flight publishes nothing and stops listening', () async {
    runtime.startup.value = const StartupRecovering();
    final pending = Completer<SharedMonthState>();
    var calls = 0, notifications = 0;
    model = ReviewSharedModel(
      runtime,
      month,
      read: (_) {
        calls++;
        return pending.future;
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 0);
    runtime.startup.value = const StartupReady();
    await until(() => calls == 1, 'first read');
    model!.state.addListener(() => notifications++);
    await model!.dispose();
    pending.complete(marked(monthPeriod(month, runtime.settings.value), 9));
    runtime.datasetGeneration.value++;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(notifications, 0);
    expect(calls, 1);
  });
}
