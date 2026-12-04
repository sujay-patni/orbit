/// Automatic capture (F1, 0.5): the values that flow through intake → parse → match → propose.
///
/// Nothing here touches the ledger. A parser turns one [CaptureMessage] into a [ParseResult]; it never
/// sees accounts, entries or rules, and it can never save money (PLAN section 3, agreement 2).
library;

/// Where a message came from. Stored as [code] in `capture_events.sourceKind`.
enum CaptureSourceKind {
  notification('notification'),
  sms('sms');

  const CaptureSourceKind(this.code);
  final String code;
  static CaptureSourceKind fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown capture source kind $c'));
}

/// One received message, as the native listener stored it. Text is personal data: it stays on the phone,
/// is cleared by retention (D1) and never goes into a backup.
class CaptureMessage {
  const CaptureMessage({
    required this.sourceKind,
    required this.sourceApp,
    this.sender,
    this.title,
    required this.body,
    required this.receivedAt,
    this.deliveryKey = '',
  });

  final CaptureSourceKind sourceKind;

  /// Android package name for a notification; `sms` for an SMS.
  final String sourceApp;

  /// SMS sender address (for example `VM-HDFCBK`); null for notifications.
  final String? sender;
  final String? title;
  final String body;

  /// Epoch milliseconds when the phone received it.
  final int receivedAt;

  /// Notification key or SMS id; with the text hash it makes a re-delivered message land once.
  final String deliveryKey;

  /// Title and body as one line of text for the parsers.
  String get text {
    final t = title?.trim() ?? '';
    final b = body.trim();
    if (t.isEmpty) return b;
    if (b.isEmpty || b.contains(t)) return b;
    return '$t. $b';
  }
}

enum PaymentDirection {
  /// Money left one of your accounts (or was charged to your card).
  debit('debit'),

  /// Money arrived in one of your accounts (or a card was paid / refunded).
  credit('credit');

  const PaymentDirection(this.code);
  final String code;
  static PaymentDirection fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown direction $c'));
}

/// What a single message says happened. Transfers between your own accounts are found by the matcher
/// (two messages), never by a parser alone.
enum PaymentKind {
  expense('expense'),
  income('income'),
  cardRepayment('card_repayment'),
  walletTopUp('wallet_top_up'),
  refund('refund'),
  reversal('reversal');

  const PaymentKind(this.code);
  final String code;
  static PaymentKind fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown payment kind $c'));
}

enum AccountKind {
  bank('bank'),
  card('card'),
  wallet('wallet'),

  /// A UPI app (GPay, Paytm UPI) that does not say which bank account paid.
  upi('upi');

  const AccountKind(this.code);
  final String code;
  static AccountKind fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown account kind $c'));
}

/// What a message says about the account: issuer + kind + last digits. Mapped to an Orbit account by the
/// person once (PLAN agreement 6); a missing or colliding hint is never guessed.
class AccountHint {
  const AccountHint({required this.issuer, required this.kind, this.last4});
  final String issuer;
  final AccountKind kind;

  /// Last three or four digits shown in the message, if any.
  final String? last4;

  /// Stable text form, used as the mapping key in capture settings and inside payment keys.
  String get code => '$issuer:${kind.code}:${last4 ?? '-'}';

  static AccountHint? tryParse(String? code) {
    if (code == null) return null;
    final p = code.split(':');
    if (p.length != 3) return null;
    try {
      return AccountHint(issuer: p[0], kind: AccountKind.fromCode(p[1]), last4: p[2] == '-' ? null : p[2]);
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is AccountHint && other.code == code;
  @override
  int get hashCode => code.hashCode;
  @override
  String toString() => code;
}

/// The fields a parser could read. Amount is in minor units (paise for INR), always positive; the
/// direction says which way it moved.
class ParsedPayment {
  const ParsedPayment({
    required this.providerId,
    required this.direction,
    required this.kind,
    required this.amount,
    this.currency = 'INR',
    this.account,
    this.counterparty,
    this.reference,
    required this.occurredAt,
    this.reviewOnly = false,
    this.confidence,
    this.explicitFee,
  });

  final String providerId;
  final PaymentDirection direction;
  final PaymentKind kind;
  final int amount;
  final String currency;
  final AccountHint? account;

  /// Merchant, payee, payer or VPA, as written in the message (goes into the entry's note).
  final String? counterparty;

  /// Bank / UPI reference (RRN, UTR, Ref No), if the message has one.
  final String? reference;

  /// Epoch milliseconds; the receive time of the message (payment messages arrive within seconds).
  final int occurredAt;

  /// Read by the cautious generic parser: never eligible for trusted auto-save.
  final bool reviewOnly;

  /// Present on general-reader evidence; legacy and built-in readings leave it unset.
  final int? confidence;

  /// Fee specifically identified in the incoming message, in its currency's minor units.
  final int? explicitFee;

  ParsedPayment copyWith({bool? reviewOnly, String? providerId, int? explicitFee}) => ParsedPayment(
    providerId: providerId ?? this.providerId,
    direction: direction,
    kind: kind,
    amount: amount,
    currency: currency,
    account: account,
    counterparty: counterparty,
    reference: reference,
    occurredAt: occurredAt,
    reviewOnly: reviewOnly ?? this.reviewOnly,
    confidence: confidence,
    explicitFee: explicitFee ?? this.explicitFee,
  );

  Map<String, Object?> toJson() => {
    'provider': providerId,
    'direction': direction.code,
    'kind': kind.code,
    'amount': amount,
    'currency': currency,
    if (account != null) 'account': account!.code,
    if (counterparty != null) 'counterparty': counterparty,
    if (reference != null) 'reference': reference,
    'occurredAt': occurredAt,
    if (reviewOnly) 'reviewOnly': true,
    if (confidence != null) 'confidence': confidence,
    if (explicitFee != null) 'fee': explicitFee,
  };

  static ParsedPayment fromJson(Map<String, Object?> j) => ParsedPayment(
    providerId: j['provider'] as String,
    direction: PaymentDirection.fromCode(j['direction'] as String),
    kind: PaymentKind.fromCode(j['kind'] as String),
    amount: j['amount'] as int,
    currency: j['currency'] as String? ?? 'INR',
    account: AccountHint.tryParse(j['account'] as String?),
    counterparty: j['counterparty'] as String?,
    reference: j['reference'] as String?,
    occurredAt: j['occurredAt'] as int,
    reviewOnly: j['reviewOnly'] as bool? ?? false,
    confidence: j['confidence'] as int?,
    explicitFee: j['fee'] as int?,
  );

  @override
  bool operator ==(Object other) =>
      other is ParsedPayment &&
      other.providerId == providerId &&
      other.direction == direction &&
      other.kind == kind &&
      other.amount == amount &&
      other.currency == currency &&
      other.account == account &&
      other.counterparty == counterparty &&
      other.reference == reference &&
      other.occurredAt == occurredAt &&
      other.reviewOnly == reviewOnly &&
      other.confidence == confidence &&
      other.explicitFee == explicitFee;
  @override
  int get hashCode => Object.hash(
    providerId,
    direction,
    kind,
    amount,
    currency,
    account,
    counterparty,
    reference,
    occurredAt,
    reviewOnly,
    confidence,
    explicitFee,
  );
  @override
  String toString() => 'ParsedPayment(${toJson()})';
}

/// Why a message is recognised as "not a payment". Final: the generic parser never rescues it.
enum NotPaymentReason {
  otp('otp'),
  failed('failed'),
  pending('pending'),
  request('request'),
  balanceOnly('balance_only'),
  billReminder('bill_reminder'),
  promo('promo'),

  /// The person marked an unreadable message "Not a payment".
  markedByYou('marked');

  const NotPaymentReason(this.code);
  final String code;
  static NotPaymentReason fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown reason $c'));
}

/// Stored as [code] in `capture_events.parseStatus`.
sealed class ParseResult {
  const ParseResult();
  String get code;
}

class Parsed extends ParseResult {
  const Parsed(this.payment);
  final ParsedPayment payment;
  @override
  String get code => 'parsed';
  @override
  bool operator ==(Object other) => other is Parsed && other.payment == payment;
  @override
  int get hashCode => payment.hashCode;
  @override
  String toString() => 'Parsed($payment)';
}

class NotAPayment extends ParseResult {
  const NotAPayment(this.reason);
  final NotPaymentReason reason;
  @override
  String get code => 'not_payment';
  @override
  bool operator ==(Object other) => other is NotAPayment && other.reason == reason;
  @override
  int get hashCode => reason.hashCode;
  @override
  String toString() => 'NotAPayment(${reason.code})';
}

/// No parser could read it ("could not read" on the health screen).
class NoMatch extends ParseResult {
  const NoMatch();
  @override
  String get code => 'no_match';
  @override
  bool operator ==(Object other) => other is NoMatch;
  @override
  int get hashCode => 0;
  @override
  String toString() => 'NoMatch';
}

/// Looks like a payment but cannot be read safely; goes to review with [reason], no invented fields.
class Ambiguous extends ParseResult {
  const Ambiguous(this.reason);
  final String reason;
  @override
  String get code => 'ambiguous';
  @override
  bool operator ==(Object other) => other is Ambiguous && other.reason == reason;
  @override
  int get hashCode => reason.hashCode;
  @override
  String toString() => 'Ambiguous($reason)';
}
