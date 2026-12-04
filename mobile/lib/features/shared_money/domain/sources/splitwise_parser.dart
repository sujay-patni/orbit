/// Splitwise JSON (API v3 responses, or the same JSON saved to a file) → [ImportedBill]s and counterparties.
///
/// Pure: no network, no clock. Amounts are converted exactly ("333.33" → 33333 paise; a third decimal is
/// refused, never rounded). Dates become the local calendar day. A bad expense becomes a [SplitwiseProblem]
/// instead of stopping the whole read; a bad response shape throws [FormatException].
library;

import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';

class SplitwiseParty {
  const SplitwiseParty({required this.externalId, required this.name, required this.group});

  /// `user:<id>` or `group:<id>`.
  final String externalId;
  final String name;
  final bool group;
  @override
  bool operator ==(Object other) =>
      other is SplitwiseParty && other.externalId == externalId && other.name == name && other.group == group;
  @override
  int get hashCode => Object.hash(externalId, name, group);
}

class SplitwiseProblem {
  const SplitwiseProblem(this.externalId, this.message);
  final String externalId, message;
  @override
  String toString() => 'Splitwise expense $externalId: $message';
}

class SplitwiseRead {
  const SplitwiseRead({required this.myUserId, required this.parties, required this.bills, required this.problems});
  final String myUserId;
  final List<SplitwiseParty> parties;
  final List<ImportedBill> bills;
  final List<SplitwiseProblem> problems;
}

abstract final class SplitwiseParser {
  /// Exact minor units. Throws [FormatException] on anything that is not a plain decimal with at most the
  /// two stored decimal places (Orbit stores hundredths for every currency; extra trailing zeros are fine).
  static int minor(String text, String currency) {
    final d = ExactDecimal.tryParse(text.trim());
    if (d == null || text.contains(RegExp('[eE]'))) throw FormatException('Not an amount', text);
    try {
      return d.movePointRight(2).toIntExact();
    } on ArithmeticException {
      throw FormatException('Amount cannot be stored exactly in $currency hundredths', text);
    }
  }

  /// Reads one full set of responses: `get_current_user`, `get_groups`, `get_friends` and every page of
  /// `get_expenses`. [groups] and [friends] may be null (file import of expenses only).
  static SplitwiseRead read({
    required Map<String, dynamic> currentUser,
    Map<String, dynamic>? groups,
    Map<String, dynamic>? friends,
    required List<Map<String, dynamic>> expensePages,
    Set<String> knownExpenseIds = const {},
  }) {
    final me = _id(_map(currentUser, 'user')['id'], 'user.id');
    final parties = <SplitwiseParty>[
      for (final g in _list(groups, 'groups'))
        if (_id(_obj(g)['id'], 'group.id') != '0')
          SplitwiseParty(
            externalId: 'group:${_id(_obj(g)['id'], 'group.id')}',
            name: _text(_obj(g)['name']),
            group: true,
          ),
      for (final f in _list(friends, 'friends'))
        SplitwiseParty(externalId: 'user:${_id(_obj(f)['id'], 'friend.id')}', name: _name(_obj(f)), group: false),
    ];
    final bills = <ImportedBill>[];
    final problems = <SplitwiseProblem>[];
    final seen = <String>{};
    for (final page in expensePages) {
      for (final raw in _list(page, 'expenses')) {
        var id = 'unknown';
        try {
          final e = _obj(raw);
          id = _id(e['id'], 'expense.id');
          if (seen.contains(id)) continue;
          final bill = expense(e, me, keepUninvolved: knownExpenseIds.contains(id));
          seen.add(id);
          if (bill != null) bills.add(bill);
        } on FormatException catch (x) {
          problems.add(SplitwiseProblem(id, x.message));
        }
      }
    }
    return SplitwiseRead(myUserId: me, parties: parties, bills: bills, problems: problems);
  }

  /// One expense from your side, or null when you are not part of it (neither paid nor owe).
  /// Keep known expenses even when a later edit removes you, so review can remove the old own share.
  static ImportedBill? expense(Map<String, dynamic> e, String myUserId, {bool keepUninvolved = false}) {
    final id = _id(e['id'], 'id');
    final currency = _text(e['currency_code']);
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) throw FormatException('Unknown currency "$currency"');
    final cost = minor(_text(e['cost']), currency);
    if (cost < 0) throw const FormatException('Negative cost');
    final users = e['users'] is List
        ? (e['users'] as List).map(_obj).toList()
        : throw const FormatException('No users');
    var paid = 0, owed = 0, payers = 0;
    var paidSum = BigInt.zero, owedSum = BigInt.zero;
    final userIds = <String>{};
    var mine = false;
    final creditors = <String>{}, debtors = <String>{}, others = <String>{};
    for (final u in users) {
      final uid = _id(u['user_id'] ?? (u['user'] is Map ? (u['user'] as Map)['id'] : null), 'users.user_id');
      if (!userIds.add(uid)) throw const FormatException('Duplicate participant');
      final p = minor(_text(u['paid_share']), currency);
      final o = minor(_text(u['owed_share']), currency);
      if (p < 0 || o < 0) throw const FormatException('Negative share');
      paidSum += BigInt.from(p);
      owedSum += BigInt.from(o);
      if (p > 0) payers++;
      if (uid == myUserId) {
        mine = true;
        paid += p;
        owed += o;
      } else if (p > 0 || o > 0) {
        others.add(uid);
        if (p > o) creditors.add(uid);
        if (o > p) debtors.add(uid);
      }
    }
    if (paidSum != BigInt.from(cost) || owedSum != BigInt.from(cost)) {
      throw const FormatException('Shares do not add up to the cost');
    }
    if (!keepUninvolved && (!mine || (paid == 0 && owed == 0))) return null;
    final group = e['group_id'];
    final groupId = group == null ? null : _id(group, 'group_id');
    final String? counterparty;
    if (groupId != null && groupId != '0') {
      counterparty = 'group:$groupId';
    } else {
      // Your debt is to whoever is owed; what you are owed comes from whoever owes. One such person = the counterparty.
      final side = paid < owed
          ? creditors
          : paid > owed
          ? debtors
          : others;
      counterparty = side.length == 1 ? 'user:${side.single}' : null;
    }
    final version = _text(e['updated_at']);
    _timestamp(version);
    return ImportedBill(
      externalId: id,
      remoteVersion: version,
      kind: e['payment'] == true ? BillKind.money : BillKind.bill,
      title: (e['description'] is String ? e['description'] as String : '').trim(),
      date: localDay(_text(e['date'])),
      currency: currency,
      total: cost,
      paid: paid,
      owed: owed,
      counterpartyExternalId: counterparty,
      deleted: e['deleted_at'] != null,
      payers: payers,
    );
  }

  /// ISO timestamp (Splitwise sends UTC, "2026-10-12T07:30:00Z") → local calendar day as epoch day.
  static int localDay(String iso) {
    return LocalDate.fromDateTime(_timestamp(iso).toLocal()).epochDay;
  }

  // DateTime.parse normalizes impossible dates (31 February → March). A source bill must never silently
  // move to another day, and an API timestamp without a zone must not depend on the importing phone.
  static DateTime _timestamp(String iso) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(Z|[+-](\d{2}):(\d{2}))$')
        .firstMatch(iso);
    if (m == null) throw const FormatException('Expected an ISO timestamp with a time zone');
    final parts = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    final wall = DateTime.utc(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]);
    if (wall.year != parts[0] ||
        wall.month != parts[1] ||
        wall.day != parts[2] ||
        wall.hour != parts[3] ||
        wall.minute != parts[4] ||
        wall.second != parts[5] ||
        (m.group(8) != null && (int.parse(m.group(8)!) > 23 || int.parse(m.group(9)!) > 59))) {
      throw const FormatException('Invalid calendar date or time');
    }
    final t = DateTime.tryParse(iso);
    if (t == null) throw const FormatException('Invalid timestamp');
    return t;
  }

  static Map<String, dynamic> _obj(Object? v) =>
      v is Map<String, dynamic> ? v : throw const FormatException('Expected an object');
  static Map<String, dynamic> _map(Map<String, dynamic> o, String k) => _obj(o[k]);
  static List<Object?> _list(Map<String, dynamic>? o, String k) {
    if (o == null) return const [];
    final v = o[k];
    return v is List ? v : throw FormatException('Expected a list "$k"');
  }

  static String _text(Object? v) => v is String ? v : throw const FormatException('Expected text');
  static String _id(Object? v, String what) => v is int
      ? '$v'
      : v is String && RegExp(r'^\d+$').hasMatch(v)
      ? v
      : throw FormatException('Bad $what');
  static String _name(Map<String, dynamic> f) =>
      [f['first_name'], f['last_name']].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).join(' ');
}
