import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, BudgetRecordRow;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/data/budgets_module.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

class _Settings implements RestoreSettingsPort {
  Settings value = const Settings();
  bool failNext = false;
  @override
  Future<Settings> load() async => value;
  @override
  Future<void> saveChecked(Settings settings) async {
    if (failNext) {
      failNext = false;
      throw StateError('Synthetic settings write failure');
    }
    value = settings;
  }
}

class _Undo implements RestoreUndoPort {
  @override
  Future<String> saveBaseline() async => 'synthetic-undo';
  @override
  void delete(String name) {}
}

const _budget = Budget(
  id: 'food',
  categoryId: null,
  amount: 100000,
  sortOrder: 0,
  periods: '202611:120000',
);
const _data = OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  txs: [],
  recurring: [],
  currencies: [
    Currency(
      code: 'INR',
      name: 'Synthetic rupees',
      symbol: 'INR ',
      rate: 1,
      main: true,
    ),
  ],
  budgets: [_budget],
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late BudgetStore store;
  late OrbitDao dao;
  final mark = BudgetMark('food', LocalDate(2026, 11, 1), 80);

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_budget');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in File(
      'test/fixtures/legacy-schema-v13.sql',
    ).readAsStringSync().split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
        raw.execute(line);
      }
    }
    raw.execute(
      'INSERT INTO budgets (id, categoryId, amount, sortOrder, periods) VALUES (?, ?, ?, ?, ?)',
      [
        _budget.id,
        _budget.categoryId,
        _budget.amount,
        _budget.sortOrder,
        _budget.periods,
      ],
    );
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    dao = OrbitDao(db);
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    expect((await dao.snapshot()).budgets, [
      _budget,
    ], reason: 'the v13 budget survives the first open');
    await dao.replaceAll(_data);
    store = BudgetStore(
      runtime,
      expectedDatasetGeneration: runtime.datasetGeneration.value,
    );
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Matcher refused(String message) => throwsA(predicate((e) => '$e'.contains(message)));

  test(
    'v13 upgrade adds records and preserves legacy budget amounts',
    () async {
      expect((await BudgetStore.load(db)).plans, isEmpty);
      expect((await dao.snapshot()).budgets, [_budget]);
      expect(await db.layoutProblem(db.budgetRecords), isNull);
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        ),
        db.schemaVersion,
      );
    },
  );

  test(
    'settings save and alert marks persist without changing core budgets',
    () async {
      final plan = const BudgetPlan.legacy('food').copyWith(alertsOn: true);
      await store.savePlan(plan);
      await store.addMarks([mark, mark]);
      final snapshot = await BudgetStore.load(db);
      expect(snapshot.plans['food'], plan);
      expect(snapshot.marks, {mark});
      expect(await db.select(db.budgetRecords).get(), hasLength(2));
      expect((await dao.snapshot()).budgets, [_budget]);
      final reopened = OrbitDatabase(
        NativeDatabase(File('${tmp.path}/orbit.db')),
      );
      try {
        expect((await BudgetStore.load(reopened)).plans['food'], plan);
        expect((await BudgetStore.load(reopened)).marks, {mark});
      } finally {
        await reopened.close();
      }
    },
  );

  test(
    'observation sees settings and marks only after committed writes',
    () async {
      final values = <BudgetRecords>[];
      final ready = Completer<void>();
      final done = Completer<void>();
      final sub = BudgetStore.observe(db).listen((value) {
        values.add(value);
        if (!ready.isCompleted) ready.complete();
        if (value.marks.contains(mark) && !done.isCompleted) done.complete();
      });
      try {
        await ready.future;
        await store.savePlan(const BudgetPlan.forNewBudget('food'));
        await store.addMarks([mark]);
        await done.future.timeout(const Duration(seconds: 5));
        expect(values.first.plans, isEmpty);
        expect(values.last.plans.keys, ['food']);
      } finally {
        await sub.cancel();
      }
    },
  );

  test(
    'all record commands refuse a stale generation without changing records',
    () async {
      await store.savePlan(const BudgetPlan.legacy('food'));
      await store.addMarks([mark]);
      final before = (await BudgetsModule(db).capture()).rows;
      runtime.datasetGeneration.value++;
      await expectLater(
        store.savePlan(const BudgetPlan.forNewBudget('food')),
        refused('Data was replaced'),
      );
      await expectLater(
        store.addMarks([BudgetMark('food', mark.periodStart, 100)]),
        refused('Data was replaced'),
      );
      await expectLater(store.removeFor('food'), refused('Data was replaced'));
      expect((await BudgetsModule(db).capture()).rows, before);
    },
  );

  test(
    'generation is checked after waiting for the shared mutation boundary',
    () async {
      final entered = Completer<void>(), unlock = Completer<void>();
      final replacement = runtime.boundary.mutate(() async {
        entered.complete();
        await unlock.future;
        runtime.datasetGeneration.value++;
      });
      await entered.future;
      final result = expectLater(
        store.savePlan(const BudgetPlan.forNewBudget('food')),
        refused('Data was replaced'),
      );
      unlock.complete();
      await replacement;
      await result;
      expect((await BudgetStore.load(db)).plans, isEmpty);
    },
  );

  test(
    'recovery gate, missing budget and damaged plan refuse before any write',
    () async {
      runtime.startup.value = const StartupRecovering();
      await expectLater(
        store.savePlan(const BudgetPlan.legacy('food')),
        refused('Data is not ready'),
      );
      runtime.startup.value = const StartupReady();
      await expectLater(
        store.savePlan(const BudgetPlan.forNewBudget('missing')),
        refused('no longer exists'),
      );
      await expectLater(
        store.savePlan(
          const BudgetPlan.legacy('food').copyWith(monthStartDay: 32),
        ),
        throwsFormatException,
      );
      expect((await BudgetStore.load(db)).plans, isEmpty);
    },
  );

  test(
    'invalid alert batch rolls back and deleted budgets never get marks',
    () async {
      await expectLater(
        store.addMarks([mark, BudgetMark('food', mark.periodStart, 0)]),
        throwsFormatException,
      );
      expect((await BudgetStore.load(db)).marks, isEmpty);
      await store.addMarks([mark, BudgetMark('gone', mark.periodStart, 80)]);
      expect((await BudgetStore.load(db)).marks, {mark});
    },
  );

  test(
    'two queued checks can claim a threshold for delivery only once',
    () async {
      final results = await Future.wait([
        store.addMarks([mark]),
        store.addMarks([mark]),
      ]);
      expect(results, [
        {mark},
        <BudgetMark>{},
      ]);
      expect(await store.addMarks([mark]), isEmpty);
      expect((await BudgetStore.load(db)).marks, {mark});
    },
  );

  test(
    'record clearing matches complete ids, including colon and prefix siblings',
    () async {
      final ids = ['food', 'food:sub', 'foodish'];
      await dao.replaceAll(
        _data.copyWith(
          budgets: [
            for (final id in ids) Budget(id: id, categoryId: null, amount: 10000, sortOrder: 0),
          ],
        ),
      );
      for (final id in ids) {
        await store.savePlan(BudgetPlan.legacy(id));
        await store.addMarks([BudgetMark(id, mark.periodStart, 80)]);
      }
      await store.removeFor('food');
      final records = await BudgetStore.load(db);
      expect(records.plans.keys.toSet(), {'food:sub', 'foodish'});
      expect(records.marks.map((m) => m.budgetId).toSet(), {
        'food:sub',
        'foodish',
      });
      expect((await dao.snapshot()).budgets, hasLength(3));
    },
  );

  test('backup capture validates live rows and replacement validates before deleting', () async {
    final module = BudgetsModule(db);
    await store.savePlan(const BudgetPlan.legacy('food'));
    final before = (await module.capture()).rows;
    await expectLater(
      module.replace({'unknown:key': '{}'}),
      throwsFormatException,
    );
    expect((await module.capture()).rows, before);
    await db.into(db.budgetRecords).insert(const BudgetRecordRow(recordKey: 'unknown:key', json: '{}'));
    await expectLater(module.capture(), throwsFormatException);
  });

  RestoreCoordinator gateway({_Settings? settings}) => RestoreCoordinator(
    OrbitRestoreStorage(
      db,
      settings ?? _Settings(),
      _Undo(),
      RestoreJournal(Directory('${tmp.path}/test-journal'), _Cipher()),
      runtime.boundary,
      modules: PortableModules.create(db),
      clock: () => DateTime(2026, 11, 13, 12).millisecondsSinceEpoch,
    ),
  );

  Future<RestoreCommitResult> restore(
    String backup, {
    _Settings? settings,
  }) async {
    final g = gateway(settings: settings);
    final p = await g.prepare(
      RestoreCandidate(
        'Synthetic budget backup',
        RestoreSnapshot(
          Backup.fromJson(backup),
          const Settings(),
          0,
          modules: [
            for (final e in Backup.modules(backup).entries) PortableModules.fromBackup(e.key, e.value),
          ],
        ),
        true,
      ),
    );
    return g.commit(p.token);
  }

  test('registered backup round trip restores plans and marks through the real protocol', () async {
    await store.savePlan(const BudgetPlan.forNewBudget('food'));
    await store.addMarks([mark]);
    final before = (await BudgetsModule(db).capture()).rows;
    final modules = await PortableModules.backupRows(
      PortableModules.create(db),
    );
    final backup = Backup.toJson(
      await dao.snapshot(),
      const Settings(),
      modules: modules,
      exportedAt: 0,
    );
    await BudgetsModule(db).replace({});
    expect(await restore(backup), isA<RestoreSuccess>());
    expect((await BudgetsModule(db).capture()).rows, before);
    expect((await dao.snapshot()).budgets, [_budget]);
  });

  test(
    'v6 backup without budgetSettings section clears old settings and marks',
    () async {
      await store.savePlan(const BudgetPlan.forNewBudget('food'));
      await store.addMarks([mark]);
      final document = jsonDecode(
        Backup.toJson(_data, const Settings(), exportedAt: 0),
      ) as Map<String, dynamic>;
      document['version'] = 6;
      final backup = jsonEncode(document);
      expect(await restore(backup), isA<RestoreSuccess>());
      final records = await BudgetStore.load(db);
      expect(records.plans, isEmpty);
      expect(records.marks, isEmpty);
      expect((await dao.snapshot()).budgets, [_budget]);
    },
  );

  test('settings failure after replacement rolls back budgets and records together', () async {
    await store.savePlan(const BudgetPlan.legacy('food'));
    await store.addMarks([mark]);
    final before = (await BudgetsModule(db).capture()).rows;
    final incoming = BudgetRecordCodec.encode(
      BudgetRecords(
        plans: {
          'food': const BudgetPlan.forNewBudget(
            'food',
            kind: BudgetPeriodKind.weekly,
          ),
        },
        marks: {BudgetMark('food', LocalDate(2026, 11, 9), 100)},
      ),
    );
    final backup = Backup.toJson(
      _data.copyWith(budgets: [_budget.copyWith(amount: 50000)]),
      const Settings(carryOver: true),
      modules: {'budgetSettings': BudgetRecordCodec.toBackup(incoming)},
      exportedAt: 0,
    );
    expect(
      await restore(backup, settings: _Settings()..failNext = true),
      isA<RestoreFailed>(),
    );
    expect((await BudgetsModule(db).capture()).rows, before);
    expect((await dao.snapshot()).budgets, [_budget]);
    expect(Directory('${tmp.path}/test-journal').listSync(), isEmpty);
  });

  test(
    'damaged budgetSettings section blocks the protocol and preserves the baseline',
    () async {
      await store.savePlan(const BudgetPlan.legacy('food'));
      final before = (await BudgetsModule(db).capture()).rows;
      final backup = Backup.toJson(
        _data.copyWith(budgets: []),
        const Settings(),
        modules: {
          'budgetSettings': [
            {
              'recordKey': 'plan:food',
              'value': {'v': 2},
            },
          ],
        },
        exportedAt: 0,
      );
      expect(await restore(backup), isA<RestoreBlocked>());
      expect((await BudgetsModule(db).capture()).rows, before);
      expect((await dao.snapshot()).budgets, [_budget]);
    },
  );
}
