import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';

/// Estimated charges for paper orders (PLAN D3). Real trades never use this: the user types the contract
/// note. Every figure is an ESTIMATE, dated, and editable per portfolio; the user can overwrite any order's
/// charges. Pure Dart.

/// Brokerage per executed order: a flat fee, or a percentage of the order value kept between [minPaise]
/// and [capPaise].
class BrokerageRule {
  const BrokerageRule.flat(this.flatPaise) : percent = null, capPaise = null, minPaise = 0;

  const BrokerageRule.percent(
    ExactDecimal this.percent, {
    required int this.capPaise,
    this.minPaise = 0,
  }) : flatPaise = 0;

  final int flatPaise;
  final ExactDecimal? percent;
  final int? capPaise;
  final int minPaise;

  int on(int valuePaise) {
    final pct = percent;
    if (pct == null) return flatPaise;
    final raw = ChargeTable.percentOf(valuePaise, pct);
    final floored = raw < minPaise ? minPaise : raw;
    return floored > capPaise! ? capPaise! : floored;
  }

  @override
  bool operator ==(Object other) =>
      other is BrokerageRule &&
      other.flatPaise == flatPaise &&
      other.percent == percent &&
      other.capPaise == capPaise &&
      other.minPaise == minPaise;
  @override
  int get hashCode => Object.hash(flatPaise, percent, capPaise, minPaise);
}

/// Rates for one kind of trade. Percentages are of the order value (for options, the premium).
class KindRates {
  KindRates({
    required this.brokerage,
    ExactDecimal? sttBuyPercent,
    ExactDecimal? sttSellPercent,
    ExactDecimal? sttExercisePercent,
    required this.exchangePercent,
    required this.sebiPercent,
    ExactDecimal? stampBuyPercent,
  }) : sttBuyPercent = sttBuyPercent ?? ExactDecimal.zero,
       sttSellPercent = sttSellPercent ?? ExactDecimal.zero,
       sttExercisePercent = sttExercisePercent ?? ExactDecimal.zero,
       stampBuyPercent = stampBuyPercent ?? ExactDecimal.zero;

  final BrokerageRule brokerage;
  final ExactDecimal sttBuyPercent, sttSellPercent, exchangePercent, sebiPercent, stampBuyPercent;

  /// Options only: STT on the settlement value of an exercised option, paid by the holder.
  final ExactDecimal sttExercisePercent;
}

/// One set of rates, in force from [from] until the next schedule starts.
class ChargeSchedule {
  ChargeSchedule({
    required this.from,
    required this.label,
    required this.gstPercent,
    required Map<TradeKind, KindRates> rates,
  }) : rates = Map.unmodifiable(rates) {
    if (!TradeKind.values.every(rates.containsKey)) {
      throw ArgumentError('A schedule needs rates for every kind of trade');
    }
  }

  final LocalDate from;
  final String label;

  /// GST on brokerage + exchange + SEBI charges.
  final ExactDecimal gstPercent;
  final Map<TradeKind, KindRates> rates;
}

class ChargeTable {
  ChargeTable(List<ChargeSchedule> schedules)
    : schedules = List.unmodifiable(
        <ChargeSchedule>[...schedules]..sort((a, b) => a.from.compareTo(b.from)),
      ) {
    if (schedules.isEmpty) {
      throw ArgumentError('A charge table needs at least one schedule');
    }
    if (this.schedules.map((s) => s.from).toSet().length != schedules.length) {
      throw ArgumentError('Two schedules start on the same day');
    }
  }

  final List<ChargeSchedule> schedules;

  /// The schedule in force on [day]; before the first schedule, the first one.
  ChargeSchedule scheduleOn(LocalDate day) {
    var current = schedules.first;
    for (final s in schedules) {
      if (s.from.isAfter(day)) break;
      current = s;
    }
    return current;
  }

  /// Estimated charges for [fill], split into parts. Expiry settlements carry no brokerage or exchange
  /// charges; an exercised option the user held pays STT on its settlement value.
  Charges estimate(Fill fill) {
    final schedule = scheduleOn(LocalDate.fromEpochMs(fill.at));
    final r = schedule.rates[fill.kind]!;
    final value = fill.valuePaise;
    final parts = <ChargePart, int>{};
    void put(ChargePart part, int paise) {
      if (paise > 0) parts[part] = paise;
    }

    if (fill.origin == FillOrigin.expiry) {
      if (fill.closeKind == CloseKind.exercise && fill.side == Side.sell) {
        put(ChargePart.stt, percentOf(value, r.sttExercisePercent));
      }
      return parts.isEmpty ? Charges.none : Charges.ofParts(parts);
    }
    final buy = fill.side == Side.buy;
    final brokerage = r.brokerage.on(value);
    final exchange = percentOf(value, r.exchangePercent);
    final sebi = percentOf(value, r.sebiPercent);
    put(ChargePart.brokerage, brokerage);
    put(
      ChargePart.stt,
      percentOf(value, buy ? r.sttBuyPercent : r.sttSellPercent),
    );
    put(ChargePart.exchange, exchange);
    put(ChargePart.sebi, sebi);
    if (buy) put(ChargePart.stamp, percentOf(value, r.stampBuyPercent));
    put(
      ChargePart.gst,
      percentOf(
        addExact(addExact(brokerage, exchange), sebi),
        schedule.gstPercent,
      ),
    );
    return parts.isEmpty ? Charges.none : Charges.ofParts(parts);
  }

  /// [percent]% of [paise], rounded half-up to a paisa.
  static int percentOf(int paise, ExactDecimal percent) {
    if (paise == 0 || percent.signum == 0) return 0;
    return (ExactDecimal.fromInt(paise) * percent)
        .divideToScale(ExactDecimal.fromInt(100), 0, Rounding.halfUp)
        .toIntExact();
  }

  /// Default estimate table: a Groww-style broker on NSE. Each paper trade is charged at the schedule in force
  /// on its trade date (owner decision 17 Nov 2026: dated rates).
  ///
  /// From 1 October 2024: brokerage equity 0.1% of the order, at least ₹5 and at most ₹20; F&O ₹20 per order.
  /// STT: delivery 0.1% both sides; intraday 0.025% on sells; futures 0.02% on sells; options 0.1% of premium
  /// on sells and 0.125% on exercise. NSE transaction charges: equity 0.00297%, futures 0.00173%, options
  /// 0.03503% (₹297 / ₹173 / ₹3,503 per crore each side). SEBI 0.0001%. Stamp duty on buys: delivery 0.015%, intraday 0.003%, futures
  /// 0.002%, options 0.003%. GST 18%. DP charges on delivery sells are not included.
  ///
  /// From 1 March 2026 (NSE circular NSE/FA/73061, 27 Feb 2026): NSE transaction charges equity 0.0030699%,
  /// futures 0.0018299%, options 0.0355299% (₹306.99 / ₹182.99 / ₹3,552.99 per crore each side), as the NSE IPFT
  /// contribution fell to ₹0.01 per crore. IPFT is not modelled in any schedule (₹10 / ₹10 / ₹50 per crore before;
  /// ₹0.01 after, which rounds to 0 paise below a ₹50 lakh order).
  ///
  /// From 1 April 2026 (Finance Act 2026; NSE circular NSE/FATAX/73524, 31 Mar 2026): STT on futures sells
  /// 0.05%, on options premium sold 0.15% and on exercised options 0.15%. Delivery and intraday STT and every
  /// other charge are carried over unchanged.
  static ChargeTable defaults() {
    ExactDecimal p(String s) => ExactDecimal.parse(s);
    final equityBrokerage = BrokerageRule.percent(
      p('0.1'),
      capPaise: 2000,
      minPaise: 500,
    );
    const fnoBrokerage = BrokerageRule.flat(2000);
    final sebi = p('0.0001');
    Map<TradeKind, KindRates> rates({
      required String equityExchange,
      required String futuresExchange,
      required String optionsExchange,
      required String futuresSttSell,
      required String optionsSttSell,
      required String optionsSttExercise,
    }) => {
      TradeKind.delivery: KindRates(
        brokerage: equityBrokerage,
        sttBuyPercent: p('0.1'),
        sttSellPercent: p('0.1'),
        exchangePercent: p(equityExchange),
        sebiPercent: sebi,
        stampBuyPercent: p('0.015'),
      ),
      TradeKind.intraday: KindRates(
        brokerage: equityBrokerage,
        sttSellPercent: p('0.025'),
        exchangePercent: p(equityExchange),
        sebiPercent: sebi,
        stampBuyPercent: p('0.003'),
      ),
      TradeKind.futures: KindRates(
        brokerage: fnoBrokerage,
        sttSellPercent: p(futuresSttSell),
        exchangePercent: p(futuresExchange),
        sebiPercent: sebi,
        stampBuyPercent: p('0.002'),
      ),
      TradeKind.options: KindRates(
        brokerage: fnoBrokerage,
        sttSellPercent: p(optionsSttSell),
        sttExercisePercent: p(optionsSttExercise),
        exchangePercent: p(optionsExchange),
        sebiPercent: sebi,
        stampBuyPercent: p('0.003'),
      ),
    };
    return ChargeTable([
      ChargeSchedule(
        from: LocalDate(2024, 10, 1),
        label: 'Estimate: Groww-style rates from 1 Oct 2024',
        gstPercent: p('18'),
        rates: rates(
          equityExchange: '0.00297',
          futuresExchange: '0.00173',
          optionsExchange: '0.03503',
          futuresSttSell: '0.02',
          optionsSttSell: '0.1',
          optionsSttExercise: '0.125',
        ),
      ),
      ChargeSchedule(
        from: LocalDate(2026, 3, 1),
        label: 'Estimate: Groww-style rates from 1 Mar 2026 (NSE charges)',
        gstPercent: p('18'),
        rates: rates(
          equityExchange: '0.0030699',
          futuresExchange: '0.0018299',
          optionsExchange: '0.0355299',
          futuresSttSell: '0.02',
          optionsSttSell: '0.1',
          optionsSttExercise: '0.125',
        ),
      ),
      ChargeSchedule(
        from: LocalDate(2026, 4, 1),
        label: 'Estimate: Groww-style rates from 1 Apr 2026 (Budget 2026 STT)',
        gstPercent: p('18'),
        rates: rates(
          equityExchange: '0.0030699',
          futuresExchange: '0.0018299',
          optionsExchange: '0.0355299',
          futuresSttSell: '0.05',
          optionsSttSell: '0.15',
          optionsSttExercise: '0.15',
        ),
      ),
    ]);
  }
}
