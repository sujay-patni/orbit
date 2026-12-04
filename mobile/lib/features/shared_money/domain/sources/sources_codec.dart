/// Strict portable codec for `shared_source_records` and the `sharedSources` backup module.
/// One JSON object per record, keyed `<kind>:<id>`. Unknown kinds or fields, missing fields and numeric
/// coercion are refused, so an older app never half-reads a newer backup.
///
/// 0.6 F4 shared accounts (backup v12): people are written without a source; 0.5 records (a person with a source,
/// identity links) are upgraded on read: each person becomes global and every link merges its people into one.
library;

import 'dart:convert';

import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';

abstract final class SourcesCodec {
  static const name = 'sharedSources';

  static Never _fail(String m) => throw FormatException(m);
  static Object? _get(Map<String, dynamic> o, String k) => o.containsKey(k) ? o[k] : _fail('Missing field $k.');
  static String _str(Map<String, dynamic> o, String k) {
    final v = _get(o, k);
    return v is String ? v : _fail('Invalid text field: $k');
  }

  static String? _strOrNull(Map<String, dynamic> o, String k) => _get(o, k) == null ? null : _str(o, k);
  static int _int(Map<String, dynamic> o, String k) {
    final v = _get(o, k);
    return v is int ? v : _fail('Invalid integer field: $k');
  }

  static int? _intOrNull(Map<String, dynamic> o, String k) => _get(o, k) == null ? null : _int(o, k);
  static bool _bool(Map<String, dynamic> o, String k) {
    final v = _get(o, k);
    return v is bool ? v : _fail('Invalid boolean field: $k');
  }

  static void _fields(Map<String, dynamic> o, String keys, {bool withId = true}) {
    final expected = {...keys.split(' '), 'kind', if (withId) 'id'};
    if (o.keys.length != expected.length || !o.keys.every(expected.contains)) {
      _fail('Missing or unsupported shared-source fields.');
    }
  }

  static Map<String, Object?> _imported(ImportedBill b) => {
    'externalId': b.externalId,
    'remoteVersion': b.remoteVersion,
    'billKind': b.kind.code,
    'title': b.title,
    'date': b.date,
    'currency': b.currency,
    'total': b.total,
    'paid': b.paid,
    'owed': b.owed,
    'counterpartyExternalId': b.counterpartyExternalId,
    'deleted': b.deleted,
    'payers': b.payers,
  };

  static ImportedBill _importedFrom(Object? raw) {
    final o = raw is Map<String, dynamic> ? raw : _fail('Invalid incoming bill.');
    const keys =
        'externalId remoteVersion billKind title date currency total paid owed counterpartyExternalId deleted payers';
    if (o.keys.length != keys.split(' ').length || !keys.split(' ').every(o.containsKey)) {
      _fail('Missing or unsupported shared-source fields.');
    }
    return ImportedBill(
      externalId: _str(o, 'externalId'),
      remoteVersion: _str(o, 'remoteVersion'),
      kind: BillKind.of(_str(o, 'billKind')),
      title: _str(o, 'title'),
      date: _int(o, 'date'),
      currency: _str(o, 'currency'),
      total: _int(o, 'total'),
      paid: _int(o, 'paid'),
      owed: _int(o, 'owed'),
      counterpartyExternalId: _strOrNull(o, 'counterpartyExternalId'),
      deleted: _bool(o, 'deleted'),
      payers: _int(o, 'payers'),
    );
  }

  static List<Map<String, Object?>> objects(SourcesSnapshot s) => [
    for (final b in s.bindings) {'kind': 'binding', 'id': b.kind.code, 'accountId': b.accountId},
    for (final c in s.counterparties)
      {
        'kind': 'counterparty',
        'id': c.id,
        'source': c.source?.code,
        'name': c.name,
        'group': c.group,
        'externalId': c.externalId,
        'archived': c.archived,
      },
    for (final b in s.bills)
      {
        'kind': 'bill',
        'id': b.id,
        'source': b.source.code,
        'externalId': b.externalId,
        'billKind': b.kind.code,
        'counterpartyId': b.counterpartyId,
        'title': b.title,
        'date': b.date,
        'currency': b.currency,
        'total': b.total,
        'paid': b.paid,
        'owed': b.owed,
        'revision': b.revision,
        'remoteVersion': b.remoteVersion,
        'privateDate': b.privateDate,
        'categoryId': b.categoryId,
        'bankAccountId': b.bankAccountId,
        'deleted': b.deleted,
      },
    for (final r in s.roles) {'kind': 'role', 'id': r.txId, 'billId': r.billId, 'role': r.role.code},
    for (final r in s.reviews)
      {
        'kind': 'review',
        'id': r.id,
        'reviewKind': r.kind.code,
        'state': r.state.code,
        'incoming': _imported(r.incoming),
      },
    for (final c in s.cutovers) {'kind': 'cutover', 'id': c.source.code, 'date': c.date},
    for (final t in s.tags) {'kind': 'tag', 'id': t.txId, 'counterpartyId': t.counterpartyId},
    // 0.6 F4 (portable backup v10).
    for (final m in s.members) {'kind': 'member', 'id': m.id, 'groupId': m.groupId, 'counterpartyId': m.counterpartyId},
    for (final x in s.splits)
      {
        'kind': 'split',
        'id': x.billId,
        'method': x.method.code,
        'payer': x.payer,
        'groupId': x.groupId,
        'participants': [
          for (final p in x.participants) {'who': p.who, 'input': p.input, 'share': p.share},
        ],
      },
    // 0.6 F4 shared accounts (portable backup v12).
    for (final a in s.assignments)
      {
        'kind': 'assignment',
        'id': a.id,
        'source': a.source.code,
        'counterpartyId': a.counterpartyId,
        'amount': a.amount,
        'currency': a.currency,
        'date': a.date,
        'note': a.note,
      },
  ];

  /// Record kinds that exist only from portable backup v10 (0.6 F4 groups and splits).
  static bool isF4Record(Map<String, dynamic> o) => o['kind'] == 'member' || o['kind'] == 'split';

  /// Records of the pre-release "With friends" ledger (backup v10–v11 only; removed in v12). Never restored.
  static bool isFriendsRecord(Map<String, dynamic> o) => switch (o['kind']) {
    'binding' || 'cutover' => o['id'] == 'friends',
    'counterparty' || 'bill' => o['source'] == 'friends',
    _ => false,
  };

  /// Record kinds and values that exist only from portable backup v12 (0.6 F4 shared accounts): assignments,
  /// `account:<id>` keys and people without a source.
  static bool isSharedAccountsRecord(Map<String, dynamic> o) {
    bool keyed(Object? v) => v is String && v.startsWith('account:');
    return switch (o['kind']) {
      'assignment' => true,
      'counterparty' => o['source'] == null || keyed(o['source']),
      'bill' => keyed(o['source']),
      'binding' || 'cutover' => keyed(o['id']),
      _ => false,
    };
  }

  static SplitShare _shareFrom(Object? raw) {
    final o = raw is Map<String, dynamic> ? raw : _fail('Invalid split participant.');
    if (o.keys.length != 3 || !o.containsKey('who') || !o.containsKey('input') || !o.containsKey('share')) {
      _fail('Missing or unsupported shared-source fields.');
    }
    return SplitShare(who: _strOrNull(o, 'who'), input: _int(o, 'input'), share: _int(o, 'share'));
  }

  static Map<String, String> encode(SourcesSnapshot s) {
    final list = objects(s);
    final rows = {for (final o in list) key(o): jsonEncode(o)};
    if (rows.length != list.length) _fail('Duplicate shared-source records.');
    return rows;
  }

  static String key(Map<String, dynamic> o) => '${_str(o, 'kind')}:${_str(o, 'id')}';

  /// Decode live records from before With friends was retired. The binding provides the original
  /// ledger account; source keys change without changing accounts, entries or bill identities.
  static SourcesSnapshot decodeStored(Map<String, String> rows) => _decode(rows, legacyFriends: true);

  static SourcesSnapshot decode(Map<String, String> rows) => _decode(rows);

  static SourcesSnapshot _decode(Map<String, String> rows, {bool legacyFriends = false}) {
    SourceKind? friends;
    SourceKind sourceKind(String code) {
      if (!legacyFriends || code != 'friends') return SourceKind.of(code);
      if (friends case final source?) return source;
      final binding = rows['binding:friends'];
      final raw = binding == null ? null : jsonDecode(binding);
      if (raw is! Map<String, dynamic> || raw['kind'] != 'binding' || raw['id'] != 'friends') {
        _fail('The With friends account binding is missing.');
      }
      final source = SourceKind.account(_str(raw, 'accountId'));
      friends = source;
      return source;
    }

    final bindings = <SourceBinding>[], parties = <Counterparty>[], links = <IdentityLink>[], bills = <SourceBill>[];
    final roles = <RoleLink>[], reviews = <ReviewItem>[], cutovers = <Cutover>[], tags = <EntryTag>[];
    final members = <GroupMember>[], splits = <BillSplit>[], assignments = <Assignment>[];
    for (final k in rows.keys.toList()..sort()) {
      final raw = jsonDecode(rows[k]!);
      final o = raw is Map<String, dynamic> ? raw : _fail('A shared-source record must be an object.');
      final id = _str(o, 'id');
      if (key(o) != k || id.trim().isEmpty) _fail('Shared-source record identity mismatch.');
      switch (_str(o, 'kind')) {
        case 'binding':
          _fields(o, 'accountId');
          bindings.add(SourceBinding(kind: sourceKind(id), accountId: _str(o, 'accountId')));
        case 'counterparty':
          _fields(o, 'source name group externalId archived');
          final group = _bool(o, 'group');
          final source = _strOrNull(o, 'source');
          if (group && source == null) _fail('A group must belong to a shared account.');
          if (source != null) sourceKind(source); // A 0.5 person's app must still be a known one.
          parties.add(
            Counterparty(
              id: id,
              // 0.5 people carried their app; 0.6 people are global.
              source: group ? sourceKind(source!) : null,
              name: _str(o, 'name'),
              group: group,
              externalId: _strOrNull(o, 'externalId'),
              archived: _bool(o, 'archived'),
            ),
          );
        case 'link':
          _fields(o, 'name counterpartyIds');
          final ids = _get(o, 'counterpartyIds');
          if (ids is! List || ids.any((e) => e is! String)) _fail('Invalid people link.');
          links.add(IdentityLink(id: id, name: _str(o, 'name'), counterpartyIds: ids.cast<String>().toList()));
        case 'bill':
          _fields(
            o,
            'source externalId billKind counterpartyId title date currency total paid owed revision remoteVersion '
            'privateDate categoryId bankAccountId deleted',
          );
          bills.add(
            SourceBill(
              id: id,
              source: sourceKind(_str(o, 'source')),
              externalId: _str(o, 'externalId'),
              kind: BillKind.of(_str(o, 'billKind')),
              counterpartyId: _strOrNull(o, 'counterpartyId'),
              title: _str(o, 'title'),
              date: _int(o, 'date'),
              currency: _str(o, 'currency'),
              total: _int(o, 'total'),
              paid: _int(o, 'paid'),
              owed: _int(o, 'owed'),
              revision: _int(o, 'revision'),
              remoteVersion: _strOrNull(o, 'remoteVersion'),
              privateDate: _intOrNull(o, 'privateDate'),
              categoryId: _strOrNull(o, 'categoryId'),
              bankAccountId: _strOrNull(o, 'bankAccountId'),
              deleted: _bool(o, 'deleted'),
            ),
          );
        case 'role':
          _fields(o, 'billId role');
          roles.add(RoleLink(txId: id, billId: _str(o, 'billId'), role: EntryRole.of(_str(o, 'role'))));
        case 'review':
          _fields(o, 'reviewKind state incoming');
          final incoming = _importedFrom(_get(o, 'incoming'));
          if (ReviewItem.idFor(incoming) != id) _fail('Review item identity mismatch.');
          reviews.add(
            ReviewItem(
              id: id,
              kind: ReviewKind.of(_str(o, 'reviewKind')),
              incoming: incoming,
              state: ReviewState.of(_str(o, 'state')),
            ),
          );
        case 'cutover':
          _fields(o, 'date');
          cutovers.add(Cutover(source: sourceKind(id), date: _int(o, 'date')));
        case 'tag':
          _fields(o, 'counterpartyId');
          tags.add(EntryTag(txId: id, counterpartyId: _str(o, 'counterpartyId')));
        case 'member':
          _fields(o, 'groupId counterpartyId');
          final member = GroupMember(groupId: _str(o, 'groupId'), counterpartyId: _str(o, 'counterpartyId'));
          if (member.id != id) _fail('Group member identity mismatch.');
          members.add(member);
        case 'split':
          _fields(o, 'method payer groupId participants');
          final list = _get(o, 'participants');
          if (list is! List || list.isEmpty) _fail('Invalid split participants.');
          splits.add(
            BillSplit(
              billId: id,
              method: SplitMethod.of(_str(o, 'method')),
              payer: _strOrNull(o, 'payer'),
              groupId: _strOrNull(o, 'groupId'),
              participants: List.unmodifiable(list.map(_shareFrom)),
            ),
          );
        case 'assignment':
          _fields(o, 'source counterpartyId amount currency date note');
          assignments.add(
            Assignment(
              id: id,
              source: sourceKind(_str(o, 'source')),
              counterpartyId: _str(o, 'counterpartyId'),
              amount: _int(o, 'amount'),
              currency: _str(o, 'currency'),
              date: _int(o, 'date'),
              note: _str(o, 'note'),
            ),
          );
        default:
          _fail('Unsupported shared-source record.');
      }
    }
    return _mergeLinks(
      SourcesSnapshot(
        bindings: bindings,
        counterparties: parties,
        bills: bills,
        roles: roles,
        reviews: reviews,
        cutovers: cutovers,
        tags: tags,
        members: members,
        splits: splits,
        assignments: assignments,
      ),
      links,
    );
  }

  /// 0.5 upgrade (PLAN §18.4): the people of each identity link become one global person ([mergePeople]).
  static SourcesSnapshot _mergeLinks(SourcesSnapshot s, List<IdentityLink> links) =>
      links.isEmpty ? s : mergePeople(s, [for (final l in links) (l.counterpartyIds, l.name)]);
}
