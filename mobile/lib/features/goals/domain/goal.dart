import 'package:orbit/shared/ledger/domain/models.dart';

/// Goals / sinking funds. Dates are ISO yyyy-MM-dd strings, as stored.
class Goal {
  const Goal({
    required this.id,
    required this.name,
    required this.kind,
    required this.currency,
    required this.targetMinor,
    required this.dueDate,
    required this.nextContributionDate,
    this.archived = false,
    this.cycle = 1,
    this.revision = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  static const saving = 'saving', sinking = 'sinking';

  /// 0.5 (F6): a finite purchase or trip that completes, and a target balance that is refilled.
  static const planned = 'planned', emergency = 'emergency';
  static const kinds = [saving, sinking, planned, emergency];

  final String id, name, kind, currency;
  final int targetMinor;
  final String? dueDate;
  final String nextContributionDate;
  final bool archived;
  final int cycle, revision, createdAt, updatedAt;

  Goal copyWith({
    String? name,
    String? kind,
    String? currency,
    int? targetMinor,
    Object? dueDate = _absent,
    String? nextContributionDate,
    bool? archived,
    int? cycle,
    int? revision,
    int? createdAt,
    int? updatedAt,
  }) => Goal(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    currency: currency ?? this.currency,
    targetMinor: targetMinor ?? this.targetMinor,
    dueDate: dueDate == _absent ? this.dueDate : dueDate as String?,
    nextContributionDate: nextContributionDate ?? this.nextContributionDate,
    archived: archived ?? this.archived,
    cycle: cycle ?? this.cycle,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  List<Object?> get _fields => [
    id,
    name,
    kind,
    currency,
    targetMinor,
    dueDate,
    nextContributionDate,
    archived,
    cycle,
    revision,
    createdAt,
    updatedAt,
  ];
  @override
  bool operator ==(Object other) => other is Goal && _eq(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

const _absent = Object();

class GoalAllocation {
  const GoalAllocation({
    required this.goalId,
    required this.accountId,
    required this.amountMinor,
  });
  final String goalId, accountId;
  final int amountMinor;
  @override
  bool operator ==(Object other) =>
      other is GoalAllocation &&
      other.goalId == goalId &&
      other.accountId == accountId &&
      other.amountMinor == amountMinor;
  @override
  int get hashCode => Object.hash(goalId, accountId, amountMinor);
}

class GoalEvent {
  const GoalEvent({
    required this.id,
    required this.goalId,
    required this.accountId,
    required this.cycle,
    required this.kind,
    required this.deltaMinor,
    required this.timestamp,
    required this.snapshotJson,
  });
  final String id, goalId;
  final String? accountId;
  final int cycle;
  final String kind;
  final int deltaMinor, timestamp;
  final String snapshotJson;

  List<Object?> get _fields => [
    id,
    goalId,
    accountId,
    cycle,
    kind,
    deltaMinor,
    timestamp,
    snapshotJson,
  ];
  @override
  bool operator ==(Object other) => other is GoalEvent && _eq(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

class GoalsSnapshot {
  const GoalsSnapshot({
    this.goals = const [],
    this.allocations = const [],
    this.events = const [],
    this.links = const [],
    this.options = const {},
    this.entries = const [],
    this.accounts = const [],
    this.groups = const [],
    this.balances = const {},
    this.loaded = false,
    this.error,
  });
  final List<Goal> goals;
  final List<GoalAllocation> allocations;
  final List<GoalEvent> events;

  /// Purchases, withdrawals and refunds linked to goals (F6), every cycle.
  final List<GoalLink> links;

  /// Per-goal options by goal id; a goal without a row has [GoalOptions.none].
  final Map<String, GoalOptions> options;

  /// Live ledger entries (not in the bin), for linked-entry details, suggestions and the card-payment hint.
  final List<Tx> entries;
  final List<Account> accounts;
  final List<AccountGroup> groups;
  final Map<String, int> balances;
  final bool loaded;
  final String? error;
}

/// One entry (or part of one) linked to a goal. Linking never changes the entry; it only records which
/// reservations it used. [sources] = reservation released per account at link time; a card purchase
/// instead keeps [holdMinor] of the reservation in [holdAccountId] as "waiting for card payment".
class GoalLink {
  const GoalLink({
    required this.id,
    required this.goalId,
    required this.cycle,
    required this.txId,
    required this.amountMinor,
    required this.role,
    this.sources = const {},
    this.holdAccountId,
    this.holdMinor = 0,
    this.rereservedMinor = 0,
    required this.createdAt,
    required this.updatedAt,
    this.revision = 0,
  });

  static const purchase = 'purchase', refund = 'refund', withdrawal = 'withdrawal';
  static const roles = [purchase, refund, withdrawal];

  final String id, goalId, txId, role;
  final int cycle, amountMinor, holdMinor, rereservedMinor, createdAt, updatedAt, revision;
  final Map<String, int> sources;
  final String? holdAccountId;

  /// Purchases and withdrawals add to "spent"; refunds take it back.
  bool get spends => role != refund;

  GoalLink copyWith({
    int? holdMinor,
    Object? holdAccountId = _absent,
    int? updatedAt,
    int? revision,
  }) => GoalLink(
    id: id,
    goalId: goalId,
    cycle: cycle,
    txId: txId,
    amountMinor: amountMinor,
    role: role,
    sources: sources,
    holdAccountId: holdAccountId == _absent ? this.holdAccountId : holdAccountId as String?,
    holdMinor: holdMinor ?? this.holdMinor,
    rereservedMinor: rereservedMinor,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    revision: revision ?? this.revision,
  );

  List<Object?> get _fields => [
    id,
    goalId,
    cycle,
    txId,
    amountMinor,
    role,
    _sortedSources,
    holdAccountId,
    holdMinor,
    rereservedMinor,
    createdAt,
    updatedAt,
    revision,
  ];
  String get _sortedSources =>
      (sources.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}=${e.value}').join(',');
  @override
  bool operator ==(Object other) => other is GoalLink && _eq(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

/// Optional per-goal settings (table `goal_options`): a note, purchase suggestions (D6) and the
/// emergency fund's refill-by date. Dates are ISO yyyy-MM-dd.
class GoalOptions {
  const GoalOptions({
    this.note = '',
    this.categoryIds = const [],
    this.tagIds = const [],
    this.from,
    this.to,
    this.refillBy,
  });
  static const none = GoalOptions();

  final String note;
  final List<String> categoryIds, tagIds;
  final String? from, to, refillBy;

  bool get isEmpty =>
      note.isEmpty && categoryIds.isEmpty && tagIds.isEmpty && from == null && to == null && refillBy == null;
  bool get suggests => categoryIds.isNotEmpty || tagIds.isNotEmpty;

  List<Object?> get _fields => [
    note,
    categoryIds.join(','),
    tagIds.join(','),
    from,
    to,
    refillBy,
  ];
  @override
  bool operator ==(Object other) => other is GoalOptions && _eq(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

bool _eq(List<Object?> a, List<Object?> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return a.length == b.length;
}
