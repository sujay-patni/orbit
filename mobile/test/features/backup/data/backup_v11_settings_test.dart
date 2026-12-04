// Portable backup v11 (0.6 F8, R1 allocation 25 Nov): `settings.digitGrouping` and `settings.modules`
// travel in backups and are absent while default; `setupDone` stays on the phone. Synthetic data only.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  const empty = OrbitData(groups: [], accounts: [], categories: [], txs: [], recurring: [], currencies: []);
  Map<String, dynamic> settingsOf(Settings s) =>
      (jsonDecode(Backup.toJson(empty, s, exportedAt: 1)) as Map<String, dynamic>)['settings'] as Map<String, dynamic>;

  test(
    'this writer is v11 or later (v12: 0.6 F4 shared accounts)',
    () => expect(Backup.version, greaterThanOrEqualTo(11)),
  );

  test('default grouping and modules are absent, so a default backup keeps its v10 settings bytes', () {
    final keys = settingsOf(const Settings()).keys;
    expect(keys, isNot(contains('digitGrouping')));
    expect(keys, isNot(contains('modules')));
    expect(keys, isNot(contains('setupDone')));
  });

  test('chosen grouping and modules round trip', () {
    const s = Settings(digitGrouping: Settings.groupingThousands, modules: 'investments:on,capture:off');
    final text = Backup.toJson(empty, s, exportedAt: 1);
    expect(Backup.fromJson(text).settings, s);
  });

  test('unknown grouping reads as automatic; non-text modules read as not chosen', () {
    final r = {...settingsOf(const Settings()), 'digitGrouping': 'myriad', 'modules': 7};
    final s = Backup.settingsFrom(r);
    expect(s.digitGrouping, Settings.groupingAuto);
    expect(s.modules, '');
  });

  test('a v10 reader refuses a v11 file with the newer-version message', () {
    expect(
      () => Backup.checkVersion({'version': 11}, supported: 10),
      throwsA(predicate((e) => '$e'.contains('newer version of Orbit'))),
    );
  });

  test('setupDone is stored on the phone only, apart from Settings', () async {
    final kv = MemoryKeyValueStore();
    final store = SettingsStore(kv);
    expect(await store.setupDone(), isFalse);
    await store.markSetupDone();
    expect(await store.setupDone(), isTrue);
    expect((await store.load()).toPrefs().keys, isNot(contains('setupDone')));
    await store.saveChecked(const Settings(digitGrouping: Settings.groupingIndian));
    expect(await store.setupDone(), isTrue, reason: 'a settings save keeps the local flag');
  });
}
