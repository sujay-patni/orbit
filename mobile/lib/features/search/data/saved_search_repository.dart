import 'package:drift/drift.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart' show SavedSearchRow;
import 'package:orbit/features/search/data/saved_search.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';
import 'package:uuid/uuid.dart';

/// Presets share the runtime restore boundary and the existing portable saved_searches table.
/// Loading or changing a preset never writes ledger transactions.
class SavedSearchRepository {
  SavedSearchRepository(
    this.runtime, {
    int Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _newId = newId ?? (() => const Uuid().v4());
  static final _instances = Expando<SavedSearchRepository>();
  static SavedSearchRepository of(OrbitRuntime runtime) => _instances[runtime] ??= SavedSearchRepository(runtime);

  final OrbitRuntime runtime;
  final int Function() _clock;
  final String Function() _newId;
  Stream<List<SavedSearch>> get searches => _query().watch().map((rows) => [for (final r in rows) _record(r.data)]);

  // Match SQLite NOCASE ordering, including deterministic ID ties.
  Selectable<QueryRow> _query() => runtime.db.customSelect(
    'SELECT * FROM saved_searches ORDER BY name COLLATE NOCASE, id',
    readsFrom: {runtime.db.savedSearches},
  );
  static SavedSearch _record(Map<String, Object?> row) => SavedSearch(
    id: row['id'] as String,
    name: row['name'] as String,
    queryJson: row['queryJson'] as String,
    createdAt: row['createdAt'] as int,
    updatedAt: row['updatedAt'] as int,
  );
  Future<List<SavedSearch>> _all() async => [
    for (final r in await _query().get()) _record(r.data),
  ];
  Future<List<SavedSearch>> all() => runtime.boundary.read(_all);

  void _checkGeneration(int generation) {
    if (runtime.startup.value is! StartupReady || runtime.datasetGeneration.value != generation) {
      throw StateError(
        'Transactions changed. Reopen saved searches to continue.',
      );
    }
  }

  static String _name(String name) => QueryInput.name(name) ?? (throw ArgumentError('Use a name of 1–80 characters.'));
  static SavedSearch? _conflict(
    List<SavedSearch> rows,
    String name,
    String? currentId,
  ) => rows
      .where(
        (s) => s.id != currentId && s.name.trim().toLowerCase() == name.toLowerCase(),
      )
      .firstOrNull;
  Future<void> _put(SavedSearch s) async {
    await runtime.db
        .into(runtime.db.savedSearches)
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

  Future<void> _remove(String id) async {
    await (runtime.db.delete(
      runtime.db.savedSearches,
    )..where((s) => s.id.equals(id))).go();
  }

  Future<SavedSearch> save(
    String name,
    TransactionQuery query, {
    String? currentId,
    String? replaceId,
    int? generation,
  }) {
    final clean = _name(name), json = SavedSearchCodec.encode(query);
    SavedSearchCodec.decode(json);
    final expected = generation ?? runtime.datasetGeneration.value;
    return runtime.boundary.mutate(() async {
      _checkGeneration(expected);
      return runtime.db.transaction(() async {
        final existing = await _all();
        final conflict = _conflict(existing, clean, currentId);
        if (conflict != null && conflict.id != replaceId) {
          throw StateError('A search with this name already exists.');
        }
        final original = existing.where((s) => s.id == currentId).firstOrNull;
        if (currentId != null && original == null) {
          throw StateError('Saved search no longer exists.');
        }
        final now = _clock();
        final id = original?.id ?? conflict?.id ?? _newId();
        final saved = SavedSearch(
          id: id,
          name: clean,
          queryJson: json,
          createdAt: original?.createdAt ?? conflict?.createdAt ?? now,
          updatedAt: now,
        );
        if (conflict != null && conflict.id != id) await _remove(conflict.id);
        await _put(saved);
        return saved;
      });
    });
  }

  Future<void> rename(
    String id,
    String name, {
    String? replaceId,
    int? generation,
  }) {
    final clean = _name(name), expected = generation ?? runtime.datasetGeneration.value;
    return runtime.boundary.mutate(() async {
      _checkGeneration(expected);
      await runtime.db.transaction(() async {
        final rows = await _all();
        final original = rows.where((s) => s.id == id).firstOrNull;
        if (original == null) {
          throw StateError('Saved search no longer exists.');
        }
        final conflict = _conflict(rows, clean, id);
        if (conflict != null && conflict.id != replaceId) {
          throw StateError('A search with this name already exists.');
        }
        if (conflict != null) await _remove(conflict.id);
        await _put(
          SavedSearch(
            id: original.id,
            name: clean,
            queryJson: original.queryJson,
            createdAt: original.createdAt,
            updatedAt: _clock(),
          ),
        );
      });
    });
  }

  Future<void> delete(String id, {int? generation}) {
    final expected = generation ?? runtime.datasetGeneration.value;
    return runtime.boundary.mutate(() async {
      _checkGeneration(expected);
      await runtime.db.transaction(() => _remove(id));
    });
  }
}
