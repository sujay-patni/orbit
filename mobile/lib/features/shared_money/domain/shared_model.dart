/// Shared expenses: splits, repayments and employer claims.
/// Enum codes match their persisted JSON values.
library;

enum PartyKind {
  person('PERSON'),
  organisation('ORGANISATION');

  const PartyKind(this.code);
  final String code;
}

enum SharedKind {
  bill('BILL'),
  claim('CLAIM');

  const SharedKind(this.code);
  final String code;
}

enum DebtDirection {
  receive('RECEIVE'),
  pay('PAY');

  const DebtDirection(this.code);
  final String code;
}

enum ClaimStatus {
  draft('DRAFT'),
  submitted('SUBMITTED'),
  approved('APPROVED'),
  rejected('REJECTED');

  const ClaimStatus(this.code);
  final String code;
}

enum AdjustmentKind {
  recognise('RECOGNISE'),
  writeOff('WRITE_OFF'),
  reverseRecognition('REVERSE_RECOGNITION'),
  reverseWriteOff('REVERSE_WRITE_OFF');

  const AdjustmentKind(this.code);
  final String code;
}

T enumFromCode<T extends Enum>(List<T> values, String code, String Function(T) codeOf) =>
    values.firstWhere((v) => codeOf(v) == code, orElse: () => throw FormatException('Unknown value $code'));

const _absent = Object();

class SharedParty {
  const SharedParty({required this.id, required this.name, required this.kind, this.archived = false});
  final String id, name;
  final PartyKind kind;
  final bool archived;
  SharedParty copyWith({String? name, bool? archived}) =>
      SharedParty(id: id, name: name ?? this.name, kind: kind, archived: archived ?? this.archived);
  @override
  bool operator ==(Object other) =>
      other is SharedParty && other.id == id && other.name == name && other.kind == kind && other.archived == archived;
  @override
  int get hashCode => Object.hash(id, name, kind, archived);
}

/// Amounts are exact minor units, in [currency]. Null payer means the user paid.
class SharedItem {
  const SharedItem({
    required this.id,
    required this.title,
    required this.kind,
    required this.date,
    required this.currency,
    required this.total,
    required this.ownShare,
    this.payerPartyId,
    this.sourceTxId,
    this.categoryId,
    this.claimStatus = ClaimStatus.draft,
    this.dueDate,
    this.note = '',
    this.tagId,
    this.sourceCreatedHere = false,
  });
  final String id, title;
  final SharedKind kind;
  final int date;
  final String currency;
  final int total, ownShare;
  final String? payerPartyId, sourceTxId, categoryId;
  final ClaimStatus claimStatus;
  final int? dueDate;
  final String note;
  final String? tagId;
  final bool sourceCreatedHere;

  SharedItem copyWith({
    String? title,
    SharedKind? kind,
    int? date,
    String? currency,
    int? total,
    int? ownShare,
    Object? payerPartyId = _absent,
    Object? sourceTxId = _absent,
    Object? categoryId = _absent,
    ClaimStatus? claimStatus,
    Object? dueDate = _absent,
    String? note,
    Object? tagId = _absent,
    bool? sourceCreatedHere,
  }) => SharedItem(
    id: id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    date: date ?? this.date,
    currency: currency ?? this.currency,
    total: total ?? this.total,
    ownShare: ownShare ?? this.ownShare,
    payerPartyId: payerPartyId == _absent ? this.payerPartyId : payerPartyId as String?,
    sourceTxId: sourceTxId == _absent ? this.sourceTxId : sourceTxId as String?,
    categoryId: categoryId == _absent ? this.categoryId : categoryId as String?,
    claimStatus: claimStatus ?? this.claimStatus,
    dueDate: dueDate == _absent ? this.dueDate : dueDate as int?,
    note: note ?? this.note,
    tagId: tagId == _absent ? this.tagId : tagId as String?,
    sourceCreatedHere: sourceCreatedHere ?? this.sourceCreatedHere,
  );

  List<Object?> get _f => [
    id,
    title,
    kind,
    date,
    currency,
    total,
    ownShare,
    payerPartyId,
    sourceTxId,
    categoryId,
    claimStatus,
    dueDate,
    note,
    tagId,
    sourceCreatedHere,
  ];
  @override
  bool operator ==(Object other) => other is SharedItem && _eq(other._f, _f);
  @override
  int get hashCode => Object.hashAll(_f);
}

class SharedDebt {
  const SharedDebt({
    required this.id,
    required this.itemId,
    required this.partyId,
    required this.direction,
    required this.principal,
  });
  final String id, itemId, partyId;
  final DebtDirection direction;
  final int principal;
  SharedDebt copyWith({String? partyId, DebtDirection? direction, int? principal}) => SharedDebt(
    id: id,
    itemId: itemId,
    partyId: partyId ?? this.partyId,
    direction: direction ?? this.direction,
    principal: principal ?? this.principal,
  );
  @override
  bool operator ==(Object other) =>
      other is SharedDebt &&
      other.id == id &&
      other.itemId == itemId &&
      other.partyId == partyId &&
      other.direction == direction &&
      other.principal == principal;
  @override
  int get hashCode => Object.hash(id, itemId, partyId, direction, principal);
}

/// Status changes do not recognise money: these dated events do.
class SharedAdjustment {
  const SharedAdjustment({
    required this.id,
    required this.debtId,
    required this.date,
    required this.kind,
    required this.amount,
    this.reversesId,
  });
  final String id, debtId;
  final int date;
  final AdjustmentKind kind;
  final int amount;
  final String? reversesId;
  SharedAdjustment copyWith({int? date, int? amount, Object? reversesId = _absent}) => SharedAdjustment(
    id: id,
    debtId: debtId,
    date: date ?? this.date,
    kind: kind,
    amount: amount ?? this.amount,
    reversesId: reversesId == _absent ? this.reversesId : reversesId as String?,
  );
  @override
  bool operator ==(Object other) =>
      other is SharedAdjustment &&
      other.id == id &&
      other.debtId == debtId &&
      other.date == date &&
      other.kind == kind &&
      other.amount == amount &&
      other.reversesId == reversesId;
  @override
  int get hashCode => Object.hash(id, debtId, date, kind, amount, reversesId);
}

class SharedSettlement {
  const SharedSettlement({
    required this.id,
    required this.txId,
    required this.partyId,
    required this.direction,
    required this.currency,
    required this.date,
    this.createdHere = false,
  });
  final String id, txId, partyId;
  final DebtDirection direction;
  final String currency;
  final int date;
  final bool createdHere;
  SharedSettlement copyWith({int? date, bool? createdHere, String? txId}) => SharedSettlement(
    id: id,
    txId: txId ?? this.txId,
    partyId: partyId,
    direction: direction,
    currency: currency,
    date: date ?? this.date,
    createdHere: createdHere ?? this.createdHere,
  );
  @override
  bool operator ==(Object other) =>
      other is SharedSettlement &&
      other.id == id &&
      other.txId == txId &&
      other.partyId == partyId &&
      other.direction == direction &&
      other.currency == currency &&
      other.date == date &&
      other.createdHere == createdHere;
  @override
  int get hashCode => Object.hash(id, txId, partyId, direction, currency, date, createdHere);
}

class SharedApplication {
  const SharedApplication({required this.id, required this.settlementId, required this.debtId, required this.amount});
  final String id, settlementId, debtId;
  final int amount;
  SharedApplication copyWith({int? amount}) =>
      SharedApplication(id: id, settlementId: settlementId, debtId: debtId, amount: amount ?? this.amount);
  @override
  bool operator ==(Object other) =>
      other is SharedApplication &&
      other.id == id &&
      other.settlementId == settlementId &&
      other.debtId == debtId &&
      other.amount == amount;
  @override
  int get hashCode => Object.hash(id, settlementId, debtId, amount);
}

class SharedSnapshot {
  const SharedSnapshot({
    this.parties = const [],
    this.items = const [],
    this.debts = const [],
    this.adjustments = const [],
    this.settlements = const [],
    this.applications = const [],
  });
  final List<SharedParty> parties;
  final List<SharedItem> items;
  final List<SharedDebt> debts;
  final List<SharedAdjustment> adjustments;
  final List<SharedSettlement> settlements;
  final List<SharedApplication> applications;

  SharedSnapshot copyWith({
    List<SharedParty>? parties,
    List<SharedItem>? items,
    List<SharedDebt>? debts,
    List<SharedAdjustment>? adjustments,
    List<SharedSettlement>? settlements,
    List<SharedApplication>? applications,
  }) => SharedSnapshot(
    parties: parties ?? this.parties,
    items: items ?? this.items,
    debts: debts ?? this.debts,
    adjustments: adjustments ?? this.adjustments,
    settlements: settlements ?? this.settlements,
    applications: applications ?? this.applications,
  );
}

class SharedOutstanding {
  const SharedOutstanding(
    this.debtId,
    this.partyId,
    this.currency,
    this.direction,
    this.pending,
    this.recoverable,
    this.paid,
    this.writtenOff,
  );
  final String debtId, partyId, currency;
  final DebtDirection direction;
  final int pending, recoverable, paid, writtenOff;
  @override
  bool operator ==(Object other) =>
      other is SharedOutstanding &&
      other.debtId == debtId &&
      other.partyId == partyId &&
      other.currency == currency &&
      other.direction == direction &&
      other.pending == pending &&
      other.recoverable == recoverable &&
      other.paid == paid &&
      other.writtenOff == writtenOff;
  @override
  int get hashCode => Object.hash(debtId, partyId, currency, direction, pending, recoverable, paid, writtenOff);
}

/// Structurally different from Tx: cannot accidentally enter ledger balances, saves or actual exports.
class SharedReportExpense {
  const SharedReportExpense(this.id, this.itemId, this.date, this.currency, this.categoryId, this.amount);
  final String id, itemId;
  final int date;
  final String currency;
  final String? categoryId;
  final int amount;
  @override
  bool operator ==(Object other) =>
      other is SharedReportExpense &&
      other.id == id &&
      other.itemId == itemId &&
      other.date == date &&
      other.currency == currency &&
      other.categoryId == categoryId &&
      other.amount == amount;
  @override
  int get hashCode => Object.hash(id, itemId, date, currency, categoryId, amount);
}

class SharedReportProjection {
  const SharedReportProjection(this.amountByTxId, this.extraExpenses);
  final Map<String, int> amountByTxId;
  final List<SharedReportExpense> extraExpenses;
}

bool _eq(List<Object?> a, List<Object?> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return a.length == b.length;
}
