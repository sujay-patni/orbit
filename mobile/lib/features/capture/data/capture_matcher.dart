/// Matching (PLAN 8.4 step 3). Pure: parsed messages + current items + ledger rows in, a decision out.
///
/// Starting values (tuned against the synthetic set, not copied from another app):
/// - same payment key again → the same item, nothing new;
/// - same reference + direction + amount from another source → merged as extra evidence (identity keys stay
///   issuer-qualified, ruling 23; the item simply carries both keys);
/// - same mapped account + amount + direction within 10 minutes from a different source, exactly one
///   candidate → merged; two messages from the same source are two payments, never merged;
/// - typed entry on the same account, amount and direction within ±1 day (±3 for cards) → candidate only;
/// - debit + credit between two of your accounts: same reference → transfer pair; amount and time only →
///   possible transfer. Never automatic.
library;

import 'dart:convert';

import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/capture/data/payment_key.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const kMatchTolerancePaise = 200;
const mergeWindowMs = 10 * 60 * 1000;
const _dayMs = 24 * 60 * 60 * 1000;

/// Review state kept by capture. "Saved" is never stored here: it is read from the saving contract.
enum ItemState {
  open('new'),
  dismissed('dismissed'),
  ignored('ignored'),

  /// Saved as an entry through the editor prefill (`store.atomic` with source `capture`).
  saved('saved'),

  /// Saved by a trusted rule without review (phase C, D3). Shown under "Saved automatically" with Undo.
  autoSaved('auto_saved');

  const ItemState(this.code);
  final String code;
  static ItemState fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown item state $c'));
}

/// One message's contribution to an item.
class Evidence {
  const Evidence({required this.eventId, required this.sourceKind, required this.paymentKey, required this.payment});
  final String eventId;
  final CaptureSourceKind sourceKind;
  final String paymentKey;
  final ParsedPayment payment;

  /// Two messages from the same source are two payments (PLAN 8.4).
  String get source => '${sourceKind.code}:${payment.providerId}';

  Map<String, Object?> toJson() => {
    'event': eventId,
    'kind': sourceKind.code,
    'key': paymentKey,
    'payment': payment.toJson(),
  };
  static Evidence fromJson(Map<String, Object?> j) => Evidence(
    eventId: j['event'] as String,
    sourceKind: CaptureSourceKind.fromCode(j['kind'] as String),
    paymentKey: j['key'] as String,
    payment: ParsedPayment.fromJson((j['payment'] as Map).cast<String, Object?>()),
  );
}

/// Why an item needs a look. Shown in the inbox; any warning keeps an item out of batch approve and
/// trusted auto-save.
enum MatchWarning {
  noAccount('no_account'),
  accountMissing('account_missing'),
  reviewOnly('review_only'),
  foreignCurrency('foreign_currency'),
  typedCandidate('typed_candidate'),
  possibleDuplicate('possible_duplicate'),
  possibleTransfer('possible_transfer'),
  transferPair('transfer_pair'),

  /// D6: a refund or reversal whose purchase was not found (or more than one could be it): review.
  refundUnmatched('refund_unmatched');

  const MatchWarning(this.code);
  final String code;
  static MatchWarning fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown warning $c'));
}

/// Recomputed whenever messages are processed, the inbox opens or the dataset generation changes.
class MatchInfo {
  const MatchInfo({
    this.accountId,
    this.typedCandidates = const [],
    this.typedDeltas = const {},
    this.duplicateOf,
    this.transferWith,
    this.possibleTransferWith,
    this.refundOf,
    this.warnings = const {},
  });
  final String? accountId;

  /// D6: the purchase entry a refund or reversal belongs to; the refund takes its category and tags.
  final String? refundOf;
  final List<String> typedCandidates;
  final Map<String, int> typedDeltas;
  final String? duplicateOf;
  final String? transferWith;
  final String? possibleTransferWith;
  final Set<MatchWarning> warnings;

  static const none = MatchInfo();

  Map<String, Object?> toJson() => {
    if (accountId != null) 'account': accountId,
    if (typedCandidates.isNotEmpty) 'typed': typedCandidates,
    if (typedDeltas.isNotEmpty) 'typedDeltas': typedDeltas,
    if (duplicateOf != null) 'duplicateOf': duplicateOf,
    if (transferWith != null) 'transfer': transferWith,
    if (possibleTransferWith != null) 'possibleTransfer': possibleTransferWith,
    if (refundOf != null) 'refundOf': refundOf,
    if (warnings.isNotEmpty) 'warnings': [for (final w in warnings) w.code]..sort(),
  };
  static MatchInfo fromJson(Map<String, Object?> j) => MatchInfo(
    accountId: j['account'] as String?,
    typedCandidates: [...((j['typed'] as List?) ?? const []).cast<String>()],
    typedDeltas: ((j['typedDeltas'] as Map?) ?? const {}).cast<String, int>(),
    duplicateOf: j['duplicateOf'] as String?,
    transferWith: j['transfer'] as String?,
    possibleTransferWith: j['possibleTransfer'] as String?,
    refundOf: j['refundOf'] as String?,
    warnings: {for (final w in ((j['warnings'] as List?) ?? const []).cast<String>()) MatchWarning.fromCode(w)},
  );

  @override
  bool operator ==(Object other) => other is MatchInfo && jsonEncode(other.toJson()) == jsonEncode(toJson());
  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
  @override
  String toString() => 'MatchInfo(${toJson()})';
}

/// One real-world payment, with every message that described it.
class CaptureItem {
  const CaptureItem({
    required this.id,
    required this.paymentKey,
    this.state = ItemState.open,
    required this.evidence,
    this.match = MatchInfo.none,
    required this.createdAt,
    required this.updatedAt,
    this.revision = 1,
  });
  final String id;

  /// The first message's key; the item's identity in `capture_items`.
  final String paymentKey;
  final ItemState state;
  final List<Evidence> evidence;
  final MatchInfo match;
  final int createdAt, updatedAt, revision;

  /// The best reading: a provider reading with an account hint wins over a review-only or app reading.
  ParsedPayment get payment {
    int score(Evidence e) =>
        (e.payment.reviewOnly
            ? 0
            : e.payment.confidence == null
            ? 8
            : 4) +
        (e.payment.account?.last4 != null ? 2 : 0) +
        (e.payment.account != null ? 1 : 0);
    var best = evidence.first;
    for (final e in evidence.skip(1)) {
      if (score(e) > score(best)) best = e;
    }
    return best.payment;
  }

  int get occurredAt => evidence.map((e) => e.payment.occurredAt).reduce((a, b) => a < b ? a : b);
  Set<String> get keys => {paymentKey, for (final e in evidence) e.paymentKey};
  Set<String> get sources => {for (final e in evidence) e.source};

  CaptureItem copyWith({ItemState? state, List<Evidence>? evidence, MatchInfo? match, int? updatedAt, int? revision}) =>
      CaptureItem(
        id: id,
        paymentKey: paymentKey,
        state: state ?? this.state,
        evidence: evidence ?? this.evidence,
        match: match ?? this.match,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        revision: revision ?? this.revision,
      );

  String get proposalJson => jsonEncode({
    'version': 1,
    'evidence': [for (final e in evidence) e.toJson()],
  });
  String get matchJson => jsonEncode(match.toJson());

  static List<Evidence> evidenceFromJson(String json) {
    final o = jsonDecode(json) as Map<String, Object?>;
    if (o['version'] != 1) throw const FormatException('Unsupported capture proposal.');
    return [for (final e in (o['evidence'] as List)) Evidence.fromJson((e as Map).cast<String, Object?>())];
  }
}

sealed class MatchDecision {
  const MatchDecision();
}

/// The same payment key is already known: attach the message to that item, create nothing.
class SameItem extends MatchDecision {
  const SameItem(this.itemId, this.paymentKey);
  final String itemId, paymentKey;
}

/// Another source described a payment already in an item.
class MergeInto extends MatchDecision {
  const MergeInto(this.itemId, this.paymentKey, this.reason);
  final String itemId, paymentKey, reason;
}

class NewItem extends MatchDecision {
  const NewItem(this.paymentKey, {this.duplicateOf});
  final String paymentKey;
  final String? duplicateOf;
}

/// Which Orbit account a hint means, from the person's own mapping only.
class AccountResolver {
  AccountResolver(CaptureConfig config, List<Account> accounts)
    : _mappings = config.mappings,
      _accounts = {for (final a in accounts) a.id: a};
  final Map<String, AccountMapping> _mappings;
  final Map<String, Account> _accounts;

  /// (account id, warning). A hint without a mapping, or one mapped to a deleted account, is never guessed.
  (String?, MatchWarning?) resolve(AccountHint? hint) {
    if (hint == null) return (null, MatchWarning.noAccount);
    final m = _mappings[hint.code];
    if (m == null) return (null, MatchWarning.noAccount);
    final a = _accounts[m.accountId];
    if (a == null || a.deleted) return (null, MatchWarning.accountMissing);
    return (a.id, null);
  }

  Account? account(String? id) => id == null ? null : _accounts[id];
}

/// Fee evidence applies only when it explains the entire debit/credit difference.
int? explicitTransferFee(ParsedPayment first, ParsedPayment second) {
  final debit = first.direction == PaymentDirection.debit ? first : second;
  final credit = first.direction == PaymentDirection.credit ? first : second;
  final fee = debit.explicitFee ?? credit.explicitFee;
  if (first.direction == second.direction ||
      first.currency != second.currency ||
      fee == null ||
      fee <= 0 ||
      (debit.explicitFee != null && credit.explicitFee != null && debit.explicitFee != credit.explicitFee)) {
    return null;
  }
  return debit.amount - credit.amount == fee ? fee : null;
}

abstract final class CaptureMatcher {
  /// Decides where one newly parsed message goes. [items] are the items it may belong to (recent and open
  /// ones; the repository loads those within a day of the message plus any sharing its reference).
  static MatchDecision decide(Evidence incoming, List<CaptureItem> items, AccountResolver accounts) {
    final p = incoming.payment;
    final ordinal = p.reference != null ? 1 : _ordinal(incoming, items);
    final primaryKey = paymentKey(p, ordinal: ordinal);
    // Reference-only keys predate tolerance. Give a conflicting amount or currency its own
    // identity while preserving existing exact keys and recognising redelivery after a manual merge.
    final variantKey = '$primaryKey|variant|${p.currency}|${p.amount}';
    var key = primaryKey;
    for (final item in items) {
      if (item.keys.contains(variantKey)) return SameItem(item.id, variantKey);
      if (!item.keys.contains(primaryKey)) continue;
      if (item.evidence.any(
        (e) => e.paymentKey == primaryKey && e.payment.amount == p.amount && e.payment.currency == p.currency,
      )) {
        return SameItem(item.id, primaryKey);
      }
      key = variantKey;
    }

    final candidates = items.where((item) => !item.sources.contains(incoming.source)).toList();
    final sameRef = candidates.where((item) => _sameReference(p, item, 0)).toList();
    if (sameRef.length == 1) return MergeInto(sameRef.single.id, key, 'same_reference');

    final sameAccount = candidates.where((item) => _sameAccountAndTime(p, item, accounts)).toList();
    final exact = sameAccount.where((item) => item.payment.amount == p.amount).toList();
    if (exact.length == 1) return MergeInto(exact.single.id, key, 'same_account_amount_time');

    final approximate = candidates.where((item) => isPossibleDuplicate(p, item, accounts)).toList()
      ..sort((a, b) {
        final amount = (a.payment.amount - p.amount).abs().compareTo((b.payment.amount - p.amount).abs());
        if (amount != 0) return amount;
        final date = (a.occurredAt - p.occurredAt).abs().compareTo((b.occurredAt - p.occurredAt).abs());
        return date != 0 ? date : a.id.compareTo(b.id);
      });
    return NewItem(key, duplicateOf: approximate.firstOrNull?.id);
  }

  static bool _sameReference(ParsedPayment p, CaptureItem item, int tolerance) {
    final ref = p.reference?.toUpperCase();
    return ref != null &&
        item.evidence.any((e) {
          final q = e.payment;
          return q.reference?.toUpperCase() == ref &&
              q.direction == p.direction &&
              q.currency == p.currency &&
              (q.amount - p.amount).abs() <= tolerance;
        });
  }

  static bool _sameAccountAndTime(ParsedPayment p, CaptureItem item, AccountResolver accounts) {
    final q = item.payment;
    if (q.direction != p.direction || q.currency != p.currency) return false;
    if ((item.occurredAt - p.occurredAt).abs() > mergeWindowMs) return false;
    if (q.reference != null && p.reference != null && q.reference!.toUpperCase() != p.reference!.toUpperCase()) {
      return false;
    }
    final account = accounts.resolve(p.account).$1;
    return account != null && account == accounts.resolve(q.account).$1;
  }

  static bool isPossibleDuplicate(ParsedPayment p, CaptureItem item, AccountResolver accounts) {
    if (item.state == ItemState.dismissed || item.state == ItemState.ignored) return false;
    final delta = (item.payment.amount - p.amount).abs();
    return delta > 0 &&
        delta <= kMatchTolerancePaise &&
        (_sameReference(p, item, kMatchTolerancePaise) || _sameAccountAndTime(p, item, accounts));
  }

  /// The second identical payment from the same source in the same minute is ordinal 2 (PLAN 8.5).
  static int _ordinal(Evidence incoming, List<CaptureItem> items) {
    final base = fingerprintBase(incoming.payment);
    var n = 0;
    for (final item in items) {
      for (final e in item.evidence) {
        if (e.source == incoming.source && e.payment.reference == null && fingerprintBase(e.payment) == base) n++;
      }
    }
    return n + 1;
  }

  /// Account, typed-entry candidates, transfer pairing and warnings for one item.
  /// [capturedTxIds]: entries already linked to a `capture` source. They are never typed-entry candidates, so the
  /// second of two identical captured payments (different reference) is not held back by the first one's entry.
  /// Entries you typed (no capture source) still match.
  static MatchInfo assess(
    CaptureItem item,
    List<CaptureItem> others,
    List<Tx> txs,
    AccountResolver accounts, {
    Set<String> capturedTxIds = const {},
  }) {
    final p = item.payment;
    final (accountId, accountWarning) = accounts.resolve(p.account);
    final warnings = <MatchWarning>{?accountWarning};
    if (item.evidence.every((e) => e.payment.reviewOnly)) warnings.add(MatchWarning.reviewOnly);
    final account = accounts.account(accountId);
    if (account != null && account.currency != p.currency) warnings.add(MatchWarning.foreignCurrency);

    final typed = <(Tx, int, bool)>[];
    for (final t in txs) {
      if (t.isOpeningBalance || capturedTxIds.contains(t.id)) continue;
      final delta = _typedDelta(p, t, account, accounts);
      if (delta == null || delta > kMatchTolerancePaise) continue;
      final merchant = _merchantOverlap(p.counterparty, t.note);
      if (delta > 0) {
        if (merchant == false) continue;
        final exactClaim = others.any(
          (other) =>
              other.id != item.id &&
              other.state == ItemState.open &&
              _typedDelta(other.payment, t, accounts.account(accounts.resolve(other.payment.account).$1), accounts) ==
                  0,
        );
        if (exactClaim) continue;
      }
      typed.add((t, delta, merchant ?? false));
    }
    typed.sort((a, b) {
      final amount = a.$2.compareTo(b.$2);
      if (amount != 0) return amount;
      final date = (a.$1.date - p.occurredAt).abs().compareTo((b.$1.date - p.occurredAt).abs());
      if (date != 0) return date;
      if (a.$3 != b.$3) return a.$3 ? -1 : 1;
      return a.$1.id.compareTo(b.$1.id);
    });
    final duplicateOf = item.match.duplicateOf;
    if (duplicateOf != null) warnings.add(MatchWarning.possibleDuplicate);
    if (typed.isNotEmpty) warnings.add(MatchWarning.typedCandidate);

    String? pair, possible;
    if (accountId != null) {
      final opposite = others.where((o) {
        if (o.id == item.id || o.state != ItemState.open || o.match.duplicateOf != null) return false;
        final q = o.payment;
        if (q.direction == p.direction ||
            ((q.amount - p.amount).abs() > kMatchTolerancePaise && explicitTransferFee(p, q) == null) ||
            q.currency != p.currency) {
          return false;
        }
        final other = accounts.resolve(q.account).$1;
        return other != null && other != accountId;
      }).toList();
      final ref = p.reference?.toUpperCase();
      final byRef = ref == null
          ? const <CaptureItem>[]
          : opposite.where((o) => o.evidence.any((e) => e.payment.reference?.toUpperCase() == ref)).toList();
      final exactRef = byRef.where((o) => o.payment.amount == p.amount).toList();
      if (exactRef.length == 1) {
        pair = exactRef.single.id;
        warnings.add(MatchWarning.transferPair);
      } else {
        final near = opposite.where((o) => (o.occurredAt - p.occurredAt).abs() <= mergeWindowMs).toList();
        final reviewed = byRef.length == 1 ? byRef : near;
        if (reviewed.length == 1) {
          possible = reviewed.single.id;
          warnings.add(MatchWarning.possibleTransfer);
        }
      }
    }
    String? refundOf;
    if (p.kind == PaymentKind.refund || p.kind == PaymentKind.reversal) {
      refundOf = accountId == null || account?.currency != p.currency ? null : refundPurchase(p, accountId, txs);
      if (accountId != null && refundOf == null) warnings.add(MatchWarning.refundUnmatched);
    }
    return MatchInfo(
      accountId: accountId,
      typedCandidates: [for (final (tx, _, _) in typed) tx.id],
      typedDeltas: {
        for (final (tx, delta, _) in typed)
          if (delta > 0) tx.id: delta,
      },
      duplicateOf: duplicateOf,
      transferWith: pair,
      possibleTransferWith: possible,
      refundOf: refundOf,
      warnings: warnings,
    );
  }

  /// Match only a unique scheduled occurrence, with no competing evidence.
  static String? recurringCandidate(
    CaptureItem item,
    List<CaptureItem> open,
    List<Tx> txs,
    AccountResolver accounts, {
    required Set<String> capturedTxIds,
  }) {
    final payment = item.payment;
    final type = _paymentType(payment);
    if (item.state != ItemState.open ||
        payment.reviewOnly ||
        payment.providerId == 'generic' ||
        payment.providerId == 'taught' ||
        type == null) {
      return null;
    }
    final match = assess(item, open, txs, accounts, capturedTxIds: capturedTxIds);
    if (match.duplicateOf != null || match.transferWith != null || match.possibleTransferWith != null) return null;
    final account = accounts.account(match.accountId);
    final candidate = txs.where((tx) => _exactOnDay(payment, tx, account, accounts)).singleOrNull;
    if (candidate == null ||
        candidate.recurringId == null ||
        capturedTxIds.contains(candidate.id) ||
        candidate.type != type ||
        _merchantOverlap(payment.counterparty, candidate.note) == false) {
      return null;
    }
    final competing = open.any(
      (other) =>
          other.id != item.id &&
          other.state == ItemState.open &&
          other.match.duplicateOf == null &&
          _exactOnDay(other.payment, candidate, accounts.account(accounts.resolve(other.payment.account).$1), accounts),
    );
    return competing ? null : candidate.id;
  }

  /// Keep a same-day capture out of trusted auto-save while its repeat is due or already posted.
  static bool hasRecurringOccurrence(ParsedPayment payment, Iterable<Tx> txs, AccountResolver accounts) {
    final type = _paymentType(payment);
    if (type == null) return false;
    final account = accounts.account(accounts.resolve(payment.account).$1);
    return txs.any(
      (tx) => tx.recurringId != null && tx.type == type && _exactOnDay(payment, tx, account, accounts),
    );
  }

  static String? _paymentType(ParsedPayment payment) => switch ((payment.kind, payment.direction)) {
    (PaymentKind.expense, PaymentDirection.debit) => TxType.expense,
    (PaymentKind.income, PaymentDirection.credit) => TxType.income,
    _ => null,
  };

  static bool _exactOnDay(ParsedPayment payment, Tx tx, Account? account, AccountResolver accounts) =>
      !tx.isOpeningBalance &&
      LocalDate.fromEpochMs(tx.date) == LocalDate.fromEpochMs(payment.occurredAt) &&
      _amountDelta(payment, tx, account, accounts) == 0;

  static int? _typedDelta(ParsedPayment payment, Tx tx, Account? account, AccountResolver accounts) {
    if (account == null || account.currency != payment.currency) return null;
    final dateWindow = account.isCard ? 3 * _dayMs : _dayMs;
    if ((tx.date - payment.occurredAt).abs() > dateWindow) return null;
    return _amountDelta(payment, tx, account, accounts);
  }

  static int? _amountDelta(ParsedPayment payment, Tx tx, Account? account, AccountResolver accounts) {
    if (account == null || account.currency != payment.currency) return null;
    final int? amount;
    if (payment.direction == PaymentDirection.debit) {
      amount = tx.accountId == account.id && (tx.type == TxType.expense || tx.type == TxType.transfer)
          ? tx.amount
          : null;
    } else if (tx.type == TxType.transfer && tx.toAccountId == account.id) {
      amount = tx.toAmount ?? (accounts.account(tx.accountId)?.currency == account.currency ? tx.amount : null);
    } else if (tx.accountId == account.id && tx.type == TxType.income) {
      amount = tx.amount;
    } else {
      amount = tx.accountId == account.id && tx.type == TxType.expense ? -tx.amount : null;
    }
    return amount == null || amount <= 0 ? null : (amount - payment.amount).abs();
  }

  static bool? _merchantOverlap(String? merchant, String note) {
    if (merchant == null || merchant.trim().isEmpty || note.trim().isEmpty) return null;
    final words = RegExp(r'[\p{L}\p{N}]{3,}', unicode: true);
    final merchantWords = words.allMatches(merchant.toLowerCase()).map((m) => m[0]).toSet();
    return words.allMatches(note.toLowerCase()).any((word) => merchantWords.contains(word[0]));
  }

  /// How far back a refund looks for its purchase.
  static const refundWindowMs = 90 * _dayMs;

  /// D6: the purchase [p] (a refund or reversal) gives money back for: an expense on the same account, up to
  /// [refundWindowMs] before it, at least the refunded amount, whose note contains the merchant. An exact
  /// amount wins over larger ones (a partial refund). Null unless exactly one entry fits: then it is reviewed.
  static String? refundPurchase(ParsedPayment p, String accountId, List<Tx> txs) {
    final merchant = _norm(p.counterparty ?? '');
    if (merchant.length < 3) return null;
    final fits = [
      for (final t in txs)
        if (!t.isOpeningBalance &&
            t.type == TxType.expense &&
            t.accountId == accountId &&
            t.amount >= p.amount &&
            t.date <= p.occurredAt &&
            p.occurredAt - t.date <= refundWindowMs &&
            _norm(t.note).contains(merchant))
          t,
    ];
    final exact = [
      for (final t in fits)
        if (t.amount == p.amount) t,
    ];
    final near = fits.where((t) => t.amount - p.amount <= kMatchTolerancePaise).toList();
    final pick = exact.isNotEmpty ? exact : (near.isNotEmpty ? near : fits);
    return pick.length == 1 ? pick.single.id : null;
  }

  static String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
