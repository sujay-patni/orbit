import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:orbit/core/database/ledger_integrity_upgrade.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/shared_money/shared_money.dart' show SourcesCodec;
import 'package:orbit/shared/ledger/domain/models.dart';

typedef JsonRow = Map<String, dynamic>;

typedef PortableBackup = ({
  OrbitData data,
  Map<String, List<JsonRow>> modules,
  List<Finding> findings,
  List<String> warnings,
});

/// Core portable backup JSON. Module codecs and replacement are separate layers.
abstract final class Backup {
  /// 8 = F2 system categories (restore cutoff below). 9 = F7 capture custom sources and taught formats.
  /// 10 = F4 shared money: With friends, group members and bill splits in `sharedSources`.
  /// 11 = F8 portable settings `digitGrouping` and `modules` (absent while default).
  /// 12 = 0.6 shared accounts and investments rework (shared by F4 and F5; each adds its own fixed threshold).
  /// F4: assignments, `account:<id>` keys and global people in `sharedSources`; pre-release With friends records
  /// are never restored.
  /// Each reader accepts 2 through its own version and refuses newer files.
  static const version = 12;

  /// Fixed threshold, independent of the version later backup writers use.
  static const _systemCategoriesVersion = 8;

  /// Module names a backup may contain: the one list in [PortableModules].
  static Set<String> get moduleNames => PortableModules.names;

  static String toJson(
    OrbitData d,
    Settings settings, {
    Map<String, List<JsonRow>> modules = const {},
    int? exportedAt,
  }) => jsonEncode({
    'app': 'orbit',
    'version': version,
    'exportedAt': exportedAt ?? DateTime.now().millisecondsSinceEpoch,
    'groups': [
      for (final g in d.groups) {'id': g.id, 'name': g.name, 'kind': g.kind, 'sortOrder': g.sortOrder},
    ],
    'accounts': [
      for (final a in d.accounts)
        _omitNulls({
          'id': a.id,
          'name': a.name,
          'groupId': a.groupId,
          'currency': a.currency,
          'hidden': a.hidden,
          'sortOrder': a.sortOrder,
          'note': a.note,
          'statementDay': a.statementDay,
          'paymentDay': a.paymentDay,
          'payFromAccountId': a.payFromAccountId,
          'transferAsExpense': a.transferAsExpense,
          'deleted': a.deleted,
          'includeInTotals': a.includeInTotals,
        }),
    ],
    'categories': [
      for (final c in d.categories)
        _omitNulls({
          'id': c.id,
          'name': c.name,
          'type': c.type,
          'parentId': c.parentId,
          'sortOrder': c.sortOrder,
          'archived': c.archived,
        }),
    ],
    'txs': d.txs.map(txJson).toList(),
    'recurring': [
      for (final r in d.recurring)
        _omitNulls({
          'id': r.id,
          'type': r.type,
          'accountId': r.accountId,
          'toAccountId': r.toAccountId,
          'amount': r.amount,
          'categoryId': r.categoryId,
          'note': r.note,
          'frequency': r.frequency,
          'nextDate': r.nextDate,
          'endDate': r.endDate,
          'active': r.active,
          'currency': r.currency,
          'description': r.description,
          'tags': r.tags,
        }),
    ],
    'currencies': [
      for (final c in d.currencies)
        {
          'code': c.code,
          'name': c.name,
          'symbol': c.symbol,
          'rate': c.rate,
          'main': c.main,
        },
    ],
    'bookmarks': [
      for (final b in d.bookmarks)
        _omitNulls({
          'id': b.id,
          'type': b.type,
          'accountId': b.accountId,
          'toAccountId': b.toAccountId,
          'amount': b.amount,
          'categoryId': b.categoryId,
          'note': b.note,
          'description': b.description,
          'sortOrder': b.sortOrder,
        }),
    ],
    'budgets': [
      for (final b in d.budgets)
        _omitNulls({
          'id': b.id,
          'categoryId': b.categoryId,
          'amount': b.amount,
          'sortOrder': b.sortOrder,
          'periods': b.periods,
        }),
    ],
    'tags': [
      for (final t in d.tags) {'id': t.id, 'name': t.name, 'sortOrder': t.sortOrder},
    ],
    'memos': [
      for (final m in d.memos)
        {
          'id': m.id,
          'date': m.date,
          'title': m.title,
          'text': m.text,
          'color': m.color,
          'pinned': m.pinned,
        },
    ],
    'settings': settingsJson(settings),
    if (modules.isNotEmpty) 'modules': {for (final k in modules.keys.toList()..sort()) k: modules[k]},
  });

  /// Ensure a portable v8 backup is valid even after replaying a pre-v8 journal exactly.
  static OrbitData portableData(OrbitData data) => data.copyWith(
    categories: LedgerIntegrityUpgrade.seedCategories(data.categories.map(OrbitDao.categoryRow).toList())
        .map(OrbitDao.categoryFrom)
        .toList(),
  );

  /// Decode exact rows for internal journal recovery and codec read-back.
  static OrbitData fromJson(String text) {
    final document = _document(text);
    _modules(document);
    return _data(document);
  }

  /// Decode and prepare an incoming portable backup before preview or replacement.
  static PortableBackup forRestore(String text) {
    final document = _document(text);
    final modules = _modules(document);
    var data = _data(document);
    final findings = <Finding>[];
    final warnings = <String>[];
    final legacy = (document['version'] as int) < _systemCategoriesVersion;
    if (legacy) {
      try {
        final categories = LedgerIntegrityUpgrade.seedCategories(data.categories.map(OrbitDao.categoryRow).toList());
        final before = data.txs.map(OrbitDao.txRow).toList();
        final changes = LedgerIntegrityUpgrade.classify(before, ownedIds: LedgerIntegrityUpgrade.ownedIds(modules));
        final after = LedgerIntegrityUpgrade.applyCategories(before, changes);
        LedgerIntegrityUpgrade.verifyBalances(before, after);
        data = data.copyWith(
          categories: categories.map(OrbitDao.categoryFrom).toList(),
          txs: after.map(OrbitDao.txFrom).toList(),
        );
        final openings = changes.values.where(SystemCategories.isOpening).length;
        warnings.add(
          '${changes.length - openings} entries will be labelled Unaccounted and '
          '$openings as Opening balance.',
        );
      } on StateError {
        findings.add(
          const Finding(
            'ledger_upgrade_failed',
            Severity.blocking,
            'txs',
            'The backup ledger could not be upgraded safely.',
            1,
            [],
          ),
        );
      }
    }

    final byId = {for (final row in data.categories) row.id: row};
    final invalid = [
      for (final id in SystemCategories.definitions.keys)
        if (byId[id] == null || !LedgerIntegrityUpgrade.isCanonicalCategory(OrbitDao.categoryRow(byId[id]!))) id,
    ];
    if (invalid.isNotEmpty) {
      findings.add(
        Finding(
          'system_category_invalid',
          Severity.blocking,
          'categories',
          'This backup is missing or has altered Orbit system categories.',
          invalid.length,
          invalid,
        ),
      );
    }
    final uncategorised = data.txs.where((row) => row.type != TxType.transfer && row.categoryId == null).toList();
    if (uncategorised.isNotEmpty) {
      findings.add(
        Finding(
          'uncategorised_entry',
          Severity.warning,
          'txs',
          '${uncategorised.length} entries need a category.',
          uncategorised.length,
          uncategorised.take(5).map((row) => row.id).toList(),
        ),
      );
    }
    return (data: data, modules: modules, findings: findings, warnings: warnings);
  }

  static JsonRow _document(String text) {
    final document = _object(jsonDecode(text));
    require(_string(document['app']) == 'orbit', "This isn't an Orbit backup file.");
    _checkVersion(document);
    return document;
  }

  static OrbitData _data(JsonRow o) {
    final st = _section(o, 'settings');
    return OrbitData(
      groups: _rows(o, 'groups', required: true)
          .map(
            (r) => AccountGroup(
              id: _s(r, 'id'),
              name: _s(r, 'name'),
              kind: _s(r, 'kind'),
              sortOrder: _i(r, 'sortOrder'),
            ),
          )
          .toList(),
      accounts: _rows(o, 'accounts', required: true)
          .map(
            (r) => Account(
              id: _s(r, 'id'),
              name: _s(r, 'name'),
              groupId: _s(r, 'groupId'),
              currency: _s(r, 'currency'),
              hidden: _b(r, 'hidden'),
              sortOrder: _i(r, 'sortOrder'),
              note: _nullableString(r, 'note'),
              statementDay: _nullableInt(r, 'statementDay'),
              paymentDay: _nullableInt(r, 'paymentDay'),
              payFromAccountId: _nullableString(r, 'payFromAccountId'),
              transferAsExpense: _ob(r, 'transferAsExpense'),
              deleted: _ob(r, 'deleted'),
              includeInTotals: _ob(r, 'includeInTotals', !_b(r, 'hidden')),
            ),
          )
          .toList(),
      categories: _rows(o, 'categories', required: true)
          .map(
            (r) => Category(
              id: _s(r, 'id'),
              name: _s(r, 'name'),
              type: _s(r, 'type'),
              parentId: _nullableString(r, 'parentId'),
              sortOrder: _i(r, 'sortOrder'),
              archived: _b(r, 'archived'),
            ),
          )
          .toList(),
      txs: _rows(o, 'txs', required: true).map(txFrom).toList(),
      recurring: _rows(o, 'recurring')
          .map(
            (r) => Recurring(
              id: _s(r, 'id'),
              type: _s(r, 'type'),
              accountId: _s(r, 'accountId'),
              toAccountId: _nullableString(r, 'toAccountId'),
              amount: _l(r, 'amount'),
              categoryId: _nullableString(r, 'categoryId'),
              note: _os(r, 'note'),
              frequency: _s(r, 'frequency'),
              nextDate: _l(r, 'nextDate'),
              endDate: _nullableLong(r, 'endDate'),
              active: _b(r, 'active'),
              currency: _nullableString(r, 'currency'),
              description: _os(r, 'description'),
              tags: _os(r, 'tags'),
            ),
          )
          .toList(),
      currencies: _rows(o, 'currencies', required: true)
          .map(
            (r) => Currency(
              code: _s(r, 'code'),
              name: _s(r, 'name'),
              symbol: _s(r, 'symbol'),
              rate: _d(r, 'rate'),
              main: _b(r, 'main'),
            ),
          )
          .toList(),
      bookmarks: _rows(o, 'bookmarks')
          .map(
            (r) => Bookmark(
              id: _s(r, 'id'),
              type: _s(r, 'type'),
              accountId: _nullableString(r, 'accountId'),
              toAccountId: _nullableString(r, 'toAccountId'),
              amount: _nullableLong(r, 'amount'),
              categoryId: _nullableString(r, 'categoryId'),
              note: _os(r, 'note'),
              description: _os(r, 'description'),
              sortOrder: _i(r, 'sortOrder'),
            ),
          )
          .toList(),
      budgets: _rows(o, 'budgets')
          .map(
            (r) => Budget(
              id: _s(r, 'id'),
              categoryId: _nullableString(r, 'categoryId'),
              amount: _l(r, 'amount'),
              sortOrder: _i(r, 'sortOrder'),
              periods: _os(r, 'periods'),
            ),
          )
          .toList(),
      tags: _rows(o, 'tags')
          .map(
            (r) => Tag(
              id: _s(r, 'id'),
              name: _s(r, 'name'),
              sortOrder: _i(r, 'sortOrder'),
            ),
          )
          .toList(),
      memos: _rows(o, 'memos')
          .map(
            (r) => Memo(
              id: _s(r, 'id'),
              date: _l(r, 'date'),
              title: _os(r, 'title'),
              text: _os(r, 'text'),
              color: _integer(r['color'], 32) ?? Memo.defaultColor,
              pinned: _ob(r, 'pinned'),
            ),
          )
          .toList(),
      settings: st == null ? null : settingsFrom(st),
    );
  }

  static JsonRow txJson(Tx t) => _omitNulls({
    'id': t.id,
    'type': t.type,
    'date': t.date,
    'accountId': t.accountId,
    'toAccountId': t.toAccountId,
    'amount': t.amount,
    'toAmount': t.toAmount,
    'categoryId': t.categoryId,
    'note': t.note,
    'description': t.description,
    'currency': t.currency,
    'originalAmount': t.originalAmount,
    'recurringId': t.recurringId,
    'createdAt': t.createdAt,
    'updatedAt': t.updatedAt,
    'tags': t.tags,
    'splitId': t.splitId,
    'splitPart': t.splitPart,
    'splitTotal': t.splitTotal,
    'feeId': t.feeId,
  });
  static Tx txFrom(JsonRow r) => Tx(
    id: _s(r, 'id'),
    type: _s(r, 'type'),
    date: _l(r, 'date'),
    accountId: _s(r, 'accountId'),
    toAccountId: _nullableString(r, 'toAccountId'),
    amount: _l(r, 'amount'),
    toAmount: _nullableLong(r, 'toAmount'),
    categoryId: _nullableString(r, 'categoryId'),
    note: _os(r, 'note'),
    description: _os(r, 'description'),
    currency: _nullableString(r, 'currency'),
    originalAmount: r.containsKey('originalAmount') ? _d(r, 'originalAmount') : null,
    recurringId: _nullableString(r, 'recurringId'),
    createdAt: _l(r, 'createdAt'),
    updatedAt: _l(r, 'updatedAt'),
    tags: _os(r, 'tags'),
    splitId: _nullableString(r, 'splitId'),
    splitPart: _nullableInt(r, 'splitPart'),
    splitTotal: _nullableInt(r, 'splitTotal'),
    feeId: _nullableString(r, 'feeId'),
  );

  // homeLayout (F7) is absent from toPrefs when empty, so a default-Home backup is byte-identical to 0.4.2's.
  static JsonRow settingsJson(Settings s) => Map<String, dynamic>.from(s.toPrefs())..remove('accountPickerGrouped');
  static Settings settingsFrom(JsonRow r) {
    final day = _integer(r['weekStart'], 32) ?? 1;
    require(day >= 1 && day <= 7, 'Invalid day of week.');
    return Settings(
      monthStartDay: _integer(r['monthStartDay'], 32) ?? 1,
      monthStartWeekend: _os(r, 'monthStartWeekend', Settings.weekendNone),
      weekStart: day,
      carryOver: _ob(r, 'carryOver'),
      cardDisplay: _os(r, 'cardDisplay', Settings.cardAtTime),
      repeatTiming: _os(r, 'repeatTiming', Settings.repeatOnDate),
      autocomplete: _ob(r, 'autocomplete', true),
      showDescription: _ob(r, 'showDescription', true),
      swipeChangesPeriod: _ob(r, 'swipe', true),
      inputFromAmount: _ob(r, 'inputFromAmount'),
      subcategories: _ob(r, 'subcategories', true),
      startInCalendar: _ob(r, 'startInCalendar'),
      // Anything but text means the default layout; malformed text is decoded as default by Home.
      homeLayout: r['homeLayout'] is String ? r['homeLayout'] as String : '',
      // F8 (v11). A value this Orbit does not know reads as the default: grouping automatic, modules derived.
      digitGrouping: Settings.groupingChoices.contains(r['digitGrouping'])
          ? r['digitGrouping'] as String
          : Settings.groupingAuto,
      modules: r['modules'] is String ? r['modules'] as String : '',
    );
  }

  static Map<String, List<JsonRow>> modules(String text) {
    final document = _object(jsonDecode(text));
    _checkVersion(document);
    return _modules(document);
  }

  static Map<String, List<JsonRow>> _modules(JsonRow o) {
    if (!o.containsKey('modules')) return {};
    require(
      o['modules'] is Map<String, dynamic>,
      'The backup modules section is damaged.',
    );
    final m = o['modules'] as JsonRow;
    final modules = {
      for (final name in m.keys)
        name: (() {
          require(
            moduleNames.contains(name),
            'This backup contains an unsupported module ($name). Update Orbit before restoring.',
          );
          return _rows(m, name, required: true);
        })(),
    };
    // Capture custom sources and taught formats exist only from v9; an older file claiming them is damaged.
    if ((o['version'] as int) < _captureSourcesVersion) {
      require(
        !(modules['capture'] ?? const []).any((r) => r['kind'] == 'source' || r['kind'] == 'pattern'),
        "The backup's capture section is damaged.",
      );
    }
    // Group members and bill splits exist only from v10 (F4).
    final shared = modules[SourcesCodec.name] ?? const [];
    if ((o['version'] as int) < _sharedSplitsVersion) {
      require(!shared.any(SourcesCodec.isF4Record), "The backup's shared bills section is damaged.");
    }
    // With friends existed only in pre-release 0.6 builds (v10–v11) and was replaced by shared accounts (v12).
    require(
      !shared.any(SourcesCodec.isFriendsRecord),
      'This backup has "With friends" records from a pre-release Orbit. Shared accounts replaced them, so it '
      'cannot be restored.',
    );
    // Assignments, `account:<id>` keys and people without an app exist only from v12 (F4 shared accounts).
    if ((o['version'] as int) < _sharedAccountsVersion) {
      require(!shared.any(SourcesCodec.isSharedAccountsRecord), "The backup's shared bills section is damaged.");
    }
    // Trades from Unaccounted exist only from v12 (F5 investments rework, sharing F4's v12).
    if ((o['version'] as int) < _unaccountedTradesVersion) {
      require(
        !(modules['investments'] ?? const []).any((r) => r['kind'] == 'trade' && r['origin'] == 'UNACCOUNTED'),
        "The backup's investments section is damaged.",
      );
    }
    return modules;
  }

  /// Fixed threshold for F5 trades whose origin is `UNACCOUNTED` (no money entries).
  static const _unaccountedTradesVersion = 12;

  /// Fixed threshold for F7 capture `source` / `pattern` records.
  static const _captureSourcesVersion = 9;

  /// Fixed threshold for F4 `sharedSources` members and splits.
  static const _sharedSplitsVersion = 10;

  /// Fixed threshold for F4 shared accounts in `sharedSources`: assignments, `account:<id>` keys, global people.
  static const _sharedAccountsVersion = 12;

  static void _checkVersion(JsonRow o) => checkVersion(o);

  /// [supported] is this reader's newest version; tests pass an older one to model an earlier Orbit.
  @visibleForTesting
  static void checkVersion(JsonRow o, {int supported = version}) {
    final v = o['version'];
    require(
      v is int && v >= -2147483648 && v <= 2147483647,
      'This backup has no readable version. It may be damaged.',
    );
    require(
      (v as int) <= supported,
      'This backup was made by a newer version of Orbit. Update Orbit to restore it.',
    );
    require(v >= 2, 'This backup version ($v) is not supported.');
  }

  static List<JsonRow> _rows(JsonRow o, String key, {bool required = false}) {
    if (!o.containsKey(key)) {
      require(!required, 'The backup has no $key section. It may be damaged.');
      return [];
    }
    require(o[key] is List, "The backup's $key section is damaged.");
    return (o[key] as List).map(_object).toList();
  }

  static JsonRow _object(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }
    return value;
  }

  static JsonRow? _section(JsonRow r, String key) => r[key] == null ? null : _object(r[key]);
  static JsonRow _omitNulls(JsonRow row) => row..removeWhere((k, v) => v == null);

  // Android JSONObject getter/coercion behavior; module codecs use their own strict typed readers.
  // Reference: android.googlesource.com/platform/libcore/+/refs/heads/main/json/src/main/java/org/json/JSON.java
  static String? _string(Object? v) => v is String
      ? v
      : v == null
      ? null
      : v is Map || v is List
      ? jsonEncode(v)
      : '$v';
  static String _s(JsonRow r, String key) {
    if (!r.containsKey(key)) {
      throw const FormatException('Missing string field.');
    }
    return r[key] == null ? 'null' : _string(r[key])!;
  }

  static String _os(JsonRow r, String key, [String fallback = '']) => !r.containsKey(key)
      ? fallback
      : r[key] == null
      ? 'null'
      : _string(r[key]) ?? fallback;
  static bool? _boolean(Object? v) => v is bool
      ? v
      : v is String
      ? switch (v.toLowerCase()) {
          'true' => true,
          'false' => false,
          _ => null,
        }
      : null;
  static bool _b(JsonRow r, String key) => _boolean(r[key]) ?? (throw const FormatException('Expected boolean.'));
  static bool _ob(JsonRow r, String key, [bool fallback = false]) => _boolean(r[key]) ?? fallback;
  static double _d(JsonRow r, String key) {
    final v = r[key],
        number = v is num
            ? v.toDouble()
            : v is String
            ? double.tryParse(v.trim())
            : null;
    if (number == null) throw const FormatException('Expected number.');
    return number;
  }

  static int? _integer(Object? v, int bits) {
    if (v is int) return bits == 32 ? v.toSigned(32) : v;
    final d = v is double
        ? v
        : v is String
        ? double.tryParse(v.trim())
        : null;
    if (d == null) return null;
    final min = bits == 32 ? -2147483648 : -9223372036854775807 - 1,
        max = bits == 32 ? 2147483647 : 9223372036854775807;
    if (d.isNaN) return 0;
    if (d <= min.toDouble()) return min;
    if (d >= max.toDouble()) return max;
    return d.truncate();
  }

  static int _i(JsonRow r, String key) => _integer(r[key], 32) ?? (throw const FormatException('Expected integer.'));
  static int _l(JsonRow r, String key) => _integer(r[key], 64) ?? (throw const FormatException('Expected integer.'));
  static String? _nullableString(JsonRow r, String key) => r[key] == null ? null : _s(r, key);
  static int? _nullableInt(JsonRow r, String key) => r[key] == null ? null : _i(r, key);
  static int? _nullableLong(JsonRow r, String key) => r[key] == null ? null : _l(r, key);
}
