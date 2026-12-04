import 'dart:convert';

import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/trading/trading.dart' show ChargeTable, Charges, EngineCodec, Fill;

/// Paper records (PLAN §5.3). Every row of `paper_records` is one record, keyed `kind:id`. Virtual money only;
/// nothing here refers to accounts, entries or categories.
sealed class PaperRecord {
  const PaperRecord();
  String get key;
  Map<String, Object?> toJson();
}

class PaperPortfolio extends PaperRecord {
  const PaperPortfolio({
    required this.id,
    required this.name,
    required this.kind,
    required this.startingCashPaise,
    required this.defaultMarginPercent,
    required this.createdAt,
    this.archived = false,
  });

  final String id, name;
  final PaperPortfolioKind kind;
  final int startingCashPaise;
  final ExactDecimal defaultMarginPercent;
  final int createdAt;
  final bool archived;

  static const maxName = 60;

  @override
  String get key => 'portfolio:$id';

  PaperPortfolio copyWith({String? name, bool? archived}) => PaperPortfolio(
    id: id,
    name: name ?? this.name,
    kind: kind,
    startingCashPaise: startingCashPaise,
    defaultMarginPercent: defaultMarginPercent,
    createdAt: createdAt,
    archived: archived ?? this.archived,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'portfolio',
    'id': id,
    'name': name,
    'type': kind.name,
    'startingCashPaise': startingCashPaise,
    'defaultMarginPercent': defaultMarginPercent.toPlainString(),
    'createdAt': createdAt,
    'archived': archived,
  };
}

/// Virtual cash added (positive) or withdrawn (negative).
class PaperCash extends PaperRecord {
  const PaperCash({
    required this.id,
    required this.portfolioId,
    required this.at,
    this.seq = 0,
    required this.amountPaise,
  });
  final String id, portfolioId;
  final int at, seq, amountPaise;

  @override
  String get key => 'cash:$id';

  PaperCashEvent get event => PaperCashEvent(id, at, amountPaise, seq: seq);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'cash',
    'id': id,
    'portfolioId': portfolioId,
    'at': at,
    'seq': seq,
    'amountPaise': amountPaise,
  };
}

/// A filled practice order. [fill] carries the charges used (estimate or the user's figure);
/// [estimatedCharges] is what the table estimated when the order was placed, kept to show "estimate" vs
/// "your figure". [marginPaise] is the margin the user typed (null = the portfolio's default %).
class PaperOrderRecord extends PaperRecord {
  const PaperOrderRecord({required this.portfolioId, required this.fill, this.estimatedCharges, this.marginPaise});
  final String portfolioId;
  final Fill fill;
  final Charges? estimatedCharges;
  final int? marginPaise;

  String get id => fill.id;
  bool get chargesOverridden => estimatedCharges != null && estimatedCharges != fill.charges;

  @override
  String get key => 'order:$id';

  PaperOrder get order => PaperOrder(fill, openingMarginPaise: marginPaise);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'order',
    'id': id,
    'portfolioId': portfolioId,
    ...EngineCodec.fill(fill),
    if (estimatedCharges != null) 'estimatedCharges': EngineCodec.charges(estimatedCharges!),
    if (marginPaise != null) 'marginPaise': marginPaise,
  };
}

/// The last price the user typed for a contract in a portfolio.
class PaperMark extends PaperRecord {
  PaperMark({required this.portfolioId, required this.contractKey, required this.price, required this.at});
  final String portfolioId, contractKey;
  final ExactDecimal price;
  final int at;

  @override
  String get key => 'mark:$portfolioId:$contractKey';

  @override
  Map<String, Object?> toJson() => {
    'kind': 'mark',
    'portfolioId': portfolioId,
    'contractKey': contractKey,
    'price': price.toPlainString(),
    'at': at,
  };
}

/// Journal of one practice position (id = the position id, the fill that opened it).
class PaperJournal extends PaperRecord {
  PaperJournal({
    required this.positionId,
    required this.portfolioId,
    this.plan = '',
    Set<String> tags = const {},
    this.review = '',
    required this.updatedAt,
  }) : tags = Set.unmodifiable(tags);

  final String positionId, portfolioId, plan, review;
  final Set<String> tags;
  final int updatedAt;

  static const maxText = 2000, maxTag = 40, maxTags = 10;

  bool get isEmpty => plan.isEmpty && review.isEmpty && tags.isEmpty;

  @override
  String get key => 'journal:$positionId';

  @override
  Map<String, Object?> toJson() => {
    'kind': 'journal',
    'positionId': positionId,
    'portfolioId': portfolioId,
    'plan': plan,
    'tags': (tags.toList()..sort()),
    'review': review,
    'updatedAt': updatedAt,
  };
}

/// Everything in `paper_records`, decoded and checked as a whole.
class PaperSnapshot {
  PaperSnapshot._(this.portfolios, this.cash, this.orders, this.marks, this.journals);

  static final empty = PaperSnapshot._(const {}, const {}, const {}, const {}, const {});

  final Map<String, PaperPortfolio> portfolios;
  final Map<String, PaperCash> cash;
  final Map<String, PaperOrderRecord> orders;
  final Map<String, PaperMark> marks;
  final Map<String, PaperJournal> journals;

  Iterable<PaperRecord> get records => [
    ...portfolios.values,
    ...cash.values,
    ...orders.values,
    ...marks.values,
    ...journals.values,
  ];

  List<PaperOrderRecord> ordersOf(String portfolioId) => [
    for (final o in orders.values)
      if (o.portfolioId == portfolioId) o,
  ];
  List<PaperCash> cashOf(String portfolioId) => [
    for (final c in cash.values)
      if (c.portfolioId == portfolioId) c,
  ];
  Map<String, ExactDecimal> marksOf(String portfolioId) => {
    for (final m in marks.values)
      if (m.portfolioId == portfolioId) m.contractKey: m.price,
  };
  Map<String, PaperMark> markRecordsOf(String portfolioId) => {
    for (final m in marks.values)
      if (m.portfolioId == portfolioId) m.contractKey: m,
  };

  /// Replays one portfolio. Never turns a refusal into empty cash.
  PaperResult evaluate(String portfolioId) {
    final p = portfolios[portfolioId];
    if (p == null) return const PaperRefused(null, 'Practice portfolio not found');
    return PaperEngine.evaluate(
      kind: p.kind,
      startingCashPaise: p.startingCashPaise,
      orders: [for (final o in ordersOf(portfolioId)) o.order],
      defaultMarginPercent: p.defaultMarginPercent,
      cashEvents: [for (final c in cashOf(portfolioId)) c.event],
    );
  }

  /// A copy with [put] records upserted and [remove] keys deleted, checked as a whole.
  PaperSnapshot change({Iterable<PaperRecord> put = const [], Iterable<String> remove = const []}) {
    final all = {for (final r in records) r.key: r};
    for (final k in remove) {
      all.remove(k);
    }
    for (final r in put) {
      all[r.key] = r;
    }
    return PaperCodec.build(all.values);
  }
}

/// Strict codec for `paper_records` rows and the `paper` backup section.
abstract final class PaperCodec {
  static const moduleName = 'paper';

  static String encode(PaperRecord r) => jsonEncode(r.toJson());

  static PaperRecord decode(String key, String json) {
    final Object? raw;
    try {
      raw = jsonDecode(json);
    } on FormatException {
      throw const FormatException('Practice record is not JSON');
    }
    final r = fromJson(raw);
    if (r.key != key) throw const FormatException('Practice record key does not match its row');
    return r;
  }

  static PaperRecord fromJson(Object? raw) {
    final m = EngineCodec.map(raw, 'practice record');
    switch (m['kind']) {
      case 'portfolio':
        EngineCodec.exactKeys(m, {
          'kind',
          'id',
          'name',
          'type',
          'startingCashPaise',
          'defaultMarginPercent',
          'createdAt',
          'archived',
        }, 'portfolio');
        final p = PaperPortfolio(
          id: _id(m['id']),
          name: EngineCodec.str(m['name'], 'portfolio name', maxLength: PaperPortfolio.maxName).trim(),
          kind: EngineCodec.enumOf(PaperPortfolioKind.values, m['type'], 'portfolio type'),
          startingCashPaise: EngineCodec.integer(m['startingCashPaise'], 'starting cash'),
          defaultMarginPercent: EngineCodec.decimal(m['defaultMarginPercent'], 'default margin'),
          createdAt: EngineCodec.integer(m['createdAt'], 'created time'),
          archived: EngineCodec.boolean(m['archived'], 'archived'),
        );
        if (p.name != m['name']) throw const FormatException('Portfolio name is not trimmed');
        if (p.startingCashPaise < 0) throw const FormatException('Negative starting cash');
        if (p.defaultMarginPercent > ExactDecimal.fromInt(100)) {
          throw const FormatException('Default margin above 100%');
        }
        return p;
      case 'cash':
        EngineCodec.exactKeys(m, {'kind', 'id', 'portfolioId', 'at', 'seq', 'amountPaise'}, 'cash');
        final c = PaperCash(
          id: _id(m['id']),
          portfolioId: _id(m['portfolioId']),
          at: EngineCodec.integer(m['at'], 'time'),
          seq: EngineCodec.integer(m['seq'], 'seq'),
          amountPaise: EngineCodec.integer(m['amountPaise'], 'amount'),
        );
        if (c.amountPaise == 0) throw const FormatException('Zero cash event');
        return c;
      case 'order':
        EngineCodec.exactKeys(
          m,
          {'kind', 'id', 'portfolioId', 'estimatedCharges', 'marginPaise', ...EngineCodec.fillKeys},
          'order',
          required: {'kind', 'id', 'portfolioId'},
        );
        final margin = m.containsKey('marginPaise') ? EngineCodec.integer(m['marginPaise'], 'margin') : null;
        if (margin != null && margin <= 0) throw const FormatException('Margin must be more than zero');
        return PaperOrderRecord(
          portfolioId: _id(m['portfolioId']),
          fill: EngineCodec.fillFrom(_id(m['id']), m),
          estimatedCharges: m.containsKey('estimatedCharges') ? EngineCodec.chargesFrom(m['estimatedCharges']) : null,
          marginPaise: margin,
        );
      case 'mark':
        EngineCodec.exactKeys(m, {'kind', 'portfolioId', 'contractKey', 'price', 'at'}, 'price');
        return PaperMark(
          portfolioId: _id(m['portfolioId']),
          contractKey: EngineCodec.str(m['contractKey'], 'contract'),
          price: EngineCodec.decimal(m['price'], 'price', allowZero: true),
          at: EngineCodec.integer(m['at'], 'time'),
        );
      case 'journal':
        EngineCodec.exactKeys(m, {
          'kind',
          'positionId',
          'portfolioId',
          'plan',
          'tags',
          'review',
          'updatedAt',
        }, 'journal');
        final tags = m['tags'];
        if (tags is! List || tags.length > PaperJournal.maxTags) throw const FormatException('Invalid tags');
        final tagSet = <String>{
          for (final t in tags) EngineCodec.str(t, 'tag', maxLength: PaperJournal.maxTag),
        };
        if (tagSet.length != tags.length) throw const FormatException('Duplicate tags');
        return PaperJournal(
          positionId: _id(m['positionId']),
          portfolioId: _id(m['portfolioId']),
          plan: EngineCodec.str(m['plan'], 'plan', allowEmpty: true, maxLength: PaperJournal.maxText),
          tags: tagSet,
          review: EngineCodec.str(m['review'], 'review', allowEmpty: true, maxLength: PaperJournal.maxText),
          updatedAt: EngineCodec.integer(m['updatedAt'], 'time'),
        );
      default:
        throw const FormatException('Unknown practice record');
    }
  }

  static String _id(Object? v) {
    final s = EngineCodec.str(v, 'id', maxLength: 64);
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(s)) throw const FormatException('Invalid id');
    return s;
  }

  /// Rows (key → json) to a snapshot; throws [FormatException] on any damaged row or broken reference.
  static PaperSnapshot decodeRows(Map<String, String> rows) =>
      build([for (final e in rows.entries) decode(e.key, e.value)]);

  /// Checks the records as a whole: unique keys, every reference to an existing portfolio, every portfolio
  /// replays without refusal. A damaged portfolio blocks the whole section (never shown as empty).
  static PaperSnapshot build(Iterable<PaperRecord> records) {
    final portfolios = <String, PaperPortfolio>{};
    final cash = <String, PaperCash>{};
    final orders = <String, PaperOrderRecord>{};
    final marks = <String, PaperMark>{};
    final journals = <String, PaperJournal>{};
    final keys = <String>{};
    final ids = <String>{};
    for (final r in records) {
      if (!keys.add(r.key)) throw FormatException('Duplicate practice record ${r.key}');
      switch (r) {
        case PaperPortfolio():
          portfolios[r.id] = r;
        case PaperCash():
          if (!ids.add(r.id)) throw FormatException('Duplicate practice id ${r.id}');
          cash[r.id] = r;
        case PaperOrderRecord():
          if (!ids.add(r.id)) throw FormatException('Duplicate practice id ${r.id}');
          orders[r.id] = r;
        case PaperMark():
          marks[r.key] = r;
        case PaperJournal():
          journals[r.positionId] = r;
      }
    }
    String portfolioOf(String id) {
      if (!portfolios.containsKey(id)) throw FormatException('Practice record refers to a missing portfolio $id');
      return id;
    }

    for (final r in [...cash.values, ...orders.values, ...marks.values, ...journals.values]) {
      portfolioOf(switch (r) {
        PaperCash(:final portfolioId) => portfolioId,
        PaperOrderRecord(:final portfolioId) => portfolioId,
        PaperMark(:final portfolioId) => portfolioId,
        PaperJournal(:final portfolioId) => portfolioId,
        PaperPortfolio() => throw StateError('unreachable'),
      });
    }
    final snapshot = PaperSnapshot._(
      Map.unmodifiable(portfolios),
      Map.unmodifiable(cash),
      Map.unmodifiable(orders),
      Map.unmodifiable(marks),
      Map.unmodifiable(journals),
    );
    for (final id in portfolios.keys) {
      final result = snapshot.evaluate(id);
      if (result is PaperRefused) throw PaperReplayRefused(id, result);
    }
    return snapshot;
  }

  /// The table used for new estimates. Per-portfolio editing of the table is not in this slice.
  static ChargeTable chargeTable() => ChargeTable.defaults();
}

/// A change that makes a portfolio impossible to replay (for example an order that needs more virtual
/// cash than is available at its time). [refusal] has the user-facing message.
class PaperReplayRefused extends FormatException {
  PaperReplayRefused(this.portfolioId, this.refusal)
    : super('Practice portfolio $portfolioId cannot be replayed: ${refusal.message}');
  final String portfolioId;
  final PaperRefused refusal;
}
