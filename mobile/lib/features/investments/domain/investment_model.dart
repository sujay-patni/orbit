/// Investment records. Money moves through ordinary ledger
/// entries (Tx); these records say which entries form one trade and what was traded. Lots are always
/// derived by replaying trades. Enum codes match their persisted JSON values.
library;

import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/sip.dart';

/// OTHER: an amount-only holding with no shares or fund account, such as a provident fund (PF).
enum AssetKind {
  stock('STOCK'),
  mf('MF'),
  other('OTHER');

  const AssetKind(this.code);
  final String code;
}

/// UNITS: quantity and price known, FIFO lots. AMOUNT: MF held by cost only (units unknown).
enum HoldingMode {
  units('UNITS'),
  amount('AMOUNT');

  const HoldingMode(this.code);
  final String code;
}

enum TradeSide {
  buy('BUY'),
  sell('SELL');

  const TradeSide(this.code);
  final String code;
}

enum TradeOrigin {
  manual('MANUAL'),
  sip('SIP'),
  ipo('IPO'),
  converted('CONVERTED'),

  /// Investments rework (0.6): funded from, or received into, the holding account's Unaccounted. A buy has no
  /// entry (the money is already on the account); a sale has only its profit or loss entry.
  unaccounted('UNACCOUNTED');

  const TradeOrigin(this.code);
  final String code;
}

enum IpoEventKind {
  apply('APPLY'),
  allot('ALLOT'),
  refund('REFUND'),
  sell('SELL'),
  adjust('ADJUST');

  const IpoEventKind(this.code);
  final String code;
}

const _absent = Object();

/// Explicit account and category mapping for one broker platform (never inferred from names).
class Platform {
  const Platform({
    required this.id,
    required this.name,
    required this.fundingAccountId,
    required this.stocksAccountId,
    this.mfAccountId,
    this.ipoAccountId,
    this.chargesCategoryId,
    this.gainCategoryId,
    this.lossCategoryId,
    this.otherAccountId,
    this.mfFundingAccountId,
  });
  final String id, name;

  /// Wallet/bank that pays for buys and receives sale money. Optional only for a holding such as PF.
  final String? fundingAccountId;

  /// Optional only for a platform without shares (e.g. PF).
  final String? stocksAccountId;
  final String? mfAccountId, ipoAccountId, chargesCategoryId, gainCategoryId, lossCategoryId;

  /// Holds OTHER (amount-only) investments such as PF; contributions are income entries on it.
  final String? otherAccountId;

  /// Bank for mutual fund buys and redemptions, when it differs from [fundingAccountId].
  final String? mfFundingAccountId;

  List<String> get accountIds => [
    ?fundingAccountId,
    ?stocksAccountId,
    ?mfAccountId,
    ?ipoAccountId,
    ?otherAccountId,
    ?mfFundingAccountId,
  ];

  /// Default paying/receiving account for a trade in an investment of this [kind].
  String? fundingFor(AssetKind kind) =>
      kind == AssetKind.mf ? mfFundingAccountId ?? fundingAccountId : fundingAccountId;
  List<String> get categoryIds => [?chargesCategoryId, ?gainCategoryId, ?lossCategoryId];

  Platform copyWith({
    String? name,
    Object? fundingAccountId = _absent,
    Object? stocksAccountId = _absent,
    Object? mfAccountId = _absent,
    Object? ipoAccountId = _absent,
    Object? chargesCategoryId = _absent,
    Object? gainCategoryId = _absent,
    Object? lossCategoryId = _absent,
    Object? otherAccountId = _absent,
    Object? mfFundingAccountId = _absent,
  }) => Platform(
    id: id,
    name: name ?? this.name,
    fundingAccountId: fundingAccountId == _absent ? this.fundingAccountId : fundingAccountId as String?,
    stocksAccountId: stocksAccountId == _absent ? this.stocksAccountId : stocksAccountId as String?,
    mfAccountId: mfAccountId == _absent ? this.mfAccountId : mfAccountId as String?,
    ipoAccountId: ipoAccountId == _absent ? this.ipoAccountId : ipoAccountId as String?,
    chargesCategoryId: chargesCategoryId == _absent ? this.chargesCategoryId : chargesCategoryId as String?,
    gainCategoryId: gainCategoryId == _absent ? this.gainCategoryId : gainCategoryId as String?,
    lossCategoryId: lossCategoryId == _absent ? this.lossCategoryId : lossCategoryId as String?,
    otherAccountId: otherAccountId == _absent ? this.otherAccountId : otherAccountId as String?,
    mfFundingAccountId: mfFundingAccountId == _absent ? this.mfFundingAccountId : mfFundingAccountId as String?,
  );

  List<Object?> get _f => [
    id,
    name,
    fundingAccountId,
    stocksAccountId,
    mfAccountId,
    ipoAccountId,
    chargesCategoryId,
    gainCategoryId,
    lossCategoryId,
    otherAccountId,
    mfFundingAccountId,
  ];
  @override
  bool operator ==(Object other) => other is Platform && _eq(other._f, _f);
  @override
  int get hashCode => Object.hashAll(_f);
}

class Instrument {
  const Instrument({
    required this.id,
    required this.platformId,
    required this.name,
    required this.kind,
    required this.mode,
  });
  final String id, platformId, name;
  final AssetKind kind;
  final HoldingMode mode;
  Instrument copyWith({String? name, AssetKind? kind, HoldingMode? mode}) => Instrument(
    id: id,
    platformId: platformId,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    mode: mode ?? this.mode,
  );
  @override
  bool operator ==(Object other) =>
      other is Instrument &&
      other.id == id &&
      other.platformId == platformId &&
      other.name == name &&
      other.kind == kind &&
      other.mode == mode;
  @override
  int get hashCode => Object.hash(id, platformId, name, kind, mode);
}

/// One ledger entry belonging to a trade, by its role. [allocatedPaise]: this trade's part when one
/// entry backs several converted trades; null means the whole entry.
class LegLink {
  const LegLink(this.role, this.txId, [this.allocatedPaise]);
  final PostingRole role;
  final String txId;
  final int? allocatedPaise;
  @override
  bool operator ==(Object other) =>
      other is LegLink && other.role == role && other.txId == txId && other.allocatedPaise == allocatedPaise;
  @override
  int get hashCode => Object.hash(role, txId, allocatedPaise);
}

class Trade {
  const Trade({
    required this.id,
    required this.instrumentId,
    required this.side,
    required this.at,
    required this.seq,
    required this.quantity,
    required this.price,
    required this.grossPaise,
    required this.chargesPaise,
    this.brokerPnlPaise,
    required this.cashAccountId,
    this.origin = TradeOrigin.manual,
    this.trashed = false,
    required this.legs,
    this.sipScheduleId,
    this.sipDate,
    this.confirmed = true,
    this.ipoId,
    this.brokerGrossPaise,
    this.brokerChargesPaise,
    this.brokerNetPnlPaise,
  });
  final String id, instrumentId;
  final TradeSide side;

  /// Trade time (epoch ms); every leg entry carries this date.
  final int at;

  /// Orders trades with the same time; persisted so FIFO order never changes on replay.
  final int seq;

  /// Canonical decimals; null in AMOUNT mode.
  final String? quantity, price;
  final int grossPaise, chargesPaise;

  /// AMOUNT-mode redemptions: broker-reported realised P/L, which fixes the disposed cost.
  final int? brokerPnlPaise;

  /// Wallet/bank that paid or received the money for this trade.
  final String cashAccountId;
  final TradeOrigin origin;

  /// Deleted as a group: its legs sit in the recycle bin, and it can be restored as a whole.
  final bool trashed;
  final List<LegLink> legs;

  /// SIP instalment: its schedule and scheduled date (yyyy-mm-dd).
  final String? sipScheduleId, sipDate;

  /// False for a schedule-generated SIP instalment not yet checked against the broker.
  final bool confirmed;

  /// Allotment of this IPO application.
  final String? ipoId;

  /// Converted trades only, display only: the broker's own figures where the recorded entries differ.
  final int? brokerGrossPaise, brokerChargesPaise, brokerNetPnlPaise;

  Trade copyWith({
    String? instrumentId,
    TradeSide? side,
    int? at,
    int? seq,
    Object? quantity = _absent,
    Object? price = _absent,
    int? grossPaise,
    int? chargesPaise,
    Object? brokerPnlPaise = _absent,
    String? cashAccountId,
    TradeOrigin? origin,
    bool? trashed,
    List<LegLink>? legs,
    Object? sipScheduleId = _absent,
    Object? sipDate = _absent,
    bool? confirmed,
    Object? ipoId = _absent,
    Object? brokerGrossPaise = _absent,
    Object? brokerChargesPaise = _absent,
    Object? brokerNetPnlPaise = _absent,
  }) => Trade(
    id: id,
    instrumentId: instrumentId ?? this.instrumentId,
    side: side ?? this.side,
    at: at ?? this.at,
    seq: seq ?? this.seq,
    quantity: quantity == _absent ? this.quantity : quantity as String?,
    price: price == _absent ? this.price : price as String?,
    grossPaise: grossPaise ?? this.grossPaise,
    chargesPaise: chargesPaise ?? this.chargesPaise,
    brokerPnlPaise: brokerPnlPaise == _absent ? this.brokerPnlPaise : brokerPnlPaise as int?,
    cashAccountId: cashAccountId ?? this.cashAccountId,
    origin: origin ?? this.origin,
    trashed: trashed ?? this.trashed,
    legs: legs ?? this.legs,
    sipScheduleId: sipScheduleId == _absent ? this.sipScheduleId : sipScheduleId as String?,
    sipDate: sipDate == _absent ? this.sipDate : sipDate as String?,
    confirmed: confirmed ?? this.confirmed,
    ipoId: ipoId == _absent ? this.ipoId : ipoId as String?,
    brokerGrossPaise: brokerGrossPaise == _absent ? this.brokerGrossPaise : brokerGrossPaise as int?,
    brokerChargesPaise: brokerChargesPaise == _absent ? this.brokerChargesPaise : brokerChargesPaise as int?,
    brokerNetPnlPaise: brokerNetPnlPaise == _absent ? this.brokerNetPnlPaise : brokerNetPnlPaise as int?,
  );

  List<Object?> get _f => [
    id,
    instrumentId,
    side,
    at,
    seq,
    quantity,
    price,
    grossPaise,
    chargesPaise,
    brokerPnlPaise,
    cashAccountId,
    origin,
    trashed,
    Object.hashAll(legs),
    legs.length,
    sipScheduleId,
    sipDate,
    confirmed,
    ipoId,
    brokerGrossPaise,
    brokerChargesPaise,
    brokerNetPnlPaise,
  ];
  @override
  bool operator ==(Object other) => other is Trade && _eq(other._f, _f) && _eq(other.legs, legs);
  @override
  int get hashCode => Object.hashAll(_f);
}

/// A SIP: one amount-only mutual fund purchase recorded automatically on each due date.
class SipSchedule {
  const SipSchedule({
    required this.id,
    required this.instrumentId,
    required this.frequency,
    required this.start,
    this.end,
    required this.amountPaise,
    this.active = true,
    this.skipped = const [],
  });
  final String id, instrumentId;
  final SipFrequency frequency;

  /// yyyy-mm-dd
  final String start;
  final String? end;
  final int amountPaise;
  final bool active;

  /// Dates marked failed/skipped: never recorded again.
  final List<String> skipped;

  SipSchedule copyWith({
    SipFrequency? frequency,
    String? start,
    Object? end = _absent,
    int? amountPaise,
    bool? active,
    List<String>? skipped,
  }) => SipSchedule(
    id: id,
    instrumentId: instrumentId,
    frequency: frequency ?? this.frequency,
    start: start ?? this.start,
    end: end == _absent ? this.end : end as String?,
    amountPaise: amountPaise ?? this.amountPaise,
    active: active ?? this.active,
    skipped: skipped ?? this.skipped,
  );

  @override
  bool operator ==(Object other) =>
      other is SipSchedule &&
      other.id == id &&
      other.instrumentId == instrumentId &&
      other.frequency == frequency &&
      other.start == start &&
      other.end == end &&
      other.amountPaise == amountPaise &&
      other.active == active &&
      _eq(other.skipped, skipped);
  @override
  int get hashCode =>
      Object.hash(id, instrumentId, frequency, start, end, amountPaise, active, Object.hashAll(skipped));
}

/// ALLOT with a trade moves the shares to the shares account; ALLOT without one keeps them in the IPO
/// account ([quantity] set). SELL sells shares kept in the IPO account: [txId] is the proceeds transfer
/// out of the IPO account and [pnlTxId] its profit/loss entry on it. ADJUST is an expense on the IPO
/// account (an unexplained "Difference") that settles what is outstanding.
class IpoEvent {
  const IpoEvent({
    required this.id,
    required this.kind,
    required this.at,
    required this.seq,
    required this.amountPaise,
    this.txId,
    this.tradeId,
    this.pnlTxId,
    this.quantity,
  });
  final String id;
  final IpoEventKind kind;
  final int at, seq, amountPaise;
  final String? txId, tradeId, pnlTxId, quantity;

  IpoEvent copyWith({
    int? at,
    int? seq,
    int? amountPaise,
    Object? txId = _absent,
    Object? tradeId = _absent,
    Object? pnlTxId = _absent,
    Object? quantity = _absent,
  }) => IpoEvent(
    id: id,
    kind: kind,
    at: at ?? this.at,
    seq: seq ?? this.seq,
    amountPaise: amountPaise ?? this.amountPaise,
    txId: txId == _absent ? this.txId : txId as String?,
    tradeId: tradeId == _absent ? this.tradeId : tradeId as String?,
    pnlTxId: pnlTxId == _absent ? this.pnlTxId : pnlTxId as String?,
    quantity: quantity == _absent ? this.quantity : quantity as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is IpoEvent &&
      other.id == id &&
      other.kind == kind &&
      other.at == at &&
      other.seq == seq &&
      other.amountPaise == amountPaise &&
      other.txId == txId &&
      other.tradeId == tradeId &&
      other.pnlTxId == pnlTxId &&
      other.quantity == quantity;
  @override
  int get hashCode => Object.hash(id, kind, at, seq, amountPaise, txId, tradeId, pnlTxId, quantity);
}

class IpoApplication {
  const IpoApplication({
    required this.id,
    required this.instrumentId,
    required this.fundingAccountId,
    this.closed = false,
    required this.events,
  });
  final String id, instrumentId;

  /// Account the blocked money came from and refunds go back to.
  final String fundingAccountId;
  final bool closed;
  final List<IpoEvent> events;

  IpoApplication copyWith({String? fundingAccountId, bool? closed, List<IpoEvent>? events}) => IpoApplication(
    id: id,
    instrumentId: instrumentId,
    fundingAccountId: fundingAccountId ?? this.fundingAccountId,
    closed: closed ?? this.closed,
    events: events ?? this.events,
  );

  @override
  bool operator ==(Object other) =>
      other is IpoApplication &&
      other.id == id &&
      other.instrumentId == instrumentId &&
      other.fundingAccountId == fundingAccountId &&
      other.closed == closed &&
      _eq(other.events, events);
  @override
  int get hashCode => Object.hash(id, instrumentId, fundingAccountId, closed, Object.hashAll(events));
}

/// One historical conversion: trade details attached to existing entries.
class ConversionBatch {
  const ConversionBatch({
    required this.id,
    required this.at,
    required this.platformId,
    required this.tradeIds,
    this.instrumentIds = const [],
  });
  final String id;
  final int at;
  final String platformId;
  final List<String> tradeIds;

  /// Investments created by this conversion (removed again on undo if nothing else uses them).
  final List<String> instrumentIds;
  @override
  bool operator ==(Object other) =>
      other is ConversionBatch &&
      other.id == id &&
      other.at == at &&
      other.platformId == platformId &&
      _eq(other.tradeIds, tradeIds) &&
      _eq(other.instrumentIds, instrumentIds);
  @override
  int get hashCode => Object.hash(id, at, platformId, Object.hashAll(tradeIds), Object.hashAll(instrumentIds));
}

class InvestmentSnapshot {
  const InvestmentSnapshot({
    this.platforms = const [],
    this.instruments = const [],
    this.trades = const [],
    this.sips = const [],
    this.ipos = const [],
    this.conversions = const [],
  });
  final List<Platform> platforms;
  final List<Instrument> instruments;
  final List<Trade> trades;
  final List<SipSchedule> sips;
  final List<IpoApplication> ipos;
  final List<ConversionBatch> conversions;

  InvestmentSnapshot copyWith({
    List<Platform>? platforms,
    List<Instrument>? instruments,
    List<Trade>? trades,
    List<SipSchedule>? sips,
    List<IpoApplication>? ipos,
    List<ConversionBatch>? conversions,
  }) => InvestmentSnapshot(
    platforms: platforms ?? this.platforms,
    instruments: instruments ?? this.instruments,
    trades: trades ?? this.trades,
    sips: sips ?? this.sips,
    ipos: ipos ?? this.ipos,
    conversions: conversions ?? this.conversions,
  );
}

bool _eq(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
