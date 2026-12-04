/// F5 shared sources: Splitwise, Splitkaro and Borrow modelled *through* their own accounts (PLAN.md §2, §5.2).
///
/// Every bill, settlement or loan is one [SourceBill] with two numbers from your side: what you [SourceBill.paid]
/// and what you [SourceBill.owed]. The counterparty's balance moves by `paid - owed`, and the entries follow:
///
/// | [BillKind] | paid > 0                        | owed > 0                     |
/// | ---------- | ------------------------------- | ---------------------------- |
/// | bill       | transfer Bank → S (paidTransfer) | expense from S (ownShare)    |
/// | money      | transfer Bank → S (moneyOut)     | transfer S → Bank (moneyIn)  |
///
/// Amounts are exact minor units in [SourceBill.currency]. Dates are epoch days (local calendar days).
///
/// 0.6 F4 adds [GroupMember] (who is in a group) and [BillSplit] (each person's share of a bill made in Orbit).
///
/// 0.6 F4 shared accounts (PLAN §18.11): every account of type Shared is its own shared ledger, keyed by its
/// [SourceKind] (`splitwise`, `splitkaro`, `borrow` for the three defaults, `account:<accountId>` for any other).
/// People are global (one record used with every shared account); groups belong to one shared account. A bill with
/// a group is between you and the group: member shares are shown only and never move a person's balance. An
/// [Assignment] moves part of an account's Unaccounted to a person or group without any ledger entry.
library;

import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';

/// The identity of one shared account in shared-money records: one of the three defaults, or
/// [SourceKind.account] for any other account of type Shared. Equal by [code].
final class SourceKind {
  const SourceKind._(this.code);

  /// Any other Shared account, keyed by its ledger account id.
  factory SourceKind.account(String accountId) {
    if (accountId.trim().isEmpty || accountId.trim() != accountId) throw FormatException('Unknown source $accountId');
    return SourceKind._('$_prefix$accountId');
  }

  final String code;

  static const splitwise = SourceKind._('splitwise');
  static const splitkaro = SourceKind._('splitkaro');
  static const borrow = SourceKind._('borrow');

  /// The three default shared accounts, in display order.
  static const defaults = [splitwise, splitkaro, borrow];
  static const _prefix = 'account:';

  /// The ledger account of an `account:<id>` kind; null for the defaults (they are bound by [SourceBinding]).
  String? get accountId => code.startsWith(_prefix) ? code.substring(_prefix.length) : null;
  bool get isDefault => accountId == null;

  /// The account name a default is known by ("Splitwise", "Splitkaro", "Borrow"); null for other accounts.
  String? get defaultName => switch (code) {
    'splitwise' => 'Splitwise',
    'splitkaro' => 'Splitkaro',
    'borrow' => 'Borrow',
    _ => null,
  };

  /// Bills you can make in Orbit: every shared account except Splitwise, whose bills come only from Sync (D3).
  bool get allowsBills => this != splitwise;

  /// People and groups you can add by hand (Splitwise's groups come from Sync).
  bool get manual => this != splitwise;

  static SourceKind of(String code) {
    for (final d in defaults) {
      if (d.code == code) return d;
    }
    if (code.startsWith(_prefix)) return SourceKind.account(code.substring(_prefix.length));
    throw FormatException('Unknown source $code');
  }

  @override
  bool operator ==(Object other) => other is SourceKind && other.code == code;
  @override
  int get hashCode => code.hashCode;
  @override
  String toString() => 'SourceKind($code)';
}

/// `bill`: a shared expense (your share is spending). `money`: cash moving between you and the counterparty
/// (a settlement, a loan or its repayment); never spending or income.
enum BillKind {
  bill('bill'),
  money('money');

  const BillKind(this.code);
  final String code;
  static BillKind of(String code) =>
      values.firstWhere((v) => v.code == code, orElse: () => throw FormatException('Unknown bill kind $code'));
}

/// Which part of a bill a ledger entry is. Stored by entry id (the bill ↔ entry link itself is F10's
/// `entry_sources`; until that lands the role record carries the bill id too).
enum EntryRole {
  ownShare('ownShare'),
  paidTransfer('paidTransfer'),
  moneyOut('moneyOut'),
  moneyIn('moneyIn');

  const EntryRole(this.code);
  final String code;
  static EntryRole of(String code) =>
      values.firstWhere((v) => v.code == code, orElse: () => throw FormatException('Unknown entry role $code'));

  /// Transfer into the source account (Bank → S).
  bool get intoSource => this == paidTransfer || this == moneyOut;
}

/// The account that stands for a source. One per kind.
class SourceBinding {
  const SourceBinding({required this.kind, required this.accountId});
  final SourceKind kind;
  final String accountId;
  @override
  bool operator ==(Object other) => other is SourceBinding && other.kind == kind && other.accountId == accountId;
  @override
  int get hashCode => Object.hash(kind, accountId);
}

/// A person or a group (D9: a group can be the counterparty). Never matched by name.
///
/// 0.6 F4: people are global ([source] null) and may be used with every shared account; a group belongs to one
/// shared account ([source] set). [externalId] is the Splitwise id (`user:<id>` for a person, `group:<id>` for a
/// Splitwise group), null otherwise.
class Counterparty {
  const Counterparty({
    required this.id,
    this.source,
    required this.name,
    this.group = false,
    this.externalId,
    this.archived = false,
  });
  final String id;

  /// The shared account a group belongs to; null for a person.
  final SourceKind? source;
  final String name;
  final bool group;
  final String? externalId;
  final bool archived;

  Counterparty copyWith({String? name, bool? archived}) => Counterparty(
    id: id,
    source: source,
    name: name ?? this.name,
    group: group,
    externalId: externalId,
    archived: archived ?? this.archived,
  );

  @override
  bool operator ==(Object other) =>
      other is Counterparty &&
      other.id == id &&
      other.source == source &&
      other.name == name &&
      other.group == group &&
      other.externalId == externalId &&
      other.archived == archived;
  @override
  int get hashCode => Object.hash(id, source, name, group, externalId, archived);
}

/// 0.5 "these counterparties are the same person". Read only from older records and backups: 0.6 F4 merges each
/// link into one global person on read ([SourcesCodec.decode]) and never writes one.
class IdentityLink {
  const IdentityLink({required this.id, required this.name, required this.counterpartyIds});
  final String id, name;
  final List<String> counterpartyIds;
  @override
  bool operator ==(Object other) =>
      other is IdentityLink &&
      other.id == id &&
      other.name == name &&
      _list.equals(other.counterpartyIds, counterpartyIds);
  @override
  int get hashCode => Object.hash(id, name, Object.hashAll(counterpartyIds));
}

/// One accepted bill, settlement or loan record: what Orbit's entries currently say.
///
/// [externalId] is the Splitwise expense id, or the manual record id. [revision] is F5's own counter for the
/// bill's entries (PLAN §7.2 (4)); [remoteVersion] is Splitwise's `updated_at` of the accepted version.
/// [date] is the bill's own date; [privateDate] your own month override (D6); [categoryId] your category.
class SourceBill {
  const SourceBill({
    required this.id,
    required this.source,
    required this.externalId,
    required this.kind,
    required this.counterpartyId,
    required this.title,
    required this.date,
    required this.currency,
    required this.total,
    required this.paid,
    required this.owed,
    required this.revision,
    this.remoteVersion,
    this.privateDate,
    this.categoryId,
    this.bankAccountId,
    this.deleted = false,
  });
  final String id;
  final SourceKind source;
  final String externalId;
  final BillKind kind;
  final String? counterpartyId;
  final String title;
  final int date;
  final String currency;
  final int total, paid, owed, revision;
  final String? remoteVersion;
  final int? privateDate;
  final String? categoryId, bankAccountId;
  final bool deleted;

  /// Positive: the counterparty owes you more.
  int get net => paid - owed;

  /// The date your entries carry.
  int get entryDate => privateDate ?? date;

  SourceBill copyWith({
    String? counterpartyId,
    BillKind? kind,
    String? title,
    int? date,
    int? total,
    int? paid,
    int? owed,
    int? revision,
    String? remoteVersion,
    Object? privateDate = _absent,
    Object? categoryId = _absent,
    Object? bankAccountId = _absent,
    bool? deleted,
  }) => SourceBill(
    id: id,
    source: source,
    externalId: externalId,
    kind: kind ?? this.kind,
    counterpartyId: counterpartyId ?? this.counterpartyId,
    title: title ?? this.title,
    date: date ?? this.date,
    currency: currency,
    total: total ?? this.total,
    paid: paid ?? this.paid,
    owed: owed ?? this.owed,
    revision: revision ?? this.revision,
    remoteVersion: remoteVersion ?? this.remoteVersion,
    privateDate: identical(privateDate, _absent) ? this.privateDate : privateDate as int?,
    categoryId: identical(categoryId, _absent) ? this.categoryId : categoryId as String?,
    bankAccountId: identical(bankAccountId, _absent) ? this.bankAccountId : bankAccountId as String?,
    deleted: deleted ?? this.deleted,
  );

  @override
  bool operator ==(Object other) =>
      other is SourceBill &&
      other.id == id &&
      other.source == source &&
      other.externalId == externalId &&
      other.kind == kind &&
      other.counterpartyId == counterpartyId &&
      other.title == title &&
      other.date == date &&
      other.currency == currency &&
      other.total == total &&
      other.paid == paid &&
      other.owed == owed &&
      other.revision == revision &&
      other.remoteVersion == remoteVersion &&
      other.privateDate == privateDate &&
      other.categoryId == categoryId &&
      other.bankAccountId == bankAccountId &&
      other.deleted == deleted;
  @override
  int get hashCode => Object.hash(
    id,
    source,
    externalId,
    kind,
    counterpartyId,
    title,
    date,
    currency,
    total,
    paid,
    owed,
    revision,
    remoteVersion,
    privateDate,
    categoryId,
    bankAccountId,
    deleted,
  );
}

/// A ledger entry's part in a bill. Keyed by entry id: one entry belongs to at most one bill.
class RoleLink {
  const RoleLink({required this.txId, required this.billId, required this.role});
  final String txId, billId;
  final EntryRole role;
  @override
  bool operator ==(Object other) =>
      other is RoleLink && other.txId == txId && other.billId == billId && other.role == role;
  @override
  int get hashCode => Object.hash(txId, billId, role);
}

enum ReviewKind {
  newBill('new'),
  edited('edited'),
  deleted('deleted'),
  settlement('settlement'),
  needsAmount('needsAmount'),
  beforeCutover('beforeCutover');

  const ReviewKind(this.code);
  final String code;
  static ReviewKind of(String code) =>
      values.firstWhere((v) => v.code == code, orElse: () => throw FormatException('Unknown review kind $code'));
}

enum ReviewState {
  open('open'),
  accepted('accepted'),
  skipped('skipped');

  const ReviewState(this.code);
  final String code;
  static ReviewState of(String code) =>
      values.firstWhere((v) => v.code == code, orElse: () => throw FormatException('Unknown review state $code'));
}

/// One suggestion in the review list: an incoming Splitwise version waiting for your tap.
/// Identity = bill external id + remote version, so syncing twice adds nothing.
class ReviewItem {
  const ReviewItem({required this.id, required this.kind, required this.incoming, this.state = ReviewState.open});
  final String id;
  final ReviewKind kind;
  final ImportedBill incoming;
  final ReviewState state;

  static String idFor(ImportedBill b) => '${b.externalId}@${b.remoteVersion}';

  ReviewItem withState(ReviewState s) => ReviewItem(id: id, kind: kind, incoming: incoming, state: s);

  @override
  bool operator ==(Object other) =>
      other is ReviewItem && other.id == id && other.kind == kind && other.incoming == incoming && other.state == state;
  @override
  int get hashCode => Object.hash(id, kind, incoming, state);
}

/// Splitwise data as read from the API or a file, already in minor units and local days. Not yet accepted.
/// [counterpartyExternalId] is `group:<id>` for a group bill or `user:<id>` for a one-friend bill; null when a
/// non-group bill involves several friends (you choose the counterparty in review).
class ImportedBill {
  const ImportedBill({
    required this.externalId,
    required this.remoteVersion,
    required this.kind,
    required this.title,
    required this.date,
    required this.currency,
    required this.total,
    required this.paid,
    required this.owed,
    required this.counterpartyExternalId,
    this.deleted = false,
    this.payers = 1,
  });
  final String externalId, remoteVersion;
  final BillKind kind;
  final String title;
  final int date;
  final String currency;
  final int total, paid, owed;
  final String? counterpartyExternalId;
  final bool deleted;

  /// How many people paid (more than one = a multi-payer bill; still exact from your side).
  final int payers;

  int get net => paid - owed;

  @override
  bool operator ==(Object other) =>
      other is ImportedBill &&
      other.externalId == externalId &&
      other.remoteVersion == remoteVersion &&
      other.kind == kind &&
      other.title == title &&
      other.date == date &&
      other.currency == currency &&
      other.total == total &&
      other.paid == paid &&
      other.owed == owed &&
      other.counterpartyExternalId == counterpartyExternalId &&
      other.deleted == deleted &&
      other.payers == payers;
  @override
  int get hashCode => Object.hash(
    externalId,
    remoteVersion,
    kind,
    title,
    date,
    currency,
    total,
    paid,
    owed,
    counterpartyExternalId,
    deleted,
    payers,
  );
}

/// Splitwise starting point (D4): bills dated before [date] are only matched, never entered.
class Cutover {
  const Cutover({required this.source, required this.date});
  final SourceKind source;
  final int date;
  @override
  bool operator ==(Object other) => other is Cutover && other.source == source && other.date == date;
  @override
  int get hashCode => Object.hash(source, date);
}

/// D5: an older entry in a source account that you say belongs to [counterpartyId]. No money changes: it only moves
/// that entry's effect from "Unassigned" to the person's line. Ignored when the entry is gone, trashed, moved off the
/// account, or later becomes part of a bill.
class EntryTag {
  const EntryTag({required this.txId, required this.counterpartyId});
  final String txId, counterpartyId;
  @override
  bool operator ==(Object other) => other is EntryTag && other.txId == txId && other.counterpartyId == counterpartyId;
  @override
  int get hashCode => Object.hash(txId, counterpartyId);
}

/// 0.6 F4: [counterpartyId] (a person, any) is in group [groupId] (a [Counterparty] with `group: true`).
/// Removing a member keeps their history: bills keep their own participants.
class GroupMember {
  const GroupMember({required this.groupId, required this.counterpartyId});
  final String groupId, counterpartyId;

  /// Record id: one record per group and person.
  String get id => '$groupId|$counterpartyId';

  @override
  bool operator ==(Object other) =>
      other is GroupMember && other.groupId == groupId && other.counterpartyId == counterpartyId;
  @override
  int get hashCode => Object.hash(groupId, counterpartyId);
}

/// One participant of a [BillSplit]: [who] is a person's counterparty id, or null for you.
/// [input] is what you typed for the method (exact: minor units; percent: basis points; shares: count;
/// equal: 1) and [share] the exact amount the split engine gave them.
class SplitShare {
  const SplitShare({required this.who, required this.input, required this.share});
  final String? who;
  final int input, share;
  bool get isMe => who == null;

  @override
  bool operator ==(Object other) =>
      other is SplitShare && other.who == who && other.input == input && other.share == share;
  @override
  int get hashCode => Object.hash(who, input, share);
}

/// 0.6 F4: how a bill made in Orbit is shared. Stored next to its [SourceBill] (same id) and written in the
/// same atomic step. The bill's `paid`, `owed` and counterparty are derived from it:
///
/// - you paid ([payer] null): paid = total, owed = your share (0 when you are not a participant); each other
///   participant owes you their share;
/// - person X paid: paid = 0, owed = your share (> 0: you must be a participant), counterparty = X; you owe X
///   your share. Whether X is a participant does not change your side.
///
/// [groupId] set (PLAN §18.3 F): the bill is between you and the group. The counterparty is the group, the group's
/// balance moves by `paid − owed`, and the members' shares (and a member who paid) are shown only: they never
/// move any person's balance.
class BillSplit {
  const BillSplit({
    required this.billId,
    required this.method,
    required this.participants,
    this.payer,
    this.groupId,
  });
  final String billId;
  final SplitMethod method;
  final String? payer, groupId;

  /// In display order: you first when included.
  final List<SplitShare> participants;

  bool get iPaid => payer == null;
  int get total => participants.fold(0, (a, p) => a + p.share);
  int get myShare => participants.where((p) => p.isMe).fold(0, (a, p) => a + p.share);
  bool get includesMe => participants.any((p) => p.isMe);

  /// How each person's (or, for a group bill, the group's) balance with you moves (positive: they owe you more).
  /// Your own line is left out.
  Map<String, int> balanceEffects() => groupId != null
      ? {if ((iPaid ? total : 0) - myShare != 0) groupId!: (iPaid ? total : 0) - myShare}
      : iPaid
      ? {
          for (final p in participants)
            if (!p.isMe && p.share != 0) p.who!: p.share,
        }
      : {if (myShare != 0) payer!: -myShare};

  @override
  bool operator ==(Object other) =>
      other is BillSplit &&
      other.billId == billId &&
      other.method == method &&
      other.payer == payer &&
      other.groupId == groupId &&
      _list.equals(other.participants, participants);
  @override
  int get hashCode => Object.hash(billId, method, payer, groupId, Object.hashAll(participants));
}

/// 0.6 F4 (PLAN §18.11 item 4): part of a shared account's Unaccounted given to a person or group. No ledger
/// entry: the account balance is already right. [amount] is signed like a balance (positive: they owe you more;
/// Unaccounted goes down by the same amount). [date] is an epoch day.
class Assignment {
  const Assignment({
    required this.id,
    required this.source,
    required this.counterpartyId,
    required this.amount,
    required this.currency,
    required this.date,
    this.note = '',
  });
  final String id;
  final SourceKind source;
  final String counterpartyId;
  final int amount;
  final String currency;
  final int date;
  final String note;

  @override
  bool operator ==(Object other) =>
      other is Assignment &&
      other.id == id &&
      other.source == source &&
      other.counterpartyId == counterpartyId &&
      other.amount == amount &&
      other.currency == currency &&
      other.date == date &&
      other.note == note;
  @override
  int get hashCode => Object.hash(id, source, counterpartyId, amount, currency, date, note);
}

class SourcesSnapshot {
  const SourcesSnapshot({
    this.bindings = const [],
    this.counterparties = const [],
    this.bills = const [],
    this.roles = const [],
    this.reviews = const [],
    this.cutovers = const [],
    this.tags = const [],
    this.members = const [],
    this.splits = const [],
    this.assignments = const [],
  });
  static const empty = SourcesSnapshot();

  final List<SourceBinding> bindings;
  final List<Counterparty> counterparties;
  final List<SourceBill> bills;
  final List<RoleLink> roles;
  final List<ReviewItem> reviews;
  final List<Cutover> cutovers;
  final List<EntryTag> tags;

  /// 0.6 F4: group members and per-person splits.
  final List<GroupMember> members;
  final List<BillSplit> splits;

  /// 0.6 F4: Unaccounted given to people and groups.
  final List<Assignment> assignments;

  BillSplit? splitOf(String billId) => _first(splits, (x) => x.billId == billId);

  /// Live (not archived) members of [groupId], in the order they were added.
  List<Counterparty> membersOf(String groupId) => [
    for (final m in members)
      if (m.groupId == groupId)
        if (counterparty(m.counterpartyId) case final c? when !c.archived) c,
  ];

  /// Groups [counterpartyId] belongs to.
  List<Counterparty> groupsOf(String counterpartyId) => [
    for (final m in members)
      if (m.counterpartyId == counterpartyId) ?counterparty(m.groupId),
  ];

  /// The ledger account of shared account [k]: its binding for a default, its own id otherwise.
  String? accountOf(SourceKind k) => k.accountId ?? _first(bindings, (b) => b.kind == k)?.accountId;

  /// The shared account [accountId] stands for in these records, if any.
  SourceKind? kindOfAccount(String accountId) =>
      _first(bindings, (b) => b.accountId == accountId)?.kind ??
      (usedKinds.contains(SourceKind.account(accountId)) ? SourceKind.account(accountId) : null);

  /// Every shared account these records mention (bindings, groups, bills, assignments, cutovers).
  Set<SourceKind> get usedKinds => {
    for (final b in bindings) b.kind,
    for (final c in counterparties) ?c.source,
    for (final b in bills) b.source,
    for (final a in assignments) a.source,
    for (final c in cutovers) c.source,
  };

  /// Whether any record (group, bill, assignment, cutover) belongs to shared account [k].
  bool hasRecords(SourceKind k) =>
      counterparties.any((c) => c.source == k) ||
      bills.any((b) => b.source == k) ||
      assignments.any((a) => a.source == k) ||
      cutovers.any((c) => c.source == k);

  /// Ledger accounts these records use as shared accounts.
  Set<String> get sourceAccountIds => {
    for (final k in usedKinds) ?accountOf(k),
  };
  SourceBill? bill(String id) => _first(bills, (b) => b.id == id);
  SourceBill? billByExternal(SourceKind s, String externalId) =>
      _first(bills, (b) => b.source == s && b.externalId == externalId);
  Counterparty? counterparty(String id) => _first(counterparties, (c) => c.id == id);

  /// A Splitwise person (global) or a group of [s] by its Splitwise id.
  Counterparty? counterpartyByExternal(SourceKind s, String externalId) =>
      _first(counterparties, (c) => c.externalId == externalId && (c.group ? c.source == s : true));

  /// Groups of shared account [k] (archived included).
  Iterable<Counterparty> groupsIn(SourceKind k) => counterparties.where((c) => c.group && c.source == k);

  /// People (global; archived included).
  Iterable<Counterparty> get people => counterparties.where((c) => !c.group);
  Iterable<RoleLink> rolesOf(String billId) => roles.where((r) => r.billId == billId);
  Set<String> get linkedTxIds => {for (final r in roles) r.txId};

  SourcesSnapshot copyWith({
    List<SourceBinding>? bindings,
    List<Counterparty>? counterparties,
    List<SourceBill>? bills,
    List<RoleLink>? roles,
    List<ReviewItem>? reviews,
    List<Cutover>? cutovers,
    List<EntryTag>? tags,
    List<GroupMember>? members,
    List<BillSplit>? splits,
    List<Assignment>? assignments,
  }) => SourcesSnapshot(
    bindings: bindings ?? this.bindings,
    counterparties: counterparties ?? this.counterparties,
    bills: bills ?? this.bills,
    roles: roles ?? this.roles,
    reviews: reviews ?? this.reviews,
    cutovers: cutovers ?? this.cutovers,
    tags: tags ?? this.tags,
    members: members ?? this.members,
    splits: splits ?? this.splits,
    assignments: assignments ?? this.assignments,
  );

  @override
  bool operator ==(Object other) =>
      other is SourcesSnapshot &&
      _list.equals(other.bindings, bindings) &&
      _list.equals(other.counterparties, counterparties) &&
      _list.equals(other.bills, bills) &&
      _list.equals(other.roles, roles) &&
      _list.equals(other.reviews, reviews) &&
      _list.equals(other.cutovers, cutovers) &&
      _list.equals(other.tags, tags) &&
      _list.equals(other.members, members) &&
      _list.equals(other.splits, splits) &&
      _list.equals(other.assignments, assignments);
  @override
  int get hashCode => Object.hash(
    Object.hashAll(members),
    Object.hashAll(splits),
    Object.hashAll(assignments),
    Object.hashAll(bindings),
    Object.hashAll(counterparties),
    Object.hashAll(bills),
    Object.hashAll(roles),
    Object.hashAll(reviews),
    Object.hashAll(cutovers),
    Object.hashAll(tags),
  );
}

/// Merges each list of people into one global person, kept under the list's first id with the given name (the
/// first person's name when blank). Every reference (bills, tags, group members, splits, assignments) moves to the
/// kept id, so every shared account's balances stay the same. Groups, unknown ids and a person already merged are
/// skipped, and two different Splitwise ids are never merged: a second Splitwise person stays on their own.
/// Used by the 0.5 upgrade (identity links) and by "Merge people".
SourcesSnapshot mergePeople(SourcesSnapshot s, List<(List<String>, String)> merges) {
  final byId = {for (final c in s.counterparties) c.id: c};
  final into = <String, String>{}; // merged id → kept id
  final kept = <String, Counterparty>{};
  for (final (list, label) in merges) {
    final ids = [
      for (final id in list)
        if (byId[id] case final c? when !c.group && !into.containsKey(id) && !kept.containsKey(id)) id,
    ];
    if (ids.length < 2) continue;
    final first = byId[ids.first]!;
    var externalId = first.externalId;
    var archived = first.archived;
    for (final id in ids.skip(1)) {
      final c = byId[id]!;
      if (c.externalId != null && externalId != null && c.externalId != externalId) continue;
      externalId ??= c.externalId;
      archived = archived && c.archived;
      into[id] = first.id;
    }
    final name = label.trim().isEmpty ? first.name : label.trim();
    kept[first.id] = Counterparty(id: first.id, name: name, externalId: externalId, archived: archived);
  }
  String to(String id) => into[id] ?? id;
  final members = <String, GroupMember>{};
  for (final m in s.members) {
    final next = GroupMember(groupId: m.groupId, counterpartyId: to(m.counterpartyId));
    members.putIfAbsent(next.id, () => next);
  }
  return s.copyWith(
    counterparties: [
      for (final c in s.counterparties)
        if (!into.containsKey(c.id)) kept[c.id] ?? c,
    ],
    bills: [
      for (final b in s.bills)
        b.counterpartyId == null || !into.containsKey(b.counterpartyId)
            ? b
            : b.copyWith(counterpartyId: to(b.counterpartyId!)),
    ],
    tags: [for (final t in s.tags) EntryTag(txId: t.txId, counterpartyId: to(t.counterpartyId))],
    members: members.values.toList(),
    splits: [
      for (final x in s.splits)
        BillSplit(
          billId: x.billId,
          method: x.method,
          payer: x.payer == null ? null : to(x.payer!),
          groupId: x.groupId,
          participants: [
            for (final p in x.participants)
              SplitShare(who: p.who == null ? null : to(p.who!), input: p.input, share: p.share),
          ],
        ),
    ],
    assignments: [
      for (final a in s.assignments)
        Assignment(
          id: a.id,
          source: a.source,
          counterpartyId: to(a.counterpartyId),
          amount: a.amount,
          currency: a.currency,
          date: a.date,
          note: a.note,
        ),
    ],
  );
}

const _absent = Object();
const _list = _ListEq();

class _ListEq {
  const _ListEq();
  bool equals(List<Object?> a, List<Object?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

T? _first<T>(Iterable<T> items, bool Function(T) test) {
  for (final i in items) {
    if (test(i)) return i;
  }
  return null;
}
