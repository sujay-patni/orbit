import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/shared_module.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

/// One app and currency in a month (F4 monthly review, F4 PLAN 5.7 F5 row). All amounts are positive minor units.
///
/// "New" and "settled" come from each person's running balance in that app, in date order: the part of a record that
/// moves the balance towards zero is settled, the rest is new. (A Borrow "Lent" and "Paid back" look the same on the
/// account, so the record type alone cannot tell.) Balances are per person per app; nothing is netted across apps.
class SharedMonthLine {
  const SharedMonthLine({
    required this.app,
    required this.currency,
    required this.newToReceive,
    required this.newToPay,
    required this.settledReceived,
    required this.settledPaid,
    required this.openToReceive,
    required this.openToPay,
  });
  final SourceKind app;
  final String currency;

  /// Others started owing you / you started owing others, dated in the month.
  final int newToReceive, newToPay;

  /// What others paid back to you / what you paid back, dated in the month.
  final int settledReceived, settledPaid;

  /// Still open at the end of the month (records dated up to its last day).
  final int openToReceive, openToPay;

  bool get isEmpty =>
      newToReceive == 0 &&
      newToPay == 0 &&
      settledReceived == 0 &&
      settledPaid == 0 &&
      openToReceive == 0 &&
      openToPay == 0;

  @override
  bool operator ==(Object other) =>
      other is SharedMonthLine &&
      other.app == app &&
      other.currency == currency &&
      other.newToReceive == newToReceive &&
      other.newToPay == newToPay &&
      other.settledReceived == settledReceived &&
      other.settledPaid == settledPaid &&
      other.openToReceive == openToReceive &&
      other.openToPay == openToPay;
  @override
  int get hashCode =>
      Object.hash(app, currency, newToReceive, newToPay, settledReceived, settledPaid, openToReceive, openToPay);
  @override
  String toString() =>
      'SharedMonthLine(${app.code} $currency new +$newToReceive/-$newToPay settled +$settledReceived/-$settledPaid open +$openToReceive/-$openToPay)';
}

sealed class SharedMonthState {
  const SharedMonthState();
}

/// [lines]: one per shared account and currency with anything to show, ordered Splitwise, Splitkaro, Borrow, then
/// other shared accounts by key, then currency.
/// [needsReview]: Splitwise changes waiting in the review list now (not dated: a review item is a to-do).
class SharedMonthReady extends SharedMonthState {
  const SharedMonthReady({required this.period, required this.lines, required this.needsReview});
  final Period period;
  final List<SharedMonthLine> lines;
  final int needsReview;
}

/// The shared records could not be read safely. Never shown as 0.
class SharedMonthUnavailable extends SharedMonthState {
  const SharedMonthUnavailable(this.reason);
  final String reason;
}

abstract final class SharedMonthReport {
  static const unavailable = 'Shared amounts need review in People.';

  /// One boundary read of the ledger, F5's records, the old People records and the bin, then [build]. Read-only.
  static Future<SharedMonthState> read(OrbitRuntime runtime, Period period) async {
    try {
      return await runtime.boundary.read(
        () => runtime.db.transaction(() async {
          final ledger = await OrbitDao(runtime.db).snapshot();
          final sources = await SourcesStore(runtime.db).snapshot();
          final legacy = await SharedStore(runtime.db).snapshot();
          final trash = {for (final row in await runtime.db.select(runtime.db.trash).get()) row.id};
          validateSources(sources, ledger, shared: SharedCodec.encode(legacy));
          return build(sources, ledger, period, ignore: {...trash, ...SharedEngine.ownedTxIds(legacy)});
        }),
      );
    } catch (_) {
      return const SharedMonthUnavailable(unavailable);
    }
  }

  /// Pure. [ignore]: entries whose D5 tags do not count (bin, old People records).
  static SharedMonthReady build(SourcesSnapshot s, OrbitData ledger, Period period, {Set<String> ignore = const {}}) {
    final first = period.start.epochDay, last = period.endInclusive.epochDay;
    // Every movement per (app, person, currency): bills by their own date, D5 tags by the entry's date.
    final moves = <(SourceKind, String?, String), List<(int, String, int)>>{};
    void add(SourceKind app, String? person, String currency, int day, String id, int delta) {
      if (delta == 0) return;
      (moves[(app, person, currency)] ??= []).add((day, id, delta));
    }

    for (final b in s.bills) {
      add(b.source, b.counterpartyId, b.currency, b.date, b.id, b.net);
    }
    for (final (app, party, currency, effect, tx) in SourcesEngine.liveTagEntries(s, ledger, ignore: ignore)) {
      add(app, party.id, currency, LocalDate.fromEpochMs(tx.date).epochDay, 'tag:${tx.id}', effect);
    }
    // 0.6 F4: Unaccounted given to a person or group moves their balance from the assignment's date.
    for (final a in s.assignments) {
      add(a.source, a.counterpartyId, a.currency, a.date, 'assign:${a.id}', a.amount);
    }

    final sums = <(SourceKind, String), List<int>>{}; // newIn, newOut, settledIn, settledOut, openIn, openOut
    for (final MapEntry(key: (app, _, currency), value: list) in moves.entries) {
      list.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
      final row = sums[(app, currency)] ??= List.filled(6, 0);
      var balance = 0;
      for (final (day, _, delta) in list) {
        if (day > last) break;
        final towardsZero = balance != 0 && (balance > 0) != (delta > 0);
        final settled = towardsZero ? (delta.abs() < balance.abs() ? delta.abs() : balance.abs()) : 0;
        final fresh = subtractExact(delta.abs(), settled);
        if (day >= first) {
          // Settling a positive balance = they paid you; settling a negative one = you paid.
          if (settled > 0) row[balance > 0 ? 2 : 3] = addExact(row[balance > 0 ? 2 : 3], settled);
          if (fresh > 0) row[delta > 0 ? 0 : 1] = addExact(row[delta > 0 ? 0 : 1], fresh);
        }
        balance = addExact(balance, delta);
      }
      if (balance > 0) row[4] = addExact(row[4], balance);
      if (balance < 0) row[5] = addExact(row[5], -balance);
    }

    final lines =
        [
          for (final MapEntry(key: (app, currency), value: r) in sums.entries)
            SharedMonthLine(
              app: app,
              currency: currency,
              newToReceive: r[0],
              newToPay: r[1],
              settledReceived: r[2],
              settledPaid: r[3],
              openToReceive: r[4],
              openToPay: r[5],
            ),
        ].where((l) => !l.isEmpty).toList()..sort((a, b) {
          final x = _order(a.app), y = _order(b.app);
          return x != y ? x.compareTo(y) : a.currency.compareTo(b.currency);
        });
    return SharedMonthReady(
      period: period,
      lines: List.unmodifiable(lines),
      needsReview: s.reviews.where((r) => r.state == ReviewState.open).length,
    );
  }

  static String _order(SourceKind k) {
    final i = SourceKind.defaults.indexOf(k);
    return i >= 0 ? '$i' : '9${k.code}';
  }
}
