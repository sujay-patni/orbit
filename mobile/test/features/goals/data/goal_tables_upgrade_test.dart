import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' hide GoalOptions;
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:sqlite3/sqlite3.dart';

/// F6 (ruling 2): a 0.4.2 database (version 13, Room layout) with an existing goal gains `goal_links` and
/// `goal_options` on upgrade, empty, and the goals module still reads and restores 0.4.2-format rows.
/// Synthetic data only.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('orbit_f6_upgrade_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  String v13WithGoal() {
    final path = '${tmp.path}/orbit.db';
    final db = sqlite3.open(path);
    final sql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();
    for (final line in sql.split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) db.execute(line);
    }
    const goal =
        '{"type":"goal","id":"g1","name":"Trip","kind":"saving","currency":"INR","targetMinor":6000000,'
        '"dueDate":null,"nextContributionDate":"2026-11-20","archived":false,"cycle":1,"revision":1,'
        '"createdAt":1000,"updatedAt":2000}';
    db.execute("INSERT INTO goals VALUES ('g1','Trip','saving','INR',6000000,NULL,'2026-11-20',0,1,1,1000,2000)");
    db.execute("INSERT INTO goal_allocations VALUES ('g1','bank',300000)");
    db.execute("INSERT INTO goal_events VALUES ('e1','g1',NULL,1,'create',0,1000,?)", [goal]);
    db.execute("INSERT INTO goal_events VALUES ('e2','g1','bank',1,'reserve',300000,2000,?)", [goal]);
    db.execute('PRAGMA user_version = 13');
    db.close();
    return path;
  }

  test('upgrade from a 0.4.2 database creates empty goal_links and goal_options with their indexes', () async {
    final path = v13WithGoal();
    final db = OrbitDatabase(NativeDatabase(File(path)));
    try {
      expect(await db.select(db.goalLinks).get(), isEmpty);
      expect(await db.select(db.goalOptions).get(), isEmpty);
      expect(await db.layoutProblem(db.goalLinks), isNull);
      expect(await db.layoutProblem(db.goalOptions), isNull);
      final indexes = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'goal_links'")
          .get();
      expect(
        indexes.map((r) => r.read<String>('name')).toSet(),
        containsAll({'index_goal_links_txId', 'index_goal_links_goalId'}),
      );
      expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.first, orbitSchemaVersion);
      // The existing goal is untouched and backs up in 0.4.2 format (no format row).
      final rows = (await GoalsModule(db).capture()).rows;
      expect(rows.keys.toSet(), {'g:g1', 'a:["g1","bank"]', 'e:e1', 'e:e2'});
    } finally {
      await db.close();
    }
  });

  test('restoring 0.4.2-format goal rows after upgrade leaves links and options consistent (empty)', () async {
    final path = v13WithGoal();
    final db = OrbitDatabase(NativeDatabase(File(path)));
    try {
      final module = GoalsModule(db);
      final legacy = (await module.capture()).rows;
      expect(legacy.containsKey('f:format'), isFalse);
      expect(GoalsModule.fromBackup([for (final v in legacy.values) GoalsModule.parseObject(v)]).findings, isEmpty);
      await db.transaction(() => module.replace(legacy));
      expect((await module.capture()).rows, legacy);
      expect(await db.select(db.goalLinks).get(), isEmpty);
      expect(await db.select(db.goalOptions).get(), isEmpty);
    } finally {
      await db.close();
    }
  });
}
