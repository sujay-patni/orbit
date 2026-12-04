import 'dart:convert';

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/engine_codec.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';

sealed class TradingRecord {
  const TradingRecord();
  String get key;
  Map<String, Object?> toJson();
}

class TradingSetup extends TradingRecord {
  const TradingSetup({
    required this.id,
    required this.walletAccountId,
    required this.profitCategoryId,
    required this.lossCategoryId,
    required this.chargesCategoryId,
  });
  final String id, walletAccountId, profitCategoryId, lossCategoryId, chargesCategoryId;
  Set<String> get categoryIds => {profitCategoryId, lossCategoryId, chargesCategoryId};
  @override
  String get key => 'setup:$id';
  @override
  Map<String, Object?> toJson() => {
    'kind': 'setup',
    'id': id,
    'walletAccountId': walletAccountId,
    'profitCategoryId': profitCategoryId,
    'lossCategoryId': lossCategoryId,
    'chargesCategoryId': chargesCategoryId,
  };
}

class TradingFillRecord extends TradingRecord {
  const TradingFillRecord({
    required this.setupId,
    required this.fill,
    this.resultTxId,
    this.chargesTxId,
    this.note = '',
    this.deletedAt,
    this.deletedGrossPaise,
  });
  final String setupId, note;
  final int? deletedAt, deletedGrossPaise;
  bool get isDeleted => deletedAt != null;
  TradingFillRecord deleted(int at, int gross) => TradingFillRecord(
    setupId: setupId,
    fill: fill,
    resultTxId: resultTxId,
    chargesTxId: chargesTxId,
    note: note,
    deletedAt: at,
    deletedGrossPaise: gross,
  );
  TradingFillRecord active() =>
      TradingFillRecord(setupId: setupId, fill: fill, resultTxId: resultTxId, chargesTxId: chargesTxId, note: note);
  final Fill fill;
  final String? resultTxId, chargesTxId;
  String get id => fill.id;
  Set<String> get ownedTxIds => {?resultTxId, ?chargesTxId};
  @override
  String get key => 'fill:$id';
  @override
  Map<String, Object?> toJson() => {
    'kind': 'fill',
    'id': id,
    'setupId': setupId,
    ...EngineCodec.fill(fill),
    if (resultTxId != null) 'resultTxId': resultTxId,
    if (chargesTxId != null) 'chargesTxId': chargesTxId,
    'note': note,
    if (deletedAt != null) 'deletedAt': deletedAt,
    if (deletedGrossPaise != null) 'deletedGrossPaise': deletedGrossPaise,
  };
}

class TradingSnapshot {
  TradingSnapshot._(Map<String, TradingSetup> setups, Map<String, TradingFillRecord> fills)
    : setups = Map.unmodifiable(setups),
      fills = Map.unmodifiable(fills);
  static final empty = TradingSnapshot._({}, {});
  final Map<String, TradingSetup> setups;
  final Map<String, TradingFillRecord> fills;
  Iterable<TradingFillRecord> get activeFills => fills.values.where((r) => !r.isDeleted);
  Iterable<TradingFillRecord> get deletedFills => fills.values.where((r) => r.isDeleted);
  Iterable<TradingRecord> get records => [...setups.values, ...fills.values];
  MatchOk matched(String setupId) =>
      PositionMatcher.match(activeFills.where((r) => r.setupId == setupId).map((r) => r.fill)) as MatchOk;

  /// Profit/loss is posted gross on the closing fill. Every fill pays its own charges,
  /// so opening charges are never posted for a second time when a lot closes.
  Map<String, int> get grossByFill {
    final out = <String, int>{};
    for (final setup in setups.keys) {
      for (final c in matched(setup).closes) {
        out[c.closeFillId] = addExact(out[c.closeFillId] ?? 0, c.grossPaise);
      }
    }
    return out;
  }
}

/// Strict rows, including ownership shape and a whole-book FIFO replay.
abstract final class TradingCodec {
  static const moduleName = 'trading';
  static String encode(TradingRecord record) => jsonEncode(record.toJson());
  static TradingRecord decode(String json) => fromJson(EngineCodec.map(jsonDecode(json), 'trading record'));

  static TradingRecord fromJson(Map<String, Object?> row) {
    try {
      final kind = EngineCodec.str(row['kind'], 'kind');
      final id = EngineCodec.str(row['id'], 'id', maxLength: 64);
      if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) throw const FormatException('Invalid trading id');
      String str(String key) => EngineCodec.str(row[key], key);
      switch (kind) {
        case 'setup':
          EngineCodec.exactKeys(row, {
            'kind',
            'id',
            'walletAccountId',
            'profitCategoryId',
            'lossCategoryId',
            'chargesCategoryId',
          }, kind);
          final setup = TradingSetup(
            id: id,
            walletAccountId: str('walletAccountId'),
            profitCategoryId: str('profitCategoryId'),
            lossCategoryId: str('lossCategoryId'),
            chargesCategoryId: str('chargesCategoryId'),
          );
          if (setup.categoryIds.length != 3) throw const FormatException('Trading needs three distinct categories');
          return setup;
        case 'fill':
          final required = {'kind', 'id', 'setupId', 'note', ...EngineCodec.fillKeys}..remove('closeKind');
          EngineCodec.exactKeys(
            row,
            {...required, 'closeKind', 'resultTxId', 'chargesTxId', 'deletedAt', 'deletedGrossPaise'},
            kind,
            required: required,
          );
          if (row.containsKey('deletedAt') != row.containsKey('deletedGrossPaise')) {
            throw const FormatException('Incomplete trading deletion state');
          }
          final deletedAt = row.containsKey('deletedAt') ? EngineCodec.integer(row['deletedAt'], 'deletedAt') : null;
          if (deletedAt != null && deletedAt < 0) throw const FormatException('Invalid deleted time');
          final fill = EngineCodec.fillFrom(id, row);
          if (fill.contract.segment == Segment.equity && fill.product == Product.carry) {
            throw const FormatException('Delivery trades go in Holdings');
          }
          return TradingFillRecord(
            setupId: str('setupId'),
            fill: fill,
            resultTxId: row.containsKey('resultTxId') ? str('resultTxId') : null,
            chargesTxId: row.containsKey('chargesTxId') ? str('chargesTxId') : null,
            note: EngineCodec.str(row['note'], 'note', allowEmpty: true, maxLength: 2000),
            deletedAt: deletedAt,
            deletedGrossPaise: deletedAt != null
                ? EngineCodec.integer(row['deletedGrossPaise'], 'deleted gross')
                : null,
          );
        default:
          throw const FormatException('Unknown trading record kind');
      }
    } on ArgumentError {
      throw const FormatException('Invalid trading record');
    } on ArithmeticException {
      throw const FormatException('Trading amount is too large');
    } on OverflowError {
      throw const FormatException('Trading amount is too large');
    }
  }

  static TradingSnapshot decodeRows(Map<String, String> rows) {
    final records = <TradingRecord>[];
    for (final row in rows.entries) {
      final record = decode(row.value);
      if (record.key != row.key) throw const FormatException('Trading record key does not match');
      records.add(record);
    }
    return build(records);
  }

  static TradingSnapshot build(Iterable<TradingRecord> records) {
    final setups = <String, TradingSetup>{};
    final fills = <String, TradingFillRecord>{};
    final keys = <String>{};
    for (final raw in records) {
      final record = fromJson(raw.toJson());
      if (!keys.add(record.key)) throw const FormatException('Duplicate trading record');
      switch (record) {
        case TradingSetup():
          setups[record.id] = record;
        case TradingFillRecord():
          fills[record.id] = record;
      }
    }
    final owned = <String>{};
    for (final record in fills.values) {
      if (!setups.containsKey(record.setupId)) throw const FormatException('Trading setup is missing');
      for (final id in [record.resultTxId, record.chargesTxId].whereType<String>()) {
        if (!owned.add(id)) throw const FormatException('Trading entries cannot be shared by fills');
      }
    }
    final snapshot = TradingSnapshot._(setups, fills);
    try {
      for (final setup in setups.keys) {
        final result = PositionMatcher.match(
          fills.values.where((r) => !r.isDeleted && r.setupId == setup).map((r) => r.fill),
        );
        if (result is MatchInvalid) throw FormatException(result.reason);
      }
      final gross = snapshot.grossByFill;
      for (final amount in gross.values) {
        if (amount < 0) subtractExact(0, amount);
      }
      for (final record in fills.values) {
        if (record.isDeleted && record.deletedGrossPaise! < 0) subtractExact(0, record.deletedGrossPaise!);
        if ((record.resultTxId != null) !=
                ((record.isDeleted ? record.deletedGrossPaise! : (gross[record.id] ?? 0)) != 0) ||
            (record.chargesTxId != null) != (record.fill.charges.total != 0)) {
          throw const FormatException('Trading entry links do not match the fill');
        }
      }
      return snapshot;
    } on ArithmeticException {
      throw const FormatException('Trading amount is too large');
    } on OverflowError {
      throw const FormatException('Trading amount is too large');
    }
  }
}
