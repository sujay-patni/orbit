import 'dart:convert';

import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Strict portable codec. Unknown record kinds/fields and numeric coercion are rejected.
abstract final class SharedCodec {
  static const name = 'sharedExpenses';

  static Never _fail(String m) => throw FormatException(m);
  static Object? _get(Map<String, dynamic> o, String k) =>
      o.containsKey(k) ? o[k] : _fail('JSONObject["$k"] not found.');
  static String _str(Map<String, dynamic> o, String k) {
    final v = _get(o, k);
    return v is String ? v : _fail('Invalid text field: $k');
  }

  static int _long(Map<String, dynamic> o, String k) {
    final v = _get(o, k);
    return v is int ? v : _fail('Invalid integer field: $k');
  }

  static bool _bool(Map<String, dynamic> o, String k) {
    final v = _get(o, k);
    return v is bool ? v : _fail('Invalid boolean field: $k');
  }

  static String? _nullable(Map<String, dynamic> o, String k) {
    if (!o.containsKey(k)) _fail('Failed requirement.');
    return o[k] == null ? null : _str(o, k);
  }

  static void _fields(Map<String, dynamic> o, String keys) {
    final expected = {...keys.split(' '), 'kind', 'id'};
    if (o.keys.length != expected.length || !o.keys.every(expected.contains)) {
      _fail('Missing or unsupported shared-expense fields.');
    }
  }

  static Map<String, String> encode(SharedSnapshot s) {
    final objects = <Map<String, Object?>>[
      for (final p in s.parties)
        {'kind': 'party', 'id': p.id, 'name': p.name, 'partyKind': p.kind.code, 'archived': p.archived},
      for (final i in s.items)
        {
          'kind': 'item',
          'id': i.id,
          'title': i.title,
          'itemKind': i.kind.code,
          'date': i.date,
          'currency': i.currency,
          'total': i.total,
          'ownShare': i.ownShare,
          'payerPartyId': i.payerPartyId,
          'sourceTxId': i.sourceTxId,
          'categoryId': i.categoryId,
          'claimStatus': i.claimStatus.code,
          'dueDate': i.dueDate,
          'note': i.note,
          'tagId': i.tagId,
          'sourceCreatedHere': i.sourceCreatedHere,
        },
      for (final d in s.debts)
        {
          'kind': 'debt',
          'id': d.id,
          'itemId': d.itemId,
          'partyId': d.partyId,
          'direction': d.direction.code,
          'principal': d.principal,
        },
      for (final a in s.adjustments)
        {
          'kind': 'adjustment',
          'id': a.id,
          'debtId': a.debtId,
          'date': a.date,
          'adjustmentKind': a.kind.code,
          'amount': a.amount,
          'reversesId': a.reversesId,
        },
      for (final t in s.settlements)
        {
          'kind': 'settlement',
          'id': t.id,
          'txId': t.txId,
          'partyId': t.partyId,
          'direction': t.direction.code,
          'currency': t.currency,
          'date': t.date,
          'createdHere': t.createdHere,
        },
      for (final a in s.applications)
        {'kind': 'application', 'id': a.id, 'settlementId': a.settlementId, 'debtId': a.debtId, 'amount': a.amount},
    ];
    final rows = {for (final o in objects) key(o): jsonEncode(o)};
    if (rows.length != objects.length) _fail('Duplicate shared-expense records.');
    return rows;
  }

  static String key(Map<String, dynamic> o) => '${_str(o, 'kind')}:${_str(o, 'id')}';

  static SharedSnapshot decode(Map<String, String> rows) {
    final parties = <SharedParty>[], items = <SharedItem>[], debts = <SharedDebt>[];
    final adjustments = <SharedAdjustment>[], settlements = <SharedSettlement>[], applications = <SharedApplication>[];
    rows.forEach((k, json) {
      final raw = jsonDecode(json);
      final o = raw is Map<String, dynamic> ? raw : _fail('A JSONObject text must begin with {');
      if (key(o) != k || isBlank(_str(o, 'id'))) _fail('Shared-expense record identity mismatch.');
      final id = _str(o, 'id');
      switch (_str(o, 'kind')) {
        case 'party':
          _fields(o, 'name partyKind archived');
          parties.add(
            SharedParty(
              id: id,
              name: _str(o, 'name'),
              kind: enumFromCode(PartyKind.values, _str(o, 'partyKind'), (v) => v.code),
              archived: _bool(o, 'archived'),
            ),
          );
        case 'item':
          _fields(
            o,
            'title itemKind date currency total ownShare payerPartyId sourceTxId categoryId claimStatus dueDate note tagId sourceCreatedHere',
          );
          items.add(
            SharedItem(
              id: id,
              title: _str(o, 'title'),
              kind: enumFromCode(SharedKind.values, _str(o, 'itemKind'), (v) => v.code),
              date: _long(o, 'date'),
              currency: _str(o, 'currency'),
              total: _long(o, 'total'),
              ownShare: _long(o, 'ownShare'),
              payerPartyId: _nullable(o, 'payerPartyId'),
              sourceTxId: _nullable(o, 'sourceTxId'),
              categoryId: _nullable(o, 'categoryId'),
              claimStatus: enumFromCode(ClaimStatus.values, _str(o, 'claimStatus'), (v) => v.code),
              dueDate: o['dueDate'] == null ? null : _long(o, 'dueDate'),
              note: _str(o, 'note'),
              tagId: _nullable(o, 'tagId'),
              sourceCreatedHere: _bool(o, 'sourceCreatedHere'),
            ),
          );
        case 'debt':
          _fields(o, 'itemId partyId direction principal');
          debts.add(
            SharedDebt(
              id: id,
              itemId: _str(o, 'itemId'),
              partyId: _str(o, 'partyId'),
              direction: enumFromCode(DebtDirection.values, _str(o, 'direction'), (v) => v.code),
              principal: _long(o, 'principal'),
            ),
          );
        case 'adjustment':
          _fields(o, 'debtId date adjustmentKind amount reversesId');
          adjustments.add(
            SharedAdjustment(
              id: id,
              debtId: _str(o, 'debtId'),
              date: _long(o, 'date'),
              kind: enumFromCode(AdjustmentKind.values, _str(o, 'adjustmentKind'), (v) => v.code),
              amount: _long(o, 'amount'),
              reversesId: _nullable(o, 'reversesId'),
            ),
          );
        case 'settlement':
          _fields(o, 'txId partyId direction currency date createdHere');
          settlements.add(
            SharedSettlement(
              id: id,
              txId: _str(o, 'txId'),
              partyId: _str(o, 'partyId'),
              direction: enumFromCode(DebtDirection.values, _str(o, 'direction'), (v) => v.code),
              currency: _str(o, 'currency'),
              date: _long(o, 'date'),
              createdHere: _bool(o, 'createdHere'),
            ),
          );
        case 'application':
          _fields(o, 'settlementId debtId amount');
          applications.add(
            SharedApplication(
              id: id,
              settlementId: _str(o, 'settlementId'),
              debtId: _str(o, 'debtId'),
              amount: _long(o, 'amount'),
            ),
          );
        default:
          _fail('Unsupported shared-expense record.');
      }
    });
    return SharedSnapshot(
      parties: parties,
      items: items,
      debts: debts,
      adjustments: adjustments,
      settlements: settlements,
      applications: applications,
    );
  }
}

/// Validate engine rules and category/tag references against the given ledger.
void validateShared(SharedSnapshot s, OrbitData ledger, {Set<String> unavailable = const {}}) {
  SharedEngine.validate(s, ledger.txs, ledger.accounts, unavailableTxIds: unavailable);
  final categories = {for (final c in ledger.categories) c.id: c};
  final tags = {for (final t in ledger.tags) t.id};
  final ok = s.items.every(
    (i) =>
        (i.categoryId == null || categories[i.categoryId]?.type == TxType.expense) &&
        (i.tagId == null || tags.contains(i.tagId)),
  );
  if (!ok) throw const FormatException('A shared expense references a missing category or tag.');
}

/// Shared expenses as a restore module. The host calls capture/replace under
/// its boundary and transaction; [ledger] reads the core rows inside that same transaction.
class SharedModule implements RestoreModuleRegistration {
  SharedModule(this.db, {Future<OrbitData> Function()? ledger}) : _ledger = ledger ?? OrbitDao(db).snapshot;
  final OrbitDatabase db;
  final Future<OrbitData> Function() _ledger;

  @override
  String get name => SharedCodec.name;

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final rows = {for (final r in await db.select(db.sharedRecords).get()) r.recordKey: r.json};
    validateShared(SharedCodec.decode(rows), await _ledger());
    return RestoreModuleSnapshot(name, rows);
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    validateShared(SharedCodec.decode(rows), await _ledger());
    await db.delete(db.sharedRecords).go();
    await db.batch(
      (b) => b.insertAll(db.sharedRecords, [
        for (final e in rows.entries) SharedRecordRow(recordKey: e.key, json: e.value),
      ]),
    );
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    name: [for (final v in (await capture()).rows.values) jsonDecode(v) as Map<String, dynamic>],
  };

  /// Structural decode only; [staticFindings] checks the rows against the ledger they will sit beside.
  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> records) {
    try {
      final rows = {for (final o in records) SharedCodec.key(o): jsonEncode(o)};
      if (rows.length != records.length) throw const FormatException('Duplicate shared-expense records.');
      SharedCodec.decode(rows);
      return RestoreModuleSnapshot(SharedCodec.name, rows);
    } catch (_) {
      return _damaged;
    }
  }

  /// Blocking when the rows are damaged or point at entries/accounts missing from [data].
  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      validateShared(SharedCodec.decode(module.rows), data);
      return const [];
    } catch (_) {
      return _damaged.findings;
    }
  }

  static const _damaged = RestoreModuleSnapshot(
    SharedCodec.name,
    {},
    findings: [
      Finding(
        'shared_integrity',
        Severity.blocking,
        SharedCodec.name,
        'The shared expenses section is damaged or does not match the incoming ledger.',
        1,
        [],
      ),
    ],
  );
}
