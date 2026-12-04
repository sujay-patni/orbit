import 'package:drift/drift.dart';

import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart' show ParsedPayment;

/// Read-only counts for Monthly review (F4), PLAN 7.8. Counts and item ids only: never amounts, merchants
/// or message text.
class CapturePeriodSummary {
  const CapturePeriodSummary({required this.toReview, required this.itemIds, required this.couldNotRead});

  /// Items still to review whose payment date is in the period.
  final int toReview;

  /// For a drill-down to `capture` (item route comes later).
  final List<String> itemIds;

  /// Messages received in the period that no parser could read safely.
  final int couldNotRead;
}

/// What Capture's Home card shows (DESIGN-OVERHAUL §3.6). Amounts reach Home as values Home masks.
class CaptureHomeSummary {
  const CaptureHomeSummary({
    required this.open,
    required this.unread,
    required this.savedThisMonth,
    this.lastCaptureAt,
    this.latest = const [],
  });

  /// Items to review and messages Orbit could not read (the attention lines).
  final int open, unread;

  /// Items saved (by review or automatically) since the start of this local month.
  final int savedThisMonth;

  /// When the newest item was captured, epoch milliseconds; null when nothing was captured yet.
  final int? lastCaptureAt;

  /// The newest open items, at most [CaptureReads.homeLatest].
  final List<ParsedPayment> latest;
}

class CaptureReads {
  const CaptureReads(this.db);
  final OrbitDatabase db;

  /// [from] inclusive, [toInclusive] inclusive, epoch milliseconds.
  Future<CapturePeriodSummary> periodSummary(int from, int toInclusive) async {
    final open =
        await (db.select(db.captureItems)
              ..where(
                (t) =>
                    t.state.equals(ItemState.open.code) &
                    t.occurredAt.isBiggerOrEqualValue(from) &
                    t.occurredAt.isSmallerOrEqualValue(toInclusive),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]))
            .map((r) => r.id)
            .get();
    final unread =
        await (db.select(db.captureEvents)..where(
              (e) =>
                  e.parseStatus.isIn(const ['no_match', 'ambiguous']) &
                  e.receivedAt.isBiggerOrEqualValue(from) &
                  e.receivedAt.isSmallerOrEqualValue(toInclusive),
            ))
            .get();
    return CapturePeriodSummary(toReview: open.length, itemIds: open, couldNotRead: unread.length);
  }

  Stream<void> get attentionChanges => db
      .tableUpdates(
        TableUpdateQuery.onAllTables([db.captureRecords, db.captureItems, db.captureEvents]),
      )
      .map((_) {});

  Future<({int open, int unread})?> attentionCounts() => db.transaction(() async {
    final settings = await captureSettings();
    if (!settings.enabled) return null;
    return (open: await openCount(), unread: (await _unreadRows(settings)).length);
  });

  static const homeLatest = 2;

  /// Home's Capture card; null while Capture is off.
  Future<CaptureHomeSummary?> homeSummary({DateTime? now}) => db.transaction(() async {
    final settings = await captureSettings();
    if (!settings.enabled) return null;
    final at = now ?? DateTime.now();
    final monthStart = DateTime(at.year, at.month).millisecondsSinceEpoch;
    final saved = [ItemState.saved.code, ItemState.autoSaved.code];
    final openRows =
        await (db.select(db.captureItems)
              ..where((t) => t.state.equals(ItemState.open.code))
              ..orderBy([(t) => OrderingTerm.desc(t.occurredAt), (t) => OrderingTerm.desc(t.createdAt)]))
            .get();
    final savedRows = await (db.select(
      db.captureItems,
    )..where((t) => t.state.isIn(saved) & t.updatedAt.isBiggerOrEqualValue(monthStart))).get();
    final newest =
        await (db.select(db.captureItems)
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    final latest = <ParsedPayment>[];
    for (final r in openRows) {
      if (latest.length == homeLatest) break;
      try {
        final evidence = CaptureItem.evidenceFromJson(r.proposalJson);
        if (evidence.isEmpty) continue;
        final item = CaptureItem(
          id: r.id,
          paymentKey: r.paymentKey,
          evidence: evidence,
          createdAt: r.createdAt,
          updatedAt: r.updatedAt,
        );
        latest.add(item.payment);
      } on Object {
        // An unreadable proposal is left to the inbox, which reports it; Home shows the next one.
      }
    }
    return CaptureHomeSummary(
      open: openRows.length,
      unread: (await _unreadRows(settings)).length,
      savedThisMonth: savedRows.length,
      lastCaptureAt: newest?.createdAt,
      latest: latest,
    );
  });

  Future<CaptureSettings> captureSettings() async {
    final row = await (db.select(
      db.captureRecords,
    )..where((r) => r.recordKey.equals(CaptureCodec.settingsKey))).getSingleOrNull();
    return row == null ? const CaptureSettings() : CaptureCodec.decode({row.recordKey: row.json}).settings;
  }

  Future<List<CaptureEventRow>> unreadMessages() async {
    final settings = await captureSettings();
    return settings.enabled ? _unreadRows(settings) : const [];
  }

  Future<List<CaptureEventRow>> _unreadRows(CaptureSettings settings) async {
    final cutoff = DateTime.now().subtract(Duration(days: settings.retentionDays)).millisecondsSinceEpoch;
    final query = db.select(db.captureEvents)
      ..where(
        (e) =>
            e.parseStatus.isIn(const ['no_match', 'ambiguous']) &
            e.receivedAt.isBiggerOrEqualValue(cutoff) &
            (e.body.isNotNull() | e.title.isNotNull()),
      )
      ..orderBy([(e) => OrderingTerm.desc(e.receivedAt)]);
    return (await query.get()).where((event) => !CaptureRepository.hiddenByAndroid(event)).toList();
  }

  /// Home "needs attention" line `capture.review`: number of items to review.
  Future<int> openCount() async =>
      (await (db.select(db.captureItems)..where((t) => t.state.equals(ItemState.open.code))).get()).length;
}
