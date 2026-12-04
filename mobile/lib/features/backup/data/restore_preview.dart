import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// A feature module's portable rows (id → row JSON), including hidden metadata.
class RestoreModuleSnapshot {
  const RestoreModuleSnapshot(this.name, this.rows, {this.findings = const []});
  final String name;
  final Map<String, String> rows;
  final List<Finding> findings;
}

class RestoreSnapshot {
  const RestoreSnapshot(
    this.data,
    this.settings,
    this.trashCount, {
    this.modules = const [],
    this.trashFingerprint = '',
    this.findings = const [],
  });
  final OrbitData data;
  final Settings settings;
  final int trashCount;
  final List<RestoreModuleSnapshot> modules;
  final String trashFingerprint;
  final List<Finding> findings;

  RestoreSnapshot copyWith({OrbitData? data}) => RestoreSnapshot(
    data ?? this.data,
    settings,
    trashCount,
    modules: modules,
    trashFingerprint: trashFingerprint,
    findings: findings,
  );
}

class RestoreTableChange {
  const RestoreTableChange(this.table, this.before, this.after, this.added, this.removed, this.changed, this.unchanged);
  final String table;
  final int before, after;
  final int? added, removed, changed, unchanged;
}

class RestoreAccountChange {
  const RestoreAccountChange(
    this.id,
    this.name,
    this.beforeCurrency,
    this.afterCurrency,
    this.before,
    this.after,
    this.delta,
  );
  final String id, name;
  final String? beforeCurrency, afterCurrency;
  final int? before, after, delta;
}

class RestoreSettingChange {
  const RestoreSettingChange(this.key, this.before, this.after);
  final String key, before, after;
}

class RestorePreview {
  const RestorePreview({
    required this.baselineFingerprint,
    required this.candidateFingerprint,
    required this.tables,
    required this.accounts,
    required this.settings,
    required this.currentReport,
    required this.incomingReport,
    required this.warnings,
    required this.trashCount,
    required this.identitiesComparable,
    required this.generatedRecurringCount,
    required this.firstDate,
    required this.lastDate,
  });
  final String baselineFingerprint, candidateFingerprint;
  final List<RestoreTableChange> tables;
  final List<RestoreAccountChange> accounts;
  final List<RestoreSettingChange> settings;
  final IntegrityReport currentReport, incomingReport;
  final List<String> warnings;
  final int trashCount;
  final bool identitiesComparable;
  final int generatedRecurringCount;
  final int? firstDate, lastDate;
  bool get canReplace => incomingReport.canReplace;
}

/// Module findings, checked against the INCOMING ledger.
typedef ModuleFindings = List<Finding> Function(RestoreModuleSnapshot module, OrbitData data);
List<Finding> snapshotFindings(RestoreModuleSnapshot module, OrbitData _) => module.findings;

/// Computation only: no file or database access.
abstract final class RestorePreviewService {
  static const _tableNames = [
    'groups',
    'accounts',
    'categories',
    'txs',
    'recurring',
    'currencies',
    'bookmarks',
    'budgets',
    'tags',
    'memos',
  ];

  static RestorePreview compare(
    RestoreSnapshot current,
    RestoreSnapshot incoming,
    Map<String, int> Function(OrbitData) ledgerBalances, {
    required bool identitiesComparable,
    List<String> warnings = const [],
    int generatedRecurringCount = 0,
    ModuleFindings moduleFindings = snapshotFindings,
  }) {
    require(current.trashCount >= 0 && incoming.trashCount >= 0, 'Failed requirement.');
    require(generatedRecurringCount >= 0, 'Failed requirement.');
    final before = _tables(current), after = _tables(incoming);
    final names = ({...before.keys, ...after.keys}.toList()..sort());
    final diffs = [
      for (final name in names)
        () {
          final a = before[name] ?? const <String, String>{}, b = after[name] ?? const <String, String>{};
          final retained = a.keys.where(b.containsKey).toList();
          return RestoreTableChange(
            name,
            a.length,
            b.length,
            identitiesComparable ? b.keys.where((k) => !a.containsKey(k)).length : null,
            identitiesComparable ? a.keys.where((k) => !b.containsKey(k)).length : null,
            identitiesComparable ? retained.where((k) => a[k] != b[k]).length : null,
            identitiesComparable ? retained.where((k) => a[k] == b[k]).length : null,
          );
        }(),
    ];
    final reportBefore = report(current, moduleFindings);
    var reportAfter = report(incoming, moduleFindings);
    final extraWarnings = [...warnings];
    // Do not feed malformed types/accounts/currencies into a helper which may assume valid input.
    Map<String, int>? safe(OrbitData d) {
      try {
        return ledgerBalances(d);
      } catch (_) {
        return null;
      }
    }

    final oldBalances = reportBefore.canReplace ? safe(current.data) : null;
    final newBalances = reportAfter.canReplace ? safe(incoming.data) : null;
    if (oldBalances == null) {
      extraWarnings.add('Current ledger balances are unavailable; review current integrity findings.');
    }
    if (newBalances == null && reportAfter.canReplace) {
      reportAfter = IntegrityReport([
        ...reportAfter.findings,
        const Finding(
          'balance_unavailable',
          Severity.blocking,
          'accounts',
          'Incoming balances could not be calculated safely.',
          1,
          [],
        ),
      ]);
    }
    final oldAccounts = {for (final a in current.data.accounts) a.id: a};
    final newAccounts = {for (final a in incoming.data.accounts) a.id: a};
    final List<RestoreAccountChange> accountDiffs;
    if (identitiesComparable) {
      final ids = {...oldAccounts.keys, ...newAccounts.keys}.toList()..sort();
      accountDiffs = [
        for (final id in ids)
          () {
            final a = oldAccounts[id], b = newAccounts[id];
            final av = a == null ? null : (oldBalances?[id] ?? (oldBalances != null ? 0 : null));
            final bv = b == null ? null : (newBalances?[id] ?? (newBalances != null ? 0 : null));
            int? delta;
            if (a != null && b != null && a.currency == b.currency && av != null && bv != null) {
              try {
                delta = subtractExact(bv, av);
              } catch (_) {
                delta = null;
              }
            }
            return RestoreAccountChange(id, b?.name ?? a!.name, a?.currency, b?.currency, av, bv, delta);
          }(),
      ];
    } else {
      accountDiffs = [
        for (final a in current.data.accounts)
          RestoreAccountChange(
            'before:${a.id}',
            a.name,
            a.currency,
            null,
            oldBalances == null ? null : (oldBalances[a.id] ?? 0),
            null,
            null,
          ),
        for (final a in incoming.data.accounts)
          RestoreAccountChange(
            'after:${a.id}',
            a.name,
            null,
            a.currency,
            null,
            newBalances == null ? null : (newBalances[a.id] ?? 0),
            null,
          ),
      ];
    }
    final oldSettings = portableSettings(current.settings), newSettings = portableSettings(incoming.settings);
    final settingKeys = oldSettings.keys.toList()..sort();
    final dates = incoming.data.txs.map((t) => t.date);
    return RestorePreview(
      baselineFingerprint: fingerprint(current),
      candidateFingerprint: fingerprint(incoming),
      tables: diffs,
      accounts: accountDiffs,
      settings: [
        for (final k in settingKeys)
          if (oldSettings[k] != newSettings[k]) RestoreSettingChange(k, oldSettings[k]!, newSettings[k]!),
      ],
      currentReport: reportBefore,
      incomingReport: reportAfter,
      warnings: extraWarnings,
      trashCount: current.trashCount,
      identitiesComparable: identitiesComparable,
      generatedRecurringCount: generatedRecurringCount,
      firstDate: dates.isEmpty ? null : dates.reduce((x, y) => x < y ? x : y),
      lastDate: dates.isEmpty ? null : dates.reduce((x, y) => x > y ? x : y),
    );
  }

  static IntegrityReport report(RestoreSnapshot snapshot, [ModuleFindings moduleFindings = snapshotFindings]) {
    final d = snapshot.data;
    final withSettings = OrbitData(
      groups: d.groups,
      accounts: d.accounts,
      categories: d.categories,
      txs: d.txs,
      recurring: d.recurring,
      currencies: d.currencies,
      bookmarks: d.bookmarks,
      budgets: d.budgets,
      tags: d.tags,
      memos: d.memos,
      settings: snapshot.settings,
    );
    return IntegrityReport([
      ...snapshot.findings,
      ...DataIntegrity.inspect(withSettings).findings,
      for (final m in snapshot.modules) ...moduleFindings(m, snapshot.data),
    ]);
  }

  /// Stable IDs and fields only. Export timestamps and collection order do not affect identity.
  /// Compare the baseline digest with a fresh digest from the same implementation.
  static String fingerprint(RestoreSnapshot snapshot) {
    require(
      snapshot.trashCount == 0 || !isBlank(snapshot.trashFingerprint),
      'A nonempty recycle bin needs a complete row fingerprint',
    );
    final out = BytesBuilder(copy: false);
    void add(String value) {
      final bytes = utf8.encode(value);
      out.add((ByteData(4)..setInt32(0, bytes.length, Endian.big)).buffer.asUint8List());
      out.add(bytes);
    }

    final tables = _tables(snapshot);
    for (final name in tables.keys.toList()..sort()) {
      final rows = tables[name]!;
      add(name);
      add('${rows.length}');
      for (final id in rows.keys.toList()..sort()) {
        add(id);
        add(rows[id]!);
      }
    }
    final s = portableSettings(snapshot.settings);
    for (final k in s.keys.toList()..sort()) {
      add(k);
      add(s[k]!);
    }
    add('${snapshot.trashCount}');
    add(snapshot.trashFingerprint);
    return _hex(const DartSha256().hashSync(out.toBytes()).bytes);
  }

  /// SHA-256 over length-prefixed id/json/deletedAt of each row by id.
  static String trashFingerprint(List<TrashedTx> trash) {
    if (trash.isEmpty) return '';
    final out = BytesBuilder(copy: false);
    for (final t in sortedStable(trash, (a, b) => a.id.compareTo(b.id))) {
      for (final v in [t.id, t.json, '${t.deletedAt}']) {
        final b = utf8.encode(v);
        out.add((ByteData(4)..setInt32(0, b.length, Endian.big)).buffer.asUint8List());
        out.add(b);
      }
    }
    return _hex(const DartSha256().hashSync(out.toBytes()).bytes);
  }

  static String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Map<String, Map<String, String>> _tables(RestoreSnapshot snapshot) {
    final json = jsonDecode(Backup.toJson(snapshot.data, snapshot.settings, exportedAt: 0)) as Map<String, dynamic>;
    final result = <String, Map<String, String>>{
      for (final name in _tableNames)
        name: {
          for (final row in (json[name] as List).cast<Map<String, dynamic>>())
            row[name == 'currencies' ? 'code' : 'id'] as String: _canonical(row),
        },
    };
    for (final m in snapshot.modules) {
      require(!isBlank(m.name) && !result.containsKey(m.name), 'Duplicate or empty restore module name');
      result[m.name] = {for (final e in m.rows.entries) e.key: _canonical(jsonDecode(e.value))};
    }
    return result;
  }

  /// Keep in sync with the portable settings in Backup/Settings. Picker layout and security policy stay local.
  static Map<String, String> portableSettings(Settings s) => {
    'monthStartDay': '${s.monthStartDay}',
    'monthStartWeekend': s.monthStartWeekend,
    'weekStart': _dayName(s.weekStart),
    'carryOver': '${s.carryOver}',
    'cardDisplay': s.cardDisplay,
    'repeatTiming': s.repeatTiming,
    'autocomplete': '${s.autocomplete}',
    'showDescription': '${s.showDescription}',
    'swipeChangesPeriod': '${s.swipeChangesPeriod}',
    'inputFromAmount': '${s.inputFromAmount}',
    'subcategories': '${s.subcategories}',
    'startInCalendar': '${s.startInCalendar}',
  };

  /// java.time.DayOfWeek.toString(): MONDAY … SUNDAY (ISO 1 … 7).
  static String _dayName(int iso) =>
      const ['MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY', 'SUNDAY'][iso - 1];

  static String _canonical(Object? v) => switch (v) {
    null => 'null',
    Map() =>
      '{${(v.keys.cast<String>().toList()..sort()).map((k) => '${jsonEncode(k)}:${_canonical(v[k])}').join(',')}}',
    List() => '[${v.map(_canonical).join(',')}]',
    String() => jsonEncode(v),
    bool() => '$v',
    num() => v.isFinite ? '$v' : throw ArgumentError('Non-finite number'),
    _ => throw ArgumentError('Unsupported JSON value'),
  };
}
