// F4: ReviewInvestmentModel guards (stale dataset, recovery, dispose). Synthetic data only.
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
import 'package:orbit/features/investments/data/report/investment_pnl.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/review/data/review_investment_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

/// A ledger whose single tx id marks which read produced it.
OrbitData marked(String id) => OrbitData(
  groups: const [],
  accounts: const [],
  categories: const [],
  txs: [Tx(id: id, type: TxType.expense, date: 0, accountId: 'a', amount: 1, createdAt: 0, updatedAt: 0)],
  recurring: const [],
  currencies: const [],
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  ReviewInvestmentModel? model;

  Future<void> until(bool Function() condition, String what) async {
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (!condition()) {
      if (DateTime.now().isAfter(end)) fail('$what did not settle');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  String? readyMark() => switch (model!.state.value) {
    ReviewInvestmentReady(:final ledger) => ledger.txs.single.id,
    _ => null,
  };

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_review_investments');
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

  test('the real read gives F8 an empty book: ready, no sales, nothing booked', () async {
    model = ReviewInvestmentModel(runtime);
    await until(() => model!.state.value is ReviewInvestmentReady, 'first read');
    final ready = model!.current as ReviewInvestmentReady;
    expect(ready.generation, runtime.datasetGeneration.value);
    final pnl = ready.summaryFor(LocalDate(2026, 10, 1), LocalDate(2026, 10, 31)) as InvestmentPnlReady;
    expect(pnl.sales, isEmpty);
    expect(pnl.chargesBookedPaise, 0);
    expect(
      identical(ready.summaryFor(LocalDate(2026, 10, 1), LocalDate(2026, 10, 31)), pnl),
      isTrue,
      reason: 'one F8 summary per period on a source',
    );
  });

  test('a read superseded by a restored dataset never publishes; the old result is not current', () async {
    final reads = <Completer<(InvestmentSnapshot, OrbitData)>>[];
    model = ReviewInvestmentModel(
      runtime,
      read: () {
        final pending = Completer<(InvestmentSnapshot, OrbitData)>();
        reads.add(pending);
        return pending.future;
      },
    );
    final published = <String>[];
    model!.state.addListener(() {
      if (readyMark() case final mark?) published.add(mark);
    });
    await until(() => reads.length == 1, 'first read');
    reads[0].complete((const InvestmentSnapshot(), marked('first')));
    await until(() => readyMark() == 'first', 'first publication');

    // A restore bumps the generation: the published result stops being current at once, before any re-read.
    runtime.datasetGeneration.value++;
    expect(model!.current, isA<ReviewInvestmentLoading>());
    await until(() => reads.length == 2, 'second read');
    runtime.datasetGeneration.value++;
    reads[1].complete((const InvestmentSnapshot(), marked('stale')));
    await until(() => reads.length == 3, 'third read');
    reads[2].complete((const InvestmentSnapshot(), marked('fresh')));
    await until(() => readyMark() == 'fresh', 'fresh publication');
    expect(published, ['first', 'fresh']);
    expect((model!.current as ReviewInvestmentReady).generation, runtime.datasetGeneration.value);
  });

  test('recovery blocks reads; a failed read is unreadable, never an empty book; retry recovers', () async {
    runtime.startup.value = const StartupRecovering();
    var calls = 0;
    model = ReviewInvestmentModel(
      runtime,
      read: () async {
        calls++;
        if (calls == 1) throw StateError('synthetic private raw error');
        return (const InvestmentSnapshot(), marked('ok'));
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 0);
    expect(model!.current, isA<ReviewInvestmentLoading>());
    runtime.startup.value = const StartupReady();
    await until(() => model!.state.value is ReviewInvestmentUnreadable, 'failure');
    expect((model!.state.value as ReviewInvestmentUnreadable).reason, ReviewInvestmentModel.unreadable);
    await model!.refresh();
    expect(readyMark(), 'ok');
  });

  test('disposing with a read in flight publishes nothing and stops listening', () async {
    final pending = Completer<(InvestmentSnapshot, OrbitData)>();
    var calls = 0, notifications = 0;
    model = ReviewInvestmentModel(
      runtime,
      read: () {
        calls++;
        return pending.future;
      },
    );
    model!.state.addListener(() => notifications++);
    await until(() => calls == 1, 'first read');
    await model!.dispose();
    pending.complete((const InvestmentSnapshot(), marked('late')));
    runtime.datasetGeneration.value++;
    runtime.startup.value = const StartupReady();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(notifications, 0);
    expect(calls, 1);
  });
}
