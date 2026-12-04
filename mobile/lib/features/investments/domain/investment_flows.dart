import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/ipo.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Plan SIP and IPO changes against current data. The repository writes the planned changes.
abstract final class InvestmentFlows {
  static int _dayStart(LocalDate date) => date.startOfDayEpochMs;

  // ---------------- SIP ----------------

  static Plan planSaveSip(InvestmentSnapshot s, OrbitData data, SipSchedule p) {
    final existing = s.sips.where((x) => x.id == p.id).firstOrNull;
    // Recorded and skipped instalments stay as they are; changes apply going forward.
    final kept = existing != null ? p.copyWith(skipped: existing.skipped) : p;
    final next = s.copyWith(sips: [...s.sips.where((x) => x.id != p.id), kept]);
    final issues = InvestmentLedger.validate(next, data);
    return issues.isEmpty ? PlanOk(next, null) : PlanFailed(issues.first);
  }

  /// Every due, unrecorded instalment of every active SIP up to [today], as unconfirmed amount-only purchases.
  static Plan? planDueSips(InvestmentSnapshot s, OrbitData data, LocalDate today, String Function() newId, int now) {
    var snap = s;
    var ledger = data;
    final txs = <Tx>[];
    for (final p in s.sips.where((x) => x.active)) {
      final recorded = {for (final t in snap.trades.where((t) => t.sipScheduleId == p.id)) ?t.sipDate, ...p.skipped};
      final schedule = SipPlan(
        id: p.id,
        start: LocalDate.parse(p.start),
        frequency: p.frequency,
        amountPaise: p.amountPaise,
        end: p.end == null ? null : LocalDate.parse(p.end!),
        active: p.active,
      );
      for (final o in Sip.due(schedule, {for (final d in recorded) Sip.key(p.id, LocalDate.parse(d))}, today)) {
        final d = TradeDraft(
          instrumentId: p.instrumentId,
          side: TradeSide.buy,
          at: _dayStart(o.date),
          amountPaise: o.amountPaise,
          origin: TradeOrigin.sip,
          sipScheduleId: p.id,
          sipDate: o.date.toString(),
          confirmed: false,
        );
        switch (InvestmentLedger.planTrade(snap, ledger, d, newId, now)) {
          case final PlanOk r:
            snap = r.snapshot;
            ledger = ledger.copyWith(txs: [...ledger.txs, ...r.upsertTxs]);
            txs.addAll(r.upsertTxs);
          case final PlanFailed r:
            return PlanFailed('SIP ${p.id} on ${o.date}: ${r.reason}');
        }
      }
    }
    if (txs.isEmpty) return null;
    return PlanOk(snap, null, upsertTxs: txs);
  }

  /// Confirm an instalment, optionally with the actual date, amount and charges. A changed instalment is
  /// replaced in place (same trade, same SIP date), so it is never recorded twice.
  static Plan planConfirmSip(
    InvestmentSnapshot s,
    OrbitData data,
    String tradeId,
    int? actualAt,
    int? actualPaise,
    int chargesPaise,
    String Function() newId,
    int now,
  ) {
    final t = s.trades.where((x) => x.id == tradeId && !x.trashed && x.sipScheduleId != null).firstOrNull;
    if (t == null) return const PlanFailed('Instalment not found');
    final unchanged =
        (actualAt == null || actualAt == t.at) &&
        (actualPaise == null || actualPaise == t.grossPaise) &&
        chargesPaise == t.chargesPaise;
    if (unchanged) {
      final next = s.copyWith(trades: [for (final x in s.trades) x.id == tradeId ? x.copyWith(confirmed: true) : x]);
      final issues = InvestmentLedger.validate(next, data);
      return issues.isEmpty ? PlanOk(next, t.copyWith(confirmed: true)) : PlanFailed(issues.first);
    }
    return _replace(
      s,
      data,
      t,
      TradeDraft(
        instrumentId: t.instrumentId,
        side: TradeSide.buy,
        at: actualAt ?? t.at,
        amountPaise: actualPaise ?? t.grossPaise,
        charges: ChargesAmount(chargesPaise),
        cashAccountId: t.cashAccountId,
        origin: TradeOrigin.sip,
        tradeId: t.id,
        sipScheduleId: t.sipScheduleId,
        sipDate: t.sipDate,
        confirmed: true,
      ),
      newId,
      now,
    );
  }

  /// A failed or skipped instalment: its entries are removed and the date is remembered so it is never recreated.
  static Plan planReverseSip(InvestmentSnapshot s, OrbitData data, String tradeId) {
    final t = s.trades.where((x) => x.id == tradeId && !x.trashed && x.sipScheduleId != null).firstOrNull;
    if (t == null) return const PlanFailed('Instalment not found');
    final legs = {for (final l in t.legs) l.txId};
    final next = s.copyWith(
      trades: s.trades.where((x) => x.id != tradeId).toList(),
      sips: [
        for (final p in s.sips)
          p.id == t.sipScheduleId ? p.copyWith(skipped: ({...p.skipped, t.sipDate!}.toList()..sort())) : p,
      ],
    );
    final issues = InvestmentLedger.validate(
      next,
      data.copyWith(txs: data.txs.where((x) => !legs.contains(x.id)).toList()),
    );
    if (issues.isNotEmpty) return const PlanFailed("Can't mark failed: a later redemption depends on it");
    return PlanOk(next, t, deleteTxIds: legs.toList());
  }

  /// Moves a recorded trade's money to another wallet/bank. Entry ids, notes, categories and tags are kept.
  static Plan planChangeCashAccount(InvestmentSnapshot s, OrbitData data, String tradeId, String accountId, int now) {
    final t = s.trades.where((x) => x.id == tradeId).firstOrNull;
    if (t == null) return const PlanFailed('This trade no longer exists');
    if (t.trashed) return const PlanFailed('Restore the trade first');
    if (t.cashAccountId == accountId) return const PlanFailed('Already uses this account');
    if (t.origin == TradeOrigin.ipo) return const PlanFailed('An IPO allotment is paid from the IPO account');
    if (t.legs.any((l) => l.role == PostingRole.contribution)) {
      return const PlanFailed('This entry has no paying account');
    }
    if (t.legs.any((l) => l.allocatedPaise != null) ||
        InvestmentLedger.sharingGroup(s, t.id, trashed: false).length > 1) {
      return const PlanFailed('Shares an entry with other trades; delete and re-record it instead');
    }
    final old = t.cashAccountId;
    final ids = {for (final l in t.legs) l.txId};
    final moved = [
      for (final x in data.txs.where((x) => ids.contains(x.id) && (x.accountId == old || x.toAccountId == old)))
        x.copyWith(
          accountId: x.accountId == old ? accountId : x.accountId,
          toAccountId: x.toAccountId == old ? accountId : x.toAccountId,
          updatedAt: now,
        ),
    ];
    if (moved.isEmpty) return const PlanFailed('No entry of this trade uses the old account');
    final trade = t.copyWith(cashAccountId: accountId);
    final next = s.copyWith(trades: [for (final x in s.trades) x.id == t.id ? trade : x]);
    final movedIds = {for (final m in moved) m.id};
    final issues = InvestmentLedger.validate(
      next,
      data.copyWith(txs: [...data.txs.where((x) => !movedIds.contains(x.id)), ...moved]),
    );
    return issues.isEmpty ? PlanOk(next, trade, upsertTxs: moved) : PlanFailed(issues.first);
  }

  static Plan _replace(
    InvestmentSnapshot s,
    OrbitData data,
    Trade old,
    TradeDraft d,
    String Function() newId,
    int now,
  ) {
    final legs = {for (final l in old.legs) l.txId};
    final without = s.copyWith(trades: s.trades.where((x) => x.id != old.id).toList());
    final r = InvestmentLedger.planTrade(
      without,
      data.copyWith(txs: data.txs.where((x) => !legs.contains(x.id)).toList()),
      d,
      newId,
      now,
    );
    return r is PlanOk ? r.copyWith(deleteTxIds: legs.toList()) : r;
  }

  // ---------------- IPO ----------------

  static int _nextSeq(IpoApplication? a, int at) {
    final same = a?.events.where((e) => e.at == at).map((e) => e.seq) ?? const <int>[];
    return (same.isEmpty ? -1 : same.reduce((x, y) => x > y ? x : y)) + 1;
  }

  static String? _ipoAccount(InvestmentSnapshot s, String instrumentId) {
    final i = s.instruments.where((x) => x.id == instrumentId).firstOrNull;
    if (i == null) return null;
    return s.platforms.where((p) => p.id == i.platformId).firstOrNull?.ipoAccountId;
  }

  static Tx _transfer(String id, String from, String to, int paise, int at, String note, int now) => Tx(
    id: id,
    type: TxType.transfer,
    date: at,
    accountId: from,
    toAccountId: to,
    amount: paise,
    note: note,
    createdAt: now,
    updatedAt: now,
  );

  /// Apply: the blocked money moves from [fundingAccountId] into the platform's IPO account.
  static Plan planIpoApply(
    InvestmentSnapshot s,
    OrbitData data,
    String instrumentId,
    String fundingAccountId,
    int blockedPaise,
    int at,
    String Function() newId,
    int now,
  ) {
    if (blockedPaise <= 0) return const PlanFailed('Enter the amount blocked');
    final ipo = _ipoAccount(s, instrumentId);
    if (ipo == null) return const PlanFailed('Choose an IPO account for this platform in setup');
    final name = s.instruments.firstWhere((x) => x.id == instrumentId).name;
    final tx = _transfer(newId(), fundingAccountId, ipo, blockedPaise, at, '$name | IPO applied', now);
    final app = IpoApplication(
      id: newId(),
      instrumentId: instrumentId,
      fundingAccountId: fundingAccountId,
      events: [IpoEvent(id: newId(), kind: IpoEventKind.apply, at: at, seq: 0, amountPaise: blockedPaise, txId: tx.id)],
    );
    return _checked(s.copyWith(ipos: [...s.ipos, app]), data, [tx], null);
  }

  /// Allotment: shares bought with blocked money, funded from the IPO account.
  static Plan planIpoAllot(
    InvestmentSnapshot s,
    OrbitData data,
    String ipoId,
    int at,
    ExactDecimal quantity,
    ExactDecimal price,
    String Function() newId,
    int now,
  ) {
    final a = s.ipos.where((x) => x.id == ipoId && !x.closed).firstOrNull;
    if (a == null) return const PlanFailed('Open IPO not found');
    final ipo = _ipoAccount(s, a.instrumentId);
    if (ipo == null) return const PlanFailed('Choose an IPO account for this platform in setup');
    final eventId = newId();
    final d = TradeDraft(
      instrumentId: a.instrumentId,
      side: TradeSide.buy,
      at: at,
      quantity: quantity,
      price: price,
      cashAccountId: ipo,
      origin: TradeOrigin.ipo,
      ipoId: a.id,
    );
    final r = InvestmentLedger.planTrade(
      s,
      data,
      d,
      newId,
      now,
      link: (snap, trade) {
        return snap.copyWith(
          ipos: [
            for (final x in snap.ipos)
              x.id != a.id
                  ? x
                  : x.copyWith(
                      events: [
                        ...x.events,
                        IpoEvent(
                          id: eventId,
                          kind: IpoEventKind.allot,
                          at: at,
                          seq: _nextSeq(x, at),
                          amountPaise: trade.grossPaise,
                          tradeId: trade.id,
                        ),
                      ],
                    ),
          ],
        );
      },
    );
    if (r is PlanFailed && r.reason.contains('more than the money still blocked')) {
      return const PlanFailed('Allotment is more than the money still blocked');
    }
    return r;
  }

  /// Refund: money comes back from the IPO account to where it was blocked from.
  static Plan planIpoRefund(
    InvestmentSnapshot s,
    OrbitData data,
    String ipoId,
    int at,
    int paise,
    String Function() newId,
    int now,
  ) {
    if (paise <= 0) return const PlanFailed('Enter the refund');
    final a = s.ipos.where((x) => x.id == ipoId && !x.closed).firstOrNull;
    if (a == null) return const PlanFailed('Open IPO not found');
    final ipo = _ipoAccount(s, a.instrumentId);
    if (ipo == null) return const PlanFailed('Choose an IPO account for this platform in setup');
    final name = s.instruments.firstWhere((x) => x.id == a.instrumentId).name;
    final tx = _transfer(newId(), ipo, a.fundingAccountId, paise, at, '$name | IPO refund', now);
    final updated = a.copyWith(
      events: [
        ...a.events,
        IpoEvent(id: newId(), kind: IpoEventKind.refund, at: at, seq: _nextSeq(a, at), amountPaise: paise, txId: tx.id),
      ],
    );
    return _checked(s.copyWith(ipos: [for (final x in s.ipos) x.id == ipoId ? updated : x]), data, [tx], null);
  }

  /// Close only when nothing is outstanding.
  static Plan planIpoClose(InvestmentSnapshot s, OrbitData data, String ipoId) {
    final a = s.ipos.where((x) => x.id == ipoId && !x.closed).firstOrNull;
    if (a == null) return const PlanFailed('Open IPO not found');
    final closed = a.copyWith(closed: true);
    final r = _checked(s.copyWith(ipos: [for (final x in s.ipos) x.id == ipoId ? closed : x]), data, const [], null);
    return r is PlanFailed ? const PlanFailed('Money is still outstanding. Record the allotment or refund first.') : r;
  }

  /// Blocked, allotted, refunded, adjusted and outstanding amounts, and shares still kept in the IPO account.
  static IpoState? ipoState(InvestmentSnapshot s, IpoApplication a) {
    final trades = {for (final t in s.trades) t.id: t};
    ExactDecimal q(String? v) => v == null ? ExactDecimal.one : ExactDecimal.parse(v);
    final events = <IpoStep>[
      for (final e in a.events)
        switch (e.kind) {
          IpoEventKind.apply => IpoApply(e.at, e.seq, e.amountPaise),
          IpoEventKind.refund => IpoRefund(e.at, e.seq, e.amountPaise),
          IpoEventKind.allot =>
            e.tradeId == null
                ? IpoAllotHeld(e.at, e.seq, q(e.quantity), e.amountPaise)
                : IpoAllot(e.at, e.seq, q(trades[e.tradeId]?.quantity), e.amountPaise),
          IpoEventKind.sell => IpoSell(e.at, e.seq, q(e.quantity), e.amountPaise),
          IpoEventKind.adjust => IpoAdjust(e.at, e.seq, e.amountPaise),
        },
    ];
    final r = Ipo.replay(events);
    return r is IpoReplayOk ? r.state : null;
  }

  static Plan _checked(InvestmentSnapshot next, OrbitData data, List<Tx> txs, Trade? marker) {
    final issues = InvestmentLedger.validate(next, data.copyWith(txs: [...data.txs, ...txs]));
    return issues.isEmpty ? PlanOk(next, marker, upsertTxs: txs) : PlanFailed(issues.first);
  }
}
