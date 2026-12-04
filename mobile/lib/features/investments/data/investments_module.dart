import 'dart:convert';

import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Strict portable codec: unknown kinds or fields, wrong types and duplicate
/// keys are rejected. Fields added after 0.4 are written only when set.
abstract final class InvestmentCodec {
  static const name = 'investments';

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

  static String? _nStr(Map<String, dynamic> o, String k) {
    if (!o.containsKey(k)) _fail('Missing $k');
    return o[k] == null ? null : _str(o, k);
  }

  static int? _nLong(Map<String, dynamic> o, String k) {
    if (!o.containsKey(k)) _fail('Missing $k');
    return o[k] == null ? null : _long(o, k);
  }

  static String? _optStr(Map<String, dynamic> o, String k) => o[k] == null ? null : _str(o, k);
  static int? _optLong(Map<String, dynamic> o, String k) => o[k] == null ? null : _long(o, k);

  static void _fields(Map<String, dynamic> o, String keys) {
    final expected = {...keys.split(' '), 'kind', 'id'};
    if (o.keys.length != expected.length || !o.keys.every(expected.contains)) {
      _fail('Missing or unsupported investment fields.');
    }
  }

  /// Like [_fields], but keys in [optional] may be absent (records written before they existed).
  static void _fieldsWith(Map<String, dynamic> o, String keys, String optional) {
    final required = {...keys.split(' '), 'kind', 'id'}, extra = optional.split(' ').toSet();
    if (!required.every(o.containsKey) || !o.keys.every((k) => required.contains(k) || extra.contains(k))) {
      _fail('Missing or unsupported investment fields.');
    }
  }

  static List<String> _strings(Map<String, dynamic> o, String k) {
    final a = _get(o, k);
    if (a is! List) _fail('Invalid list: $k');
    return [for (final v in a) v is String ? v : _fail('Invalid list item: $k')];
  }

  static E _enum<E extends Enum>(List<E> values, String Function(E) code, Map<String, dynamic> o, String k) {
    final s = _str(o, k);
    for (final v in values) {
      if (code(v) == s) return v;
    }
    _fail('No enum constant $s');
  }

  static String key(Map<String, dynamic> o) => '${_str(o, 'kind')}:${_str(o, 'id')}';

  static void _putIf(Map<String, Object?> m, String k, Object? v) {
    if (v != null) m[k] = v;
  }

  static Map<String, String> encode(InvestmentSnapshot s) {
    final objects = <Map<String, Object?>>[
      for (final p in s.platforms)
        {
            'kind': 'platform',
            'id': p.id,
            'name': p.name,
            'fundingAccountId': p.fundingAccountId,
            'stocksAccountId': p.stocksAccountId,
            'mfAccountId': p.mfAccountId,
            'ipoAccountId': p.ipoAccountId,
            'chargesCategoryId': p.chargesCategoryId,
            'gainCategoryId': p.gainCategoryId,
            'lossCategoryId': p.lossCategoryId,
          }
          ..addAll({if (p.otherAccountId != null) 'otherAccountId': p.otherAccountId})
          ..addAll({if (p.mfFundingAccountId != null) 'mfFundingAccountId': p.mfFundingAccountId}),
      for (final i in s.instruments)
        {
          'kind': 'instrument',
          'id': i.id,
          'platformId': i.platformId,
          'name': i.name,
          'assetKind': i.kind.code,
          'mode': i.mode.code,
        },
      for (final t in s.trades)
        () {
          final m = <String, Object?>{
            'kind': 'trade',
            'id': t.id,
            'instrumentId': t.instrumentId,
            'side': t.side.code,
            'at': t.at,
            'seq': t.seq,
            'quantity': t.quantity,
            'price': t.price,
            'grossPaise': t.grossPaise,
            'chargesPaise': t.chargesPaise,
            'brokerPnlPaise': t.brokerPnlPaise,
            'cashAccountId': t.cashAccountId,
            'origin': t.origin.code,
            'trashed': t.trashed,
            'legs': [
              for (final l in t.legs)
                {'role': l.role.code, 'txId': l.txId, if (l.allocatedPaise != null) 'allocatedPaise': l.allocatedPaise},
            ],
            'sipScheduleId': t.sipScheduleId,
            'sipDate': t.sipDate,
            'confirmed': t.confirmed,
            'ipoId': t.ipoId,
          };
          _putIf(m, 'brokerGrossPaise', t.brokerGrossPaise);
          _putIf(m, 'brokerChargesPaise', t.brokerChargesPaise);
          _putIf(m, 'brokerNetPnlPaise', t.brokerNetPnlPaise);
          return m;
        }(),
      for (final p in s.sips)
        {
          'kind': 'sip',
          'id': p.id,
          'instrumentId': p.instrumentId,
          'frequency': p.frequency.code,
          'start': p.start,
          'end': p.end,
          'amountPaise': p.amountPaise,
          'active': p.active,
          'skipped': p.skipped,
        },
      for (final a in s.ipos)
        {
          'kind': 'ipo',
          'id': a.id,
          'instrumentId': a.instrumentId,
          'fundingAccountId': a.fundingAccountId,
          'closed': a.closed,
          'events': [
            for (final e in a.events)
              {
                'id': e.id,
                'eventKind': e.kind.code,
                'at': e.at,
                'seq': e.seq,
                'amountPaise': e.amountPaise,
                'txId': e.txId,
                'tradeId': e.tradeId,
                if (e.pnlTxId != null) 'pnlTxId': e.pnlTxId,
                if (e.quantity != null) 'quantity': e.quantity,
              },
          ],
        },
      for (final c in s.conversions)
        {
          'kind': 'conversion',
          'id': c.id,
          'at': c.at,
          'platformId': c.platformId,
          'tradeIds': c.tradeIds,
          'instrumentIds': c.instrumentIds,
        },
    ];
    final rows = {for (final o in objects) key(o): jsonEncode(o)};
    if (rows.length != objects.length) _fail('Duplicate investment records.');
    return rows;
  }

  static InvestmentSnapshot decode(Map<String, String> rows) {
    final platforms = <Platform>[], instruments = <Instrument>[], trades = <Trade>[];
    final sips = <SipSchedule>[], ipos = <IpoApplication>[], conversions = <ConversionBatch>[];
    rows.forEach((k, json) {
      final raw = jsonDecode(json);
      final o = raw is Map<String, dynamic> ? raw : _fail('A JSONObject text must begin with {');
      if (key(o) != k) _fail('Investment record key mismatch.');
      switch (_str(o, 'kind')) {
        case 'platform':
          _fieldsWith(
            o,
            'name fundingAccountId stocksAccountId mfAccountId ipoAccountId chargesCategoryId gainCategoryId lossCategoryId',
            'otherAccountId mfFundingAccountId',
          );
          platforms.add(
            Platform(
              id: _str(o, 'id'),
              name: _str(o, 'name'),
              fundingAccountId: _nStr(o, 'fundingAccountId'),
              stocksAccountId: _nStr(o, 'stocksAccountId'),
              mfAccountId: _nStr(o, 'mfAccountId'),
              ipoAccountId: _nStr(o, 'ipoAccountId'),
              chargesCategoryId: _nStr(o, 'chargesCategoryId'),
              gainCategoryId: _nStr(o, 'gainCategoryId'),
              lossCategoryId: _nStr(o, 'lossCategoryId'),
              otherAccountId: _optStr(o, 'otherAccountId'),
              mfFundingAccountId: _optStr(o, 'mfFundingAccountId'),
            ),
          );
        case 'instrument':
          _fields(o, 'platformId name assetKind mode');
          instruments.add(
            Instrument(
              id: _str(o, 'id'),
              platformId: _str(o, 'platformId'),
              name: _str(o, 'name'),
              kind: _enum(AssetKind.values, (v) => v.code, o, 'assetKind'),
              mode: _enum(HoldingMode.values, (v) => v.code, o, 'mode'),
            ),
          );
        case 'trade':
          _fieldsWith(
            o,
            'instrumentId side at seq quantity price grossPaise chargesPaise brokerPnlPaise cashAccountId origin trashed legs',
            'sipScheduleId sipDate confirmed ipoId brokerGrossPaise brokerChargesPaise brokerNetPnlPaise',
          );
          final arr = _get(o, 'legs');
          if (arr is! List) _fail('Invalid legs');
          final legs = [
            for (final l in arr)
              () {
                if (l is! Map<String, dynamic>) _fail('Invalid leg');
                final keys = l.keys.toSet();
                final ok =
                    (keys.length == 2 && keys.containsAll(const {'role', 'txId'})) ||
                    (keys.length == 3 && keys.containsAll(const {'role', 'txId', 'allocatedPaise'}));
                if (!ok) _fail('Invalid leg fields');
                return LegLink(
                  _enum(PostingRole.values, (v) => v.code, l, 'role'),
                  _str(l, 'txId'),
                  _optLong(l, 'allocatedPaise'),
                );
              }(),
          ];
          trades.add(
            Trade(
              id: _str(o, 'id'),
              instrumentId: _str(o, 'instrumentId'),
              side: _enum(TradeSide.values, (v) => v.code, o, 'side'),
              at: _long(o, 'at'),
              seq: _long(o, 'seq'),
              quantity: _nStr(o, 'quantity'),
              price: _nStr(o, 'price'),
              grossPaise: _long(o, 'grossPaise'),
              chargesPaise: _long(o, 'chargesPaise'),
              brokerPnlPaise: _nLong(o, 'brokerPnlPaise'),
              cashAccountId: _str(o, 'cashAccountId'),
              origin: _enum(TradeOrigin.values, (v) => v.code, o, 'origin'),
              trashed: _bool(o, 'trashed'),
              legs: legs,
              sipScheduleId: _optStr(o, 'sipScheduleId'),
              sipDate: _optStr(o, 'sipDate'),
              confirmed: o.containsKey('confirmed') ? _bool(o, 'confirmed') : true,
              ipoId: _optStr(o, 'ipoId'),
              brokerGrossPaise: _optLong(o, 'brokerGrossPaise'),
              brokerChargesPaise: _optLong(o, 'brokerChargesPaise'),
              brokerNetPnlPaise: _optLong(o, 'brokerNetPnlPaise'),
            ),
          );
        case 'sip':
          _fields(o, 'instrumentId frequency start end amountPaise active skipped');
          sips.add(
            SipSchedule(
              id: _str(o, 'id'),
              instrumentId: _str(o, 'instrumentId'),
              frequency: _enum(SipFrequency.values, (v) => v.code, o, 'frequency'),
              start: _str(o, 'start'),
              end: _nStr(o, 'end'),
              amountPaise: _long(o, 'amountPaise'),
              active: _bool(o, 'active'),
              skipped: _strings(o, 'skipped'),
            ),
          );
        case 'ipo':
          _fields(o, 'instrumentId fundingAccountId closed events');
          final arr = _get(o, 'events');
          if (arr is! List) _fail('Invalid events');
          const required = {'id', 'eventKind', 'at', 'seq', 'amountPaise', 'txId', 'tradeId'};
          final events = [
            for (final e in arr)
              () {
                if (e is! Map<String, dynamic>) _fail('Invalid event');
                if (!required.every(e.containsKey) ||
                    !e.keys.every((k) => required.contains(k) || k == 'pnlTxId' || k == 'quantity')) {
                  _fail('Invalid event fields');
                }
                return IpoEvent(
                  id: _str(e, 'id'),
                  kind: _enum(IpoEventKind.values, (v) => v.code, e, 'eventKind'),
                  at: _long(e, 'at'),
                  seq: _long(e, 'seq'),
                  amountPaise: _long(e, 'amountPaise'),
                  txId: _nStr(e, 'txId'),
                  tradeId: _nStr(e, 'tradeId'),
                  pnlTxId: _optStr(e, 'pnlTxId'),
                  quantity: _optStr(e, 'quantity'),
                );
              }(),
          ];
          ipos.add(
            IpoApplication(
              id: _str(o, 'id'),
              instrumentId: _str(o, 'instrumentId'),
              fundingAccountId: _str(o, 'fundingAccountId'),
              closed: _bool(o, 'closed'),
              events: events,
            ),
          );
        case 'conversion':
          _fields(o, 'at platformId tradeIds instrumentIds');
          conversions.add(
            ConversionBatch(
              id: _str(o, 'id'),
              at: _long(o, 'at'),
              platformId: _str(o, 'platformId'),
              tradeIds: _strings(o, 'tradeIds'),
              instrumentIds: _strings(o, 'instrumentIds'),
            ),
          );
        default:
          _fail('Unknown investment record kind.');
      }
    });
    return InvestmentSnapshot(
      platforms: sortedByStable(platforms, (row) => row.id),
      instruments: sortedByStable(instruments, (row) => row.id),
      trades: sortedByStable(trades, (row) => row.id),
      sips: sortedByStable(sips, (row) => row.id),
      ipos: sortedByStable(ipos, (row) => row.id),
      conversions: sortedByStable(conversions, (row) => row.id),
    );
  }
}

/// Investment records in backups and restores.
class InvestmentsModule implements RestoreModuleRegistration {
  InvestmentsModule(this.db);
  final OrbitDatabase db;

  @override
  String get name => InvestmentCodec.name;

  @override
  Future<RestoreModuleSnapshot> capture() async =>
      RestoreModuleSnapshot(name, {for (final r in await db.select(db.investmentRecords).get()) r.recordKey: r.json});

  @override
  Future<void> replace(Map<String, String> rows) async {
    InvestmentCodec.decode(rows); // strict: a damaged section never half-replaces
    await db.delete(db.investmentRecords).go();
    await db.batch(
      (b) => b.insertAll(db.investmentRecords, [
        for (final e in rows.entries) InvestmentRecordRow(recordKey: e.key, json: e.value),
      ]),
    );
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    name: [for (final v in (await capture()).rows.values) jsonDecode(v) as Map<String, dynamic>],
  };

  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> records) {
    try {
      final rows = {for (final o in records) InvestmentCodec.key(o): jsonEncode(o)};
      if (rows.length != records.length) throw const FormatException('Duplicate investment records.');
      InvestmentCodec.decode(rows);
      return RestoreModuleSnapshot(InvestmentCodec.name, rows);
    } catch (_) {
      return _damaged;
    }
  }

  /// Blocking when the rows are damaged or don't match the incoming ledger (missing or changed trade entries).
  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      return InvestmentLedger.validate(InvestmentCodec.decode(module.rows), data).isEmpty
          ? const []
          : _damaged.findings;
    } catch (_) {
      return _damaged.findings;
    }
  }

  static const _damaged = RestoreModuleSnapshot(
    InvestmentCodec.name,
    {},
    findings: [
      Finding(
        'investments_integrity',
        Severity.blocking,
        InvestmentCodec.name,
        'The investments section is damaged or does not match the incoming ledger.',
        1,
        [],
      ),
    ],
  );
}
