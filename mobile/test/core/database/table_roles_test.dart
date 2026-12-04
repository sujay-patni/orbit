import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/database/table_roles.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';

void main() {
  late OrbitDatabase db;
  setUp(() => db = OrbitDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('every table the database declares has exactly one role', () {
    final tables = {for (final t in db.allTables) t.actualTableName};
    expect(
      [
        for (final t in tables)
          if (TableRoles.of(t) == null) t,
      ],
      isEmpty,
      reason: 'add one line for each new table to TableRoles.added (lib/core/database/table_roles.dart)',
    );
    expect(tables, containsAll(coreTables));
  });

  test('every declared role names a real, non-core table', () {
    final tables = {for (final t in db.allTables) t.actualTableName};
    for (final e in TableRoles.added.entries) {
      expect(tables, contains(e.key), reason: '${e.key} is declared but the database has no such table');
      expect(coreTables, isNot(contains(e.key)), reason: '${e.key} is a core table; core roles are fixed');
      if (e.value.kind == TableRoleKind.module) {
        expect(PortableModules.names, contains(e.value.module), reason: '${e.key}: unknown module ${e.value.module}');
      }
    }
  });

  test('roles are distinct and device-only tables are not in backups', () {
    expect(TableRole.core, isNot(TableRole.deviceOnly));
    expect(const TableRole.module('goals'), const TableRole.module('goals'));
    expect(const TableRole.module('goals'), isNot(const TableRole.module('investments')));
    expect(TableRoles.notInBackup, containsAll(TableRoles.deviceOnly));
    expect(TableRoles.of('txs'), TableRole.core);
    expect(TableRoles.of('no_such_table'), isNull);
  });

  test('a backup carries the core ledger and portable modules only, never a not-in-backup table', () async {
    final modules = PortableModules.create(db);
    final json = jsonDecode(
      Backup.toJson(
        await OrbitDao(db).snapshot(),
        const Settings(),
        modules: await PortableModules.backupRows(modules),
        exportedAt: 1,
      ),
    ) as Map<String, dynamic>;
    final names = {...json.keys, ...((json['modules'] as Map?) ?? const {}).keys.cast<String>()};
    expect(names.intersection(TableRoles.notInBackup), isEmpty);
    expect(((json['modules'] as Map?) ?? const {}).keys.toSet().difference(PortableModules.names), isEmpty);
  });
}
