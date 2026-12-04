import 'dart:convert';

import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';

/// A saved search preset. No cascading references: removed metadata is kept.
class SavedSearch {
  const SavedSearch({
    required this.id,
    required this.name,
    required this.queryJson,
    required this.createdAt,
    required this.updatedAt,
  });
  final String id, name, queryJson;
  final int createdAt, updatedAt;
  @override
  bool operator ==(Object other) =>
      other is SavedSearch &&
      other.id == id &&
      other.name == name &&
      other.queryJson == queryJson &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;
  @override
  int get hashCode => Object.hash(id, name, queryJson, createdAt, updatedAt);
}

sealed class DecodedSearch {
  const DecodedSearch();
}

class SupportedSearch extends DecodedSearch {
  const SupportedSearch(this.query);
  final TransactionQuery query;
}

/// A future format version: kept, but never run as an empty query.
class UnsupportedSearch extends DecodedSearch {
  const UnsupportedSearch(this.version, this.raw);
  final int version;
  final String raw;
}

/// Strict known-version decoding. Throws FormatException on bad input.
abstract final class SavedSearchCodec {
  static const version = 1;

  static String encode(TransactionQuery q) => jsonEncode({
    'formatVersion': version,
    'text': q.text,
    'selectionMode': q.selectionMode.code,
    'accounts': _sorted(q.accounts),
    'categories': _sorted(q.categories),
    'tags': _sorted(q.tags),
    'types': _sorted(q.types),
    'start': q.start?.toString(),
    'end': q.end?.toString(),
    'amount': q.amount == null
        ? null
        : {'currency': q.amount!.currency, 'minimum': q.amount!.minimum, 'maximum': q.amount!.maximum},
  });

  static DecodedSearch decode(String raw) {
    final o = _object(jsonDecode(raw));
    final v = _exactLong(o, 'formatVersion');
    _check(v >= 1 && v <= 0x7fffffff, 'Invalid formatVersion.');
    if (v > version) return UnsupportedSearch(v, raw);
    final amount = _nullable(o, 'amount');
    AmountRange? range;
    if (amount != null) {
      _check(amount is Map<String, dynamic>, 'Invalid amount range.');
      final a = amount as Map<String, dynamic>;
      final currency = _string(a, 'currency');
      _check(!isBlank(currency), 'Failed requirement.');
      range = AmountRange(
        currency: currency,
        minimum: _optionalLong(a, 'minimum'),
        maximum: _optionalLong(a, 'maximum'),
      );
    }
    final q = TransactionQuery(
      text: _string(o, 'text'),
      selectionMode: SelectionMode.fromCode(_string(o, 'selectionMode')),
      accounts: _ids(o, 'accounts'),
      categories: _ids(o, 'categories'),
      tags: _ids(o, 'tags'),
      types: _ids(o, 'types'),
      start: _date(o, 'start'),
      end: _date(o, 'end'),
      amount: range,
    );
    _check(q.types.every(const {'income', 'expense', 'transfer'}.contains), 'Unknown transaction type.');
    _check(q.start == null || q.end == null || q.start!.compareTo(q.end!) <= 0, 'Invalid date range.');
    if (range != null) {
      _check(range.minimum != null || range.maximum != null, 'Empty amount range.');
      _check(
        range.minimum == null || range.maximum == null || range.minimum! <= range.maximum!,
        'Invalid amount range.',
      );
    }
    return SupportedSearch(q);
  }

  static Map<String, Object?> toJson(SavedSearch s) {
    validateRecord(s);
    return {'id': s.id, 'name': s.name, 'queryJson': s.queryJson, 'createdAt': s.createdAt, 'updatedAt': s.updatedAt};
  }

  static SavedSearch fromJson(Map<String, dynamic> o) {
    final s = SavedSearch(
      id: _string(o, 'id'),
      name: _string(o, 'name'),
      queryJson: _string(o, 'queryJson'),
      createdAt: _exactLong(o, 'createdAt'),
      updatedAt: _exactLong(o, 'updatedAt'),
    );
    validateRecord(s);
    return s;
  }

  static void validateRecord(SavedSearch s) {
    _check(!isBlank(s.id), 'Missing saved search ID.');
    _check(QueryInput.name(s.name) == s.name, 'Invalid saved search name.');
    decode(s.queryJson);
  }

  static List<String> _sorted(Set<String> v) => v.toList()..sort();
  static void _check(bool ok, String message) {
    if (!ok) throw FormatException(message);
  }

  static Map<String, dynamic> _object(Object? v) =>
      v is Map<String, dynamic> ? v : throw const FormatException('A JSONObject text must begin with {');
  static Object? _get(Map<String, dynamic> o, String key) =>
      o.containsKey(key) ? o[key] : throw FormatException('JSONObject["$key"] not found.');
  static String _string(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    return v is String ? v : throw FormatException('Invalid $key.');
  }

  static Object? _nullable(Map<String, dynamic> o, String key) => _get(o, key);
  static LocalDate? _date(Map<String, dynamic> o, String key) {
    final v = _nullable(o, key);
    if (v == null) return null;
    _check(v is String, 'Failed requirement.');
    return LocalDate.parse(v as String);
  }

  /// org.json integer (Integer/Long), never a Double/Float.
  static int _exactLong(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    return v is int ? v : throw FormatException('Invalid integer $key.');
  }

  static int? _optionalLong(Map<String, dynamic> o, String key) =>
      _nullable(o, key) == null ? null : _exactLong(o, key);

  static Set<String> _ids(Map<String, dynamic> o, String key) {
    final a = _get(o, key);
    if (a is! List) throw FormatException('JSONObject["$key"] is not a JSONArray.');
    final list = [
      for (final v in a) v is String && !isBlank(v) ? v : throw FormatException('Invalid $key ID.'),
    ];
    _check(list.toSet().length == list.length, 'Duplicate $key ID.');
    return list.toSet();
  }
}

/// Saved searches as a restore module. Capture and replace run with the
/// boundary held and inside the restore transaction, so presets move atomically with the ledger.
class SavedSearchModule implements RestoreModuleRegistration {
  SavedSearchModule(this.db);
  final OrbitDatabase db;
  static const moduleName = 'savedSearches';

  @override
  String get name => moduleName;

  Future<List<SavedSearch>> all() async => [
    for (final r in await db.select(db.savedSearches).get())
      SavedSearch(id: r.id, name: r.name, queryJson: r.queryJson, createdAt: r.createdAt, updatedAt: r.updatedAt),
  ];

  @override
  Future<RestoreModuleSnapshot> capture() async => RestoreModuleSnapshot(moduleName, rows(await all()));

  /// Rows were validated when the candidate was read; check again so a bad journal can never half-apply.
  @override
  Future<void> replace(Map<String, String> rows) async {
    final searches = decodeRows(rows);
    await db.delete(db.savedSearches).go();
    for (final s in searches) {
      await db
          .into(db.savedSearches)
          .insertOnConflictUpdate(
            SavedSearchRow(
              id: s.id,
              name: s.name,
              queryJson: s.queryJson,
              createdAt: s.createdAt,
              updatedAt: s.updatedAt,
            ),
          );
    }
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => module.findings;

  /// Rows for a backup file's `modules` section.
  @override
  Future<Map<String, List<Map<String, Object?>>>> backupRows() async => {
    moduleName: [for (final s in await all()) SavedSearchCodec.toJson(s)],
  };

  static Map<String, String> rows(List<SavedSearch> searches) => {
    for (final s in searches) s.id: jsonEncode(SavedSearchCodec.toJson(s)),
  };

  /// A malformed section becomes a BLOCKING finding, so the whole restore is refused instead of
  /// dropping or defaulting presets.
  static RestoreModuleSnapshot snapshotFromBackup(List<Map<String, dynamic>> records) {
    try {
      final searches = records.map(SavedSearchCodec.fromJson).toList();
      if (searches.map((s) => s.id).toSet().length != searches.length) {
        throw const FormatException('Two saved searches have the same ID.');
      }
      final r = rows(searches);
      decodeRows(r);
      return RestoreModuleSnapshot(moduleName, r);
    } catch (e) {
      return RestoreModuleSnapshot(
        moduleName,
        const {},
        findings: [
          Finding(
            'saved_search_invalid',
            Severity.blocking,
            moduleName,
            'The backup\'s saved searches are damaged: ${e is FormatException ? e.message : 'unreadable record'}',
            1,
            const [],
          ),
        ],
      );
    }
  }

  /// Strict: duplicate IDs or case-insensitive names, or a row whose key differs from its ID, are rejected.
  static List<SavedSearch> decodeRows(Map<String, String> rows) {
    final searches = [
      for (final e in rows.entries)
        () {
          final s = SavedSearchCodec.fromJson(SavedSearchCodec._object(jsonDecode(e.value)));
          if (s.id != e.key) throw const FormatException('Saved search ID mismatch.');
          return s;
        }(),
    ];
    if (searches.map((s) => s.name.trim().toLowerCase()).toSet().length != searches.length) {
      throw const FormatException('Two saved searches have the same name.');
    }
    return searches;
  }
}
