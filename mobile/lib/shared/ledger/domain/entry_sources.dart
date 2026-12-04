import 'dart:convert';

/// Saving contract item 4 (`contracts/saving.md`): where entries came from, so the same capture, bill or agent
/// request is saved once. Pure logic, no database; the store keeps one [SourceRecord] per (kind, externalId) in
/// table `entry_sources` and applies these rules inside its write transaction.
class EntrySource {
  const EntrySource(this.kind, this.externalId, this.revision)
    : assert(kind != '' && externalId != '' && revision >= 1);
  final String kind, externalId;
  final int revision;

  @override
  bool operator ==(Object other) =>
      other is EntrySource && other.kind == kind && other.externalId == externalId && other.revision == revision;
  @override
  int get hashCode => Object.hash(kind, externalId, revision);
  @override
  String toString() => 'EntrySource($kind, $externalId, r$revision)';
}

/// The stored record. [txIds] keeps link order; an empty list means "seen, entries gone" and still blocks a retry.
class SourceRecord {
  const SourceRecord({
    required this.kind,
    required this.externalId,
    required this.revision,
    this.txIds = const [],
    required this.updatedAt,
  });
  final String kind, externalId;
  final int revision;
  final List<String> txIds;
  final int updatedAt;

  SourceRecord copyWith({int? revision, List<String>? txIds, int? updatedAt}) => SourceRecord(
    kind: kind,
    externalId: externalId,
    revision: revision ?? this.revision,
    txIds: txIds ?? this.txIds,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  static String encodeIds(List<String> ids) => jsonEncode(ids);

  /// Throws [FormatException] on anything but a JSON list of non-empty strings (a malformed backup blocks restore).
  static List<String> decodeIds(String json) {
    final value = jsonDecode(json);
    if (value is! List || value.any((v) => v is! String || v.isEmpty)) {
      throw const FormatException(
        'entry_sources.txIds must be a list of entry ids',
      );
    }
    return List<String>.unmodifiable(value.cast<String>());
  }
}

/// What `store.atomic(source: ...)` does before running the block.
sealed class SourceDecision {
  const SourceDecision();
}

/// Never seen: run the block; entries it saves are linked; the record is created.
class SourceNew extends SourceDecision {
  const SourceNew();
}

/// Seen at the same or a higher revision: do not run the block, write nothing, answer `AlreadySaved`.
class SourceAlreadySaved extends SourceDecision {
  const SourceAlreadySaved(this.record);
  final SourceRecord record;
}

/// Seen at a lower revision: run the block with `w.existing` = [previous]; the record moves to the new revision.
class SourceUpdate extends SourceDecision {
  const SourceUpdate(this.previous);
  final SourceRecord previous;
}

abstract final class EntrySources {
  static SourceDecision decide(SourceRecord? existing, EntrySource incoming) {
    if (existing == null) return const SourceNew();
    assert(
      existing.kind == incoming.kind && existing.externalId == incoming.externalId,
    );
    return incoming.revision <= existing.revision ? SourceAlreadySaved(existing) : SourceUpdate(existing);
  }

  /// The record after a block ran: [previous] (null for a new source) plus the ids the block saved or linked,
  /// minus the ids it unlinked. Ids keep first-seen order and appear once.
  static SourceRecord afterBlock(
    SourceRecord? previous,
    EntrySource source, {
    Iterable<String> linked = const [],
    Iterable<String> unlinked = const [],
    required int now,
  }) {
    final removed = unlinked.toSet();
    final ids = <String>{
      ...?previous?.txIds,
      ...linked,
    }.where((id) => !removed.contains(id)).toList();
    return SourceRecord(
      kind: source.kind,
      externalId: source.externalId,
      revision: previous == null || source.revision > previous.revision ? source.revision : previous.revision,
      txIds: List.unmodifiable(ids),
      updatedAt: nextStamp(now, previous?.updatedAt),
    );
  }

  /// Delete for ever / empty bin / 30-day purge: drop the purged ids, keep the record ("seen, gone").
  /// Returns only the records that changed.
  static List<SourceRecord> prune(
    Iterable<SourceRecord> records,
    Set<String> purged, {
    required int now,
  }) => [
    for (final r in records)
      if (r.txIds.any(purged.contains))
        r.copyWith(
          txIds: List.unmodifiable(r.txIds.where((id) => !purged.contains(id))),
          updatedAt: nextStamp(now, r.updatedAt),
        ),
  ];

  /// Backup restore: keep ids present in the restored ledger or its bin; records themselves are always kept.
  static List<SourceRecord> afterRestore(
    Iterable<SourceRecord> records,
    Set<String> known,
  ) => [
    for (final r in records)
      r.txIds.every(known.contains) ? r : r.copyWith(txIds: List.unmodifiable(r.txIds.where(known.contains))),
  ];

  /// `store.sourceEntries`: each linked id with whether it is in the bin. Ids in neither place are left out.
  static List<(String, SourceEntryState)> states(
    SourceRecord record,
    Set<String> active,
    Set<String> inBin,
  ) => [
    for (final id in record.txIds)
      if (active.contains(id)) (id, SourceEntryState.active) else if (inBin.contains(id)) (id, SourceEntryState.inBin),
  ];
}

enum SourceEntryState { active, inBin }

/// Saving contract item 3: a stored `updatedAt` must strictly increase, so two edits in the same millisecond
/// still look different to a "changed since you read it" check.
int nextStamp(int now, int? previous) => previous == null || now > previous ? now : previous + 1;
