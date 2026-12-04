import 'dart:io';

import 'package:drift/native.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/platform/orbit_platform.dart';

/// Opens orbit.db where the previous Orbit release stored it. Room keeps it in WAL mode; a new file gets WAL too.
Future<OrbitDatabase> openOrbitDatabase({File? databaseFile}) async {
  final file = databaseFile ?? File(await OrbitPlatform.databasePath());
  await file.parent.create(recursive: true);
  return OrbitDatabase(
    NativeDatabase.createInBackground(
      file,
      setup: (db) => db.execute('PRAGMA journal_mode = WAL'),
    ),
  );
}
