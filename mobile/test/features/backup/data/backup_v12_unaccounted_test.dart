// Portable backup v12 (0.6 F5 investments rework, shared with F4's v12): a trade may come from Unaccounted
// (origin `UNACCOUNTED`, no money entries). An older file claiming one is damaged; older files with ordinary
// trades still restore. Synthetic data only.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  const data = OrbitData(groups: [], accounts: [], categories: [], txs: [], recurring: [], currencies: []);
  Map<String, Object?> trade(String origin) => {'kind': 'trade', 'id': 't-$origin', 'origin': origin};

  String document(int version, List<Map<String, Object?>> investments) {
    final o = jsonDecode(
      Backup.toJson(data, const Settings(), modules: {'investments': investments}),
    ) as Map<String, dynamic>;
    return jsonEncode(o..['version'] = version);
  }

  test('a pre-v12 file claiming a trade from Unaccounted is damaged', () {
    for (final v in [9, 10, 11]) {
      expect(
        () => Backup.forRestore(document(v, [trade('MANUAL'), trade('UNACCOUNTED')])),
        throwsA(predicate((e) => '$e'.contains('investments section is damaged'))),
        reason: 'v$v',
      );
    }
  });

  test('pre-v12 files with ordinary trades still restore', () {
    for (final v in [9, 10, 11]) {
      final modules = Backup.forRestore(document(v, [trade('MANUAL'), trade('CONVERTED')])).modules;
      expect(modules['investments'], hasLength(2), reason: 'v$v');
    }
  });

  test('this writer is v12 or later', () => expect(Backup.version, greaterThanOrEqualTo(12)));

  test(
    'a v12 file keeps its trades from Unaccounted',
    () {
      final modules = Backup.forRestore(document(12, [trade('UNACCOUNTED')])).modules;
      expect(modules['investments']!.single['origin'], 'UNACCOUNTED');
    },
  );
}
