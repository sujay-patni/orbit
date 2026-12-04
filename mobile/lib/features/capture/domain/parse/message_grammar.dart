/// Shared reading of Indian bank / card / UPI payment messages. Pure functions over text; every provider
/// parser is built from these plus its own issuer, account kind and phrasing overrides.
///
/// Starting patterns are written from the public shape of such messages and synthetic examples only; the
/// owner's altered examples (decision D2) tune them. A pattern that is not sure returns null rather than
/// guessing (PLAN agreement 6: no invented fields).
library;

import 'package:orbit/features/capture/domain/capture_model.dart';

const _currencyWords = r'(?:Rs\.?|INR|₹|USD|EUR|GBP|AED|SGD)';
final _amount = RegExp('($_currencyWords)\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)', caseSensitive: false);
final _amountAfter = RegExp('\\b([0-9][0-9,]*(?:\\.[0-9]{1,2})?)\\s*(INR|USD|EUR|GBP|AED|SGD)\\b');

/// Words just before an amount that make it a balance, limit or due figure rather than the payment.
final _notThePayment = RegExp(
  r'(bal(ance)?|avl|available|limit|due|outstanding|min(imum)?|total amount|o/s|statement)[\s.:]*(is|of|amt|amount)?[\s.:-]*$',
  caseSensitive: false,
);

final _otp = RegExp(r'\b(otp|one[\s-]?time[\s-]?password|verification code|do not share)\b', caseSensitive: false);
final _failed = RegExp(
  r'\b(failed|declined|unsuccessful|could not be (processed|completed)|was not (successful|completed)|insufficient (funds|balance))\b',
  caseSensitive: false,
);
final _pending = RegExp(
  r'\b(is pending|are pending|pending for|under process|processing|awaiting)\b',
  caseSensitive: false,
);
final _scheduled = RegExp(
  r'\b(will be (debited|charged|deducted)|(?:is |has been )?scheduled (on|for)|pre[ -]?debit (notification|alert))\b',
  caseSensitive: false,
);
final _request = RegExp(
  r'(\bhas requested\b|\brequested (by|from|money|payment|rs|inr|₹)|\bcollect request\b|\bpayment request\b|\brequesting\b)',
  caseSensitive: false,
);
final _billReminder = RegExp(
  r'\b(is due|due (on|by|date)|minimum (amount )?due|total (amount )?due|statement (is )?(generated|ready)|pay (now|by))\b',
  caseSensitive: false,
);
final _balance = RegExp(
  r'\b(avl\.? bal|available bal(ance)?|a/c bal(ance)?|balance (in|of|is))\b',
  caseSensitive: false,
);
final _promo = RegExp(
  r'\b(offer|cashback up to|win|apply now|pre[\s-]?approved|loan|limit increase|upgrade|click|t&c|exclusive|congratulations|voucher)\b',
  caseSensitive: false,
);

final _refund = RegExp(r'\brefund(ed)?\b', caseSensitive: false);
final _reversal = RegExp(r'\brevers(ed|al)\b', caseSensitive: false);
final _debitVerb = RegExp(
  r'\b(debited|spent|paid|sent|withdrawn|deducted|charged|purchase|txn of|transaction of|used (at|for)|payment of .* (made|done)|you paid|transferred)\b',
  caseSensitive: false,
);
final _creditVerb = RegExp(
  r'\b(credited|received|deposited|added|cashback of|you got|has been credited)\b',
  caseSensitive: false,
);

final _cardRepaymentDebit = RegExp(
  r'(towards|to|for)\s+(your\s+)?([A-Za-z]+\s+){0,3}(credit\s*card|card\s*(bill|payment|a/c))',
  caseSensitive: false,
);
final _cardRepaymentCredit = RegExp(
  r'(payment|amount)\s+(of\s+)?\S*\s*[0-9][0-9,.]*\s+(has been\s+|is\s+)?received\s+(towards|on|for|against)\s+(your\s+)?.*card',
  caseSensitive: false,
);
final _cardRepaymentReceivedBefore = RegExp(
  r'\breceived\s+(a\s+)?payment\s+of\s+(INR|Rs\.?|₹)?\s*[0-9][0-9,.]*\s+(for|towards|on|against)\s+(your\s+)?(credit\s+)?card\b',
  caseSensitive: false,
);
final _walletTopUp = RegExp(
  r'(added|loaded|top[\s-]?up)\s+.*\b(wallet|balance)\b|\b(wallet|balance)\b.*\b(top[\s-]?up|loaded|added)\b',
  caseSensitive: false,
);

final _cardDigits = RegExp(
  r'\bcard\b[^0-9]{0,25}?(?:ending|end|no\.?|number|x+|\*+|#)\s*(?:with|in)?\s*[x*#]*\s*(\d{4})\b',
  caseSensitive: false,
);
final _cardShort = RegExp(r'\b(?:card|cc)\s*[x*]+\s*(\d{4})\b', caseSensitive: false);
final _cardBare = RegExp(r'\bcard\s+(\d{4})\b', caseSensitive: false);
final _walletDigits = RegExp(r'\bwallet\s+(?:ending\s+)?[x*#]*\s*(\d{4})\b', caseSensitive: false);
final _accountDigits = RegExp(
  r'\b(?:a/c|ac|acct|account)\s*(?:no\.?|number)?\s*(?:ending(?: with| in)?)?\s*[x*#]*\s*(\d{3,6})\b',
  caseSensitive: false,
);

final _reference = RegExp(
  r'\b(?:upi\s*ref(?:erence)?(?:\s*no)?|ref(?:erence)?(?:\s*(?:no|number|id))?|rrn|utr(?:\s*no)?|txn\s*id|transaction\s*id|imps\s*ref)\b\.?\s*[:#-]?\s*([A-Za-z0-9]{6,})',
  caseSensitive: false,
);
final _upiReference = RegExp(r'\bUPI\s*:\s*(\d{12})\b', caseSensitive: false);

final _vpa = RegExp(r'\b([A-Za-z0-9._-]{2,}@[A-Za-z][A-Za-z0-9]{1,})\b');
final _merchantAt = RegExp(
  r'\b(?:at|@)\s+([A-Za-z0-9][A-Za-z0-9 &._*/-]{1,40}?)(?=\s+(?:on|via|using|ref|txn|upi|avl|for|\.|,|$)|[.,]|$)',
  caseSensitive: false,
);
final _merchantTo = RegExp(
  r'\b(?:to|towards|paid to|sent to|trf to|transfer to)\s+(?!your\b|a/c\b|ac\b|account\b)(?:vpa\s+)?([A-Za-z0-9][A-Za-z0-9 &._@*/-]{1,40}?)(?=\s+(?:on|via|using|ref|txn|upi|avl|from|for|is|was|has)\b|[.,;(]|$)',
  caseSensitive: false,
);
final _merchantFrom = RegExp(
  r'\b(?:from|by)\s+(?!your\b|a/c\b|ac\b|account\b)(?:vpa\s+)?([A-Za-z0-9][A-Za-z0-9 &._@*/-]{1,40}?)(?=\s+(?:on|via|using|ref|txn|upi|avl|to|for|is|was|has)\b|[.,;(]|$)',
  caseSensitive: false,
);
final _info = RegExp(
  r'\binfo[:\s-]+([A-Za-z0-9][A-Za-z0-9 &._@*/-]{1,40}?)(?=[.,;]|\s+(?:avl|ref)|$)',
  caseSensitive: false,
);
final _creditedPayee = RegExp(r';\s*([A-Za-z][A-Za-z0-9 &._*/-]{1,40}?)\s+credited\b', caseSensitive: false);

/// One amount found in the text, in minor units.
class FoundAmount {
  const FoundAmount(this.minor, this.currency, this.start);
  final int minor;
  final String currency;
  final int start;
}

String normalise(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// "1,23,456.70" → 12345670. Null when the text is not a clean amount.
int? toMinor(String digits) {
  final clean = digits.replaceAll(',', '');
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(clean);
  if (m == null) return null;
  final whole = int.tryParse(m.group(1)!);
  if (whole == null) return null;
  final frac = (m.group(2) ?? '').padRight(2, '0');
  return whole * 100 + int.parse(frac);
}

String _currencyCode(String word) {
  final w = word.toUpperCase().replaceAll('.', '');
  if (w == 'RS' || w == 'INR' || w == '₹') return 'INR';
  return w;
}

/// Payment amounts in reading order, skipping balances, limits and amounts due.
List<FoundAmount> paymentAmounts(String text) {
  final found = <FoundAmount>[];
  void consider(int start, String currencyWord, String digits) {
    final before = text.substring(0, start);
    if (_notThePayment.hasMatch(before.length > 30 ? before.substring(before.length - 30) : before)) return;
    final minor = toMinor(digits);
    if (minor == null || minor == 0) return;
    found.add(FoundAmount(minor, _currencyCode(currencyWord), start));
  }

  for (final m in _amount.allMatches(text)) {
    consider(m.start, m.group(1)!, m.group(2)!);
  }
  for (final m in _amountAfter.allMatches(text)) {
    if (found.any((f) => (f.start - m.start).abs() < 3)) continue;
    consider(m.start, m.group(2)!, m.group(1)!);
  }
  found.sort((a, b) => a.start.compareTo(b.start));
  return found;
}

/// Currency-aware amount selection for the general reader. The built-in provider grammar above
/// keeps its existing formats and output.
({List<FoundAmount> amounts, bool unsupported, bool marked}) genericAmounts(
  String text, {
  required String? baseCurrency,
  required Set<String> configuredCurrencies,
}) {
  final currencies = {
    _currencyCode('₹'),
    'USD',
    'EUR',
    'GBP',
    'AED',
    'SGD',
    'AUD',
    'CAD',
    'NZD',
    'HKD',
    'CHF',
    'PKR',
    'LKR',
    'NPR',
    'BDT',
    ...configuredCurrencies,
    ?baseCurrency,
  };
  const unsupportedMinorUnits = {
    'BHD',
    'BIF',
    'CLF',
    'CLP',
    'DJF',
    'GNF',
    'IQD',
    'ISK',
    'JOD',
    'JPY',
    'KMF',
    'KRW',
    'KWD',
    'LYD',
    'OMR',
    'PYG',
    'RWF',
    'TND',
    'UGX',
    'UYI',
    'UYW',
    'VND',
    'VUV',
    'XAF',
    'XOF',
    'XPF',
  };
  final marked = <FoundAmount>[];
  final ranges = <(int, int)>[];
  var unsupported = false;
  void consider(int start, String? marker, String digits) {
    final before = text.substring(start > 35 ? start - 35 : 0, start);
    if (_notThePayment.hasMatch(before)) return;
    final word = marker?.toUpperCase().replaceAll('.', '');
    final currency = switch (word) {
      '₹' => _currencyCode('₹'),
      'RS' => const {'PKR', 'LKR', 'NPR'}.contains(baseCurrency) ? baseCurrency : _currencyCode('₹'),
      r'$' => 'USD',
      '€' => 'EUR',
      '£' => 'GBP',
      null => baseCurrency,
      _ => word,
    };
    if (currency == null) return;
    final minor = toMinor(digits);
    if (minor == null || !currencies.contains(currency) || unsupportedMinorUnits.contains(currency)) {
      unsupported = true;
      return;
    }
    if (minor > 0) marked.add(FoundAmount(minor, currency, start));
  }

  const digits = r'([0-9]+(?:,[0-9]+)*(?:\.[0-9]+)?)';
  final words = [...currencies, ...unsupportedMinorUnits].map(RegExp.escape).join('|');
  final known = '(?:Rs\\.?|$words)';
  final before = RegExp(r'(?<![a-zA-Z0-9])(' + known + r'|[₹$€£])\s*' + digits + r'(?![0-9])', caseSensitive: false);
  final after = RegExp('(?<![0-9.,])$digits\\s*($known|[₹\$€£])(?![a-zA-Z0-9])', caseSensitive: false);
  final unknownPrefix = RegExp('(?<![A-Za-z0-9])([A-Z]{3})\\s+$digits(?![0-9])');
  for (final match in before.allMatches(text)) {
    ranges.add((match.start, match.end));
    consider(match.start, match[1], match[2]!);
  }
  for (final match in after.allMatches(text)) {
    if (ranges.any((range) => match.start < range.$2 && range.$1 < match.end)) continue;
    ranges.add((match.start, match.end));
    consider(match.start, match[2], match[1]!);
  }
  for (final match in unknownPrefix.allMatches(text)) {
    if (ranges.any((range) => match.start < range.$2 && range.$1 < match.end)) continue;
    if (const {'ATM', 'POS', 'UPI', 'TXN', 'REF', 'RRN', 'UTR', 'BAL'}.contains(match[1])) continue;
    consider(match.start, match[1], match[2]!);
  }
  if (marked.isNotEmpty || unsupported) return (amounts: marked, unsupported: unsupported, marked: true);

  final bare = RegExp(
    '(?![0-9])' // Amounts without a currency must be next to a payment verb.
    '\\b(?:debited|credited|spent|paid|sent|withdrawn|charged|received|refunded|deposited|transferred)'
    '(?:\\s+(?:for|of|with))?\\s*[:=-]?\\s*$digits(?![0-9]|[.,][0-9]|[/-][0-9])',
    caseSensitive: false,
  );
  final bareBeforeVerb = RegExp(
    '(?<![A-Za-z0-9.,/-])$digits\\s+'
    '(?:(?:was|has been|successfully)\\s+)?(?:debited|credited|spent|paid|sent|withdrawn|charged|received|refunded)'
    '\\b',
    caseSensitive: false,
  );
  for (final match in [...bare.allMatches(text), ...bareBeforeVerb.allMatches(text)]) {
    consider(match.start, null, match[1]!);
  }
  return (amounts: marked, unsupported: unsupported, marked: false);
}

bool hasConflictingDirections(String text) =>
    !_refund.hasMatch(text) && !_reversal.hasMatch(text) && _debitVerb.hasMatch(text) && _creditVerb.hasMatch(text);

bool hasPromotionLanguage(String text) => _promo.hasMatch(text);

/// Checks that make a message final "not a payment", in order. Null when none applies.
NotPaymentReason? notAPayment(String text, {required bool hasVerb}) {
  if (_otp.hasMatch(text)) return NotPaymentReason.otp;
  if (_failed.hasMatch(text)) return NotPaymentReason.failed;
  if (_request.hasMatch(text)) return NotPaymentReason.request;
  if (_scheduled.hasMatch(text)) return NotPaymentReason.pending;
  if (_pending.hasMatch(text)) return NotPaymentReason.pending;
  if (hasVerb) return null;
  if (_billReminder.hasMatch(text)) return NotPaymentReason.billReminder;
  if (_balance.hasMatch(text)) return NotPaymentReason.balanceOnly;
  if (_promo.hasMatch(text)) return NotPaymentReason.promo;
  return null;
}

/// Direction from the first payment verb in the text, so "debited from your a/c ... credited to X" is a
/// debit. Refund and reversal always mean money came back.
PaymentDirection? direction(String text) {
  if (_refund.hasMatch(text) || _reversal.hasMatch(text)) return PaymentDirection.credit;
  final d = _debitVerb.firstMatch(text);
  final c = _creditVerb.firstMatch(text);
  if (d == null && c == null) return null;
  if (d == null) return PaymentDirection.credit;
  if (c == null) return PaymentDirection.debit;
  return d.start <= c.start ? PaymentDirection.debit : PaymentDirection.credit;
}

bool hasPaymentVerb(String text) =>
    _debitVerb.hasMatch(text) || _creditVerb.hasMatch(text) || _refund.hasMatch(text) || _reversal.hasMatch(text);

PaymentKind kind(String text, PaymentDirection dir) {
  if (_refund.hasMatch(text)) return PaymentKind.refund;
  if (_reversal.hasMatch(text)) return PaymentKind.reversal;
  if (dir == PaymentDirection.debit && _cardRepaymentDebit.hasMatch(text)) return PaymentKind.cardRepayment;
  if (dir == PaymentDirection.credit &&
      (_cardRepaymentCredit.hasMatch(text) || _cardRepaymentReceivedBefore.hasMatch(text))) {
    return PaymentKind.cardRepayment;
  }
  if (dir == PaymentDirection.credit && _walletTopUp.hasMatch(text)) return PaymentKind.walletTopUp;
  return dir == PaymentDirection.debit ? PaymentKind.expense : PaymentKind.income;
}

/// The account the message is about. For a card repayment debited from a bank account, the bank account
/// wins over the card being paid (the card is the other side of the transfer).
AccountHint? accountHint(String text, String issuer, {AccountKind? fixedKind}) {
  final card = _cardDigits.firstMatch(text) ?? _cardShort.firstMatch(text) ?? _cardBare.firstMatch(text);
  final wallet = _walletDigits.firstMatch(text);
  final acct = _accountDigits.firstMatch(text);
  if (fixedKind != null && fixedKind != AccountKind.bank && fixedKind != AccountKind.card) {
    return AccountHint(issuer: issuer, kind: fixedKind, last4: card?.group(1) ?? acct?.group(1));
  }
  String last(String digits) => digits.length > 4 ? digits.substring(digits.length - 4) : digits;
  if (card != null && acct != null) {
    return acct.start < card.start
        ? AccountHint(issuer: issuer, kind: AccountKind.bank, last4: last(acct.group(1)!))
        : AccountHint(issuer: issuer, kind: AccountKind.card, last4: card.group(1));
  }
  if (card != null) return AccountHint(issuer: issuer, kind: AccountKind.card, last4: card.group(1));
  if (acct != null) return AccountHint(issuer: issuer, kind: AccountKind.bank, last4: last(acct.group(1)!));
  if (wallet != null) return AccountHint(issuer: issuer, kind: AccountKind.wallet, last4: wallet.group(1));
  if (fixedKind != null) return AccountHint(issuer: issuer, kind: fixedKind);
  if (RegExp(r'\bwallet\b', caseSensitive: false).hasMatch(text)) {
    return AccountHint(issuer: issuer, kind: AccountKind.wallet);
  }
  if (RegExp(r'\bcard\b', caseSensitive: false).hasMatch(text)) {
    return AccountHint(issuer: issuer, kind: AccountKind.card);
  }
  return null;
}

String? reference(String text) {
  for (final m in _reference.allMatches(text)) {
    final r = m.group(1)!;
    if (RegExp(r'\d').hasMatch(r)) return r;
  }
  return _upiReference.firstMatch(text)?.group(1);
}

String? _clean(String? s) {
  if (s == null) return null;
  var t = s.trim().replaceAll(RegExp(r'[\s.,;:-]+$'), '');
  t = t.replaceAll(RegExp(r'\s+(on|via|using)$', caseSensitive: false), '');
  if (t.length < 2) return null;
  if (RegExp(r'^(your|the|a/c|ac|account|upi|vpa|card|bank|you|rs|inr)$', caseSensitive: false).hasMatch(t)) {
    return null;
  }
  if (RegExp(r'^[x*\d\s]+$', caseSensitive: false).hasMatch(t)) return null;
  return t;
}

/// Merchant / payee for a debit, payer for a credit, as written. A VPA is used when no name is given.
String? counterparty(String text, PaymentDirection dir) {
  final info = _clean(_info.firstMatch(text)?.group(1));
  final at = _clean(_merchantAt.firstMatch(text)?.group(1));
  final to = _clean(_merchantTo.firstMatch(text)?.group(1));
  final from = _clean(_merchantFrom.firstMatch(text)?.group(1));
  final vpa = _vpa.firstMatch(text)?.group(1);
  final named = dir == PaymentDirection.debit
      ? (at ?? to ?? info ?? _clean(_creditedPayee.firstMatch(text)?.group(1)))
      : (from ?? info ?? at);
  if (named != null && vpa != null && vpa.startsWith(named)) return vpa;
  return named ?? vpa;
}
