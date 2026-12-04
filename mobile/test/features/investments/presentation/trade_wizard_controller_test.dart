import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/presentation/trade_wizard/trade_wizard_controller.dart';

import '../fixture.dart';
import '../parity/trade_parity.dart';

void main() {
  var ids = 0;
  TradeWizardController wizard() => TradeWizardController(newId: () => 'new${ids++}', today: LocalDate(2026, 4, 1));

  /// Answers every step the way a person would for [step], replaying on [s].
  TradeDraft answer(InvestmentSnapshot s, ParityStep step) {
    final inst = s.instruments.firstWhere((i) => i.id == step.instrumentId);
    final w = wizard()
      ..chooseSide(step.side)
      ..chooseKind(inst.kind)
      ..choosePlatform(inst.platformId)
      ..chooseHolding(inst.id)
      ..day = step.day
      ..totalMode = step.actualMode
      ..cashAccountId = step.cashAccountId;
    if (inst.kind == AssetKind.mf && inst.mode == HoldingMode.units) {
      // D2: the fund's statement amount and its NAV; units are derived.
      final paise = InvestmentDecimal.grossPaise(ExactDecimal.parse(step.quantity), ExactDecimal.parse(step.price));
      final value = ExactDecimal.fromInt(paise).movePointLeft(2).toPlainString();
      w
        ..setFundInput(FundInput.nav)
        ..setText(TradeField.amount, value)
        ..setText(TradeField.price, step.price);
    } else {
      w
        ..setText(TradeField.quantity, step.quantity)
        ..setText(TradeField.price, step.price)
        ..setText(TradeField.amount, step.amount);
    }
    w
      ..setText(TradeField.charges, step.charges)
      ..setText(TradeField.pnl, step.pnl)
      ..setText(TradeField.note, step.note);
    final d = w.draft(s);
    expect(d.errors, isEmpty, reason: '${step.instrumentId} ${step.day}');
    expect(d.amountDiffers, isFalse);
    return d.draft!;
  }

  test('wizard answers give the 0.5 drafts and the same trades, entries, holdings and P/L', () {
    final fixture = Fixture();
    Book book = (parityStart(), parityData());
    final drafts = <TradeDraft>[];
    for (final step in paritySteps) {
      final d = answer(book.$1, step);
      drafts.add(d);
      book = fixture.apply(book, InvestmentLedger.planTrade(book.$1, book.$2, d, fixture.ids, 0));
    }
    expect(
      jsonDecode(jsonEncode(replayParity(drafts))),
      jsonDecode(File(parityFixturePath).readAsStringSync()),
    );
  });

  group('eligibility', () {
    final fixture = Fixture();
    final bought = fixture.trade(
      (parityStart(), parityData()),
      Fixture.units(TradeSide.buy, LocalDate(2026, 1, 5).startOfDayEpochMs, '40', '10'),
    );
    final s = bought.$1;

    test('Sell offers only kinds, platforms and holdings with something to sell', () {
      final w = wizard()..chooseSide(TradeSide.sell);
      final kinds = {for (final c in w.kindChoices(s)) c.value: c.disabledReason};
      expect(kinds, {AssetKind.stock: null, AssetKind.mf: 'Nothing to sell'});
      w
        ..chooseKind(AssetKind.stock)
        ..choosePlatform('p');
      expect(w.holdingChoices(s).map((h) => h.instrument.id), ['x']);
      expect(w.heldQuantity(s)?.toPlainString(), isNull);
      w.chooseHolding('x');
      expect(w.heldQuantity(s)?.toPlainString(), '40');
    });

    test('Buy shows Other (PF) only when a platform holds it; previously held after current', () {
      final w = wizard()..chooseSide(TradeSide.buy);
      expect(w.kindChoices(s).map((c) => c.value), AssetKind.values);
      expect(w.kindChoices(s).every((c) => c.enabled), isTrue);
      final noPf = s.copyWith(platforms: [Fixture.platform]);
      expect(w.kindChoices(noPf).map((c) => c.value), [AssetKind.stock, AssetKind.mf]);
      w
        ..chooseKind(AssetKind.mf)
        ..choosePlatform('p');
      expect(w.holdingChoices(s).map((h) => h.instrument.id), unorderedEquals(['u', 'f']));
    });

    test('platforms without the kind\'s account are not offered', () {
      const bank = Platform(id: 'b', name: 'Bank only', fundingAccountId: 'bank', stocksAccountId: 'stocks');
      final w = wizard()
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.mf);
      expect(w.platformChoices(s.copyWith(platforms: [...s.platforms, bank])).map((c) => c.value), ['p']);
    });
  });

  group('changing an answer clears what depends on it', () {
    final s = parityStart();
    TradeWizardController filled() => wizard()
      ..chooseSide(TradeSide.buy)
      ..chooseKind(AssetKind.stock)
      ..choosePlatform('p')
      ..chooseHolding('x')
      ..setText(TradeField.quantity, '3')
      ..setText(TradeField.price, '10');

    test('Buy↔Sell clears kind, platform, holding and details', () {
      final w = filled()
        ..goTo(TradeStep.side)
        ..chooseSide(TradeSide.sell);
      expect([w.kind, w.platformId, w.holdingId, w.text[TradeField.quantity]], [null, null, null, '']);
      expect(w.step, TradeStep.kind);
    });

    test('kind, platform and holding changes clear only later answers', () {
      final w = filled()
        ..goTo(TradeStep.kind)
        ..chooseKind(AssetKind.mf);
      expect([w.side, w.platformId, w.holdingId], [TradeSide.buy, null, null]);
      final v = filled()
        ..goTo(TradeStep.holding)
        ..chooseHolding('x');
      expect(v.text[TradeField.quantity], '3', reason: 'same answer keeps details');
      v
        ..goTo(TradeStep.holding)
        ..startNewHolding();
      expect(v.text[TradeField.quantity], '');
    });

    test('going back and forward keeps answers; back on step 1 closes', () {
      final w = filled();
      expect(w.back(), isTrue);
      expect(w.step, TradeStep.holding);
      w.chooseHolding('x');
      expect(w.draft(s).draft?.quantity?.toPlainString(), '3');
      final first = wizard();
      expect(first.back(), isFalse);
    });

    test('prefill from a holding opens on details and back walks to step 1', () {
      final w = wizard()..prefill(s, 'u', TradeSide.sell);
      expect(
        [w.step, w.side, w.kind, w.platformId, w.holdingId],
        [
          TradeStep.details,
          TradeSide.sell,
          AssetKind.mf,
          'p',
          'u',
        ],
      );
      var backs = 0;
      while (w.back()) {
        backs++;
      }
      expect(backs, 4);
      expect(w.step, TradeStep.side);
    });

    test('saved state restores step and answers', () {
      final w = filled()..cashAccountId = 'bank';
      final r = wizard()..restore(w.toMap());
      expect(r.toMap(), w.toMap());
    });
  });

  group('details', () {
    final fixture = Fixture();
    final book = fixture.trade((
      parityStart(),
      parityData(),
    ), Fixture.units(TradeSide.buy, LocalDate(2026, 1, 5).startOfDayEpochMs, '40', '10'));
    final s = book.$1;

    test('stocks need whole shares; over-selling is refused next to Shares', () {
      final w = wizard()
        ..chooseSide(TradeSide.sell)
        ..chooseKind(AssetKind.stock)
        ..choosePlatform('p')
        ..chooseHolding('x')
        ..setText(TradeField.quantity, '1.5')
        ..setText(TradeField.price, '10');
      expect(w.draft(s).errors[TradeField.quantity], 'Shares must be whole numbers');
      w.setText(TradeField.quantity, '41');
      expect(w.draft(s).errors[TradeField.quantity], 'More than you hold (40)');
      w.setText(TradeField.quantity, '40');
      expect(w.draft(s).errors, isEmpty);
    });

    test('a sale dated before the buy is refused by the ledger', () {
      final w = wizard()
        ..chooseSide(TradeSide.sell)
        ..chooseKind(AssetKind.stock)
        ..choosePlatform('p')
        ..chooseHolding('x')
        ..day = LocalDate(2026, 1, 1)
        ..setText(TradeField.quantity, '5')
        ..setText(TradeField.price, '10');
      final plan = w.plan(s, book.$2);
      expect(plan, isA<PlanFailed>());
      expect((plan! as PlanFailed).reason, contains('on this date'));
    });

    test('mutual fund units: amount + units derives NAV; a mismatch is flagged for confirmation', () {
      final w = wizard()
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.mf)
        ..choosePlatform('p')
        ..chooseHolding('u')
        ..setFundInput(FundInput.units)
        ..setText(TradeField.amount, '275')
        ..setText(TradeField.quantity, '5.5');
      var d = w.draft(s);
      expect([d.draft!.quantity!.toPlainString(), d.draft!.price!.toPlainString()], ['5.5', '50']);
      expect(d.amountDiffers, isFalse);
      w.setText(TradeField.quantity, '3');
      d = w.draft(s);
      expect(d.draft!.price!.toPlainString(), '91.6667');
      expect([d.enteredPaise, d.recordedPaise], [27500, 27500]);
      w
        ..setText(TradeField.amount, '1234.56')
        ..setText(TradeField.quantity, '1000');
      d = w.draft(s);
      expect(d.draft!.price!.toPlainString(), '1.2346');
      expect(d.amountDiffers, isTrue);
      expect([d.enteredPaise, d.recordedPaise], [123456, 123460]);
    });

    test('amount-only fund sale needs the broker P/L; charges and total modes', () {
      final w = wizard()
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.mf)
        ..choosePlatform('p')
        ..chooseHolding('f')
        ..setText(TradeField.amount, '1000')
        ..setText(TradeField.charges, 'x');
      expect(w.draft(s).errors[TradeField.charges], 'Enter the charges');
      w
        ..totalMode = true
        ..setText(TradeField.charges, '');
      expect(w.draft(s).errors[TradeField.charges], 'Enter the amount paid');
      final sell = wizard()
        ..chooseSide(TradeSide.sell)
        ..chooseKind(AssetKind.mf);
      expect(sell.kindChoices(s).firstWhere((c) => c.value == AssetKind.mf).enabled, isFalse);
      sell
        ..choosePlatform('p')
        ..holdingId = 'f'
        ..step = TradeStep.details
        ..setText(TradeField.amount, '10');
      expect(sell.draft(s).errors[TradeField.pnl], "Enter the broker's profit or loss");
    });

    test('a new holding is part of the draft, named and typed, with a stable id', () {
      final w = wizard()
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.mf)
        ..choosePlatform('p')
        ..startNewHolding();
      expect(w.confirmNewHolding(), isFalse);
      w
        ..setText(TradeField.newName, ' Index Fund ')
        ..setNewMode(HoldingMode.amount);
      expect(w.confirmNewHolding(), isTrue);
      w.setText(TradeField.amount, '500');
      final d = w.draft(s);
      expect(d.newInstrument?.name, 'Index Fund');
      expect(d.newInstrument?.mode, HoldingMode.amount);
      expect(d.draft!.instrumentId, d.newInstrument!.id);
      final plan = w.plan(s, book.$2);
      expect(plan, isA<PlanOk>(), reason: plan is PlanFailed ? plan.reason : null);
      expect(w.draft(s).newInstrument!.id, d.newInstrument!.id);
    });
  });

  group('platform preset from Investments home (0.6 F5 B2)', () {
    const second = Platform(id: 'b', name: 'Second', fundingAccountId: 'bank', stocksAccountId: 'stocks');
    final s = parityStart().copyWith(platforms: [...parityStart().platforms, second]);

    test('a preset platform that holds the kind answers the Platform step', () {
      final w = wizard()
        ..presetPlatformId = 'b'
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.stock, s);
      expect((w.step, w.platformId, w.platformPreset), (TradeStep.holding, 'b', true));
      // Back from Holding skips the step the preset answered.
      expect(w.back(), isTrue);
      expect(w.step, TradeStep.kind);
    });

    test("a kind the preset platform doesn't hold shows the list; changing kind clears the preset answer", () {
      final w = wizard()
        ..presetPlatformId = 'b'
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.stock, s);
      expect(w.platformId, 'b');
      w
        ..goTo(TradeStep.kind)
        ..chooseKind(AssetKind.mf, s);
      expect((w.step, w.platformId, w.platformPreset), (TradeStep.platform, null, false));
      expect(w.platformChoices(s).map((c) => c.value), ['p']);
    });

    test('asking for the Platform list drops the preset; Sell ignores a platform with nothing to sell', () {
      final w = wizard()
        ..presetPlatformId = 'b'
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.stock, s)
        ..goTo(TradeStep.platform);
      expect((w.presetPlatformId, w.step), (null, TradeStep.platform));
      final sell = wizard()
        ..presetPlatformId = 'b'
        ..chooseSide(TradeSide.sell)
        ..chooseKind(AssetKind.stock, s);
      expect((sell.step, sell.platformId), (TradeStep.platform, null));
    });

    test('the preset survives saved state', () {
      final w = wizard()
        ..presetPlatformId = 'b'
        ..chooseSide(TradeSide.buy)
        ..chooseKind(AssetKind.stock, s);
      final r = wizard()..restore(w.toMap());
      expect((r.presetPlatformId, r.platformId, r.platformPreset, r.step), ('b', 'b', true, TradeStep.holding));
    });
  });

  group('edit a recorded trade (0.6 F5 B1)', () {
    final d1 = LocalDate(2026, 10, 1), d2 = LocalDate(2026, 10, 3);
    final fixture = Fixture();
    final book = fixture.run([
      Fixture.units(TradeSide.buy, d1.startOfDayEpochMs, '10', '100', fee: 50),
      Fixture.units(TradeSide.sell, d2.startOfDayEpochMs, '5', '120'),
    ]);
    final buy = book.$1.trades.first, sale = book.$1.trades.last;

    test('prefillEdit answers and locks steps 1–4 and fills the details; an unchanged draft is the trade', () {
      final w = wizard();
      expect(w.prefillEdit(book.$1, book.$2, buy), isTrue);
      expect(
        (w.step, w.side, w.kind, w.platformId, w.holdingId),
        (TradeStep.details, TradeSide.buy, AssetKind.stock, 'p', 'x'),
      );
      expect(w.day, d1);
      expect(w.text[TradeField.quantity], '10');
      expect(w.text[TradeField.charges], '0.50');
      expect(w.text[TradeField.note], '');
      expect(TradeStep.values.where(w.locked), [TradeStep.side, TradeStep.kind, TradeStep.platform, TradeStep.holding]);
      w.goTo(TradeStep.kind);
      expect(w.step, TradeStep.details);
      final plan = w.plan(book.$1, book.$2) as PlanOk;
      expect(plan.trade, buy);
      expect(plan.upsertTxs, isEmpty);
      expect(plan.replanned, isEmpty);
    });

    test('Back from Details closes the edit; Review goes back to Details', () {
      final w = wizard()..prefillEdit(book.$1, book.$2, buy);
      w.step = TradeStep.review;
      expect(w.back(), isTrue);
      expect(w.step, TradeStep.details);
      expect(w.back(), isFalse);
    });

    test('the plan re-plans the later sale; saved state keeps the edit', () {
      final w = wizard()
        ..prefillEdit(book.$1, book.$2, buy)
        ..setText(TradeField.price, '130');
      final plan = w.plan(book.$1, book.$2) as PlanOk;
      expect(plan.replanned.single.sale.id, sale.id);
      final r = wizard()..restore(w.toMap());
      expect((r.editTradeId, r.editing, r.step), (buy.id, true, TradeStep.details));
      expect((r.plan(book.$1, book.$2) as PlanOk).replanned.single.afterPnlPaise, -5000);
    });

    test('editing a sale counts what it sold as held again', () {
      final w = wizard()..prefillEdit(book.$1, book.$2, sale);
      expect(w.heldQuantity(book.$1)?.toPlainString(), '10');
      w.setText(TradeField.quantity, '10');
      expect(w.draft(book.$1).errors, isEmpty);
      w.setText(TradeField.quantity, '11');
      expect(w.draft(book.$1).errors[TradeField.quantity], 'More than you hold (10)');
    });

    test('a mutual fund in units mode prefills amount and units that reproduce its NAV', () {
      final s = parityStart();
      final f = Fixture();
      final b = f.trade(
        (s, parityData()),
        TradeDraft(
          instrumentId: 'u',
          side: TradeSide.buy,
          at: d1.startOfDayEpochMs,
          quantity: ExactDecimal.parse('12.345'),
          price: ExactDecimal.parse('81.0123'),
        ),
      );
      final t = b.$1.trades.last;
      final w = wizard()..prefillEdit(b.$1, b.$2, t);
      final d = w.draft(b.$1);
      expect(d.errors, isEmpty);
      expect(InvestmentDecimal.canonical(d.draft!.quantity!), t.quantity);
      expect(InvestmentDecimal.canonical(d.draft!.price!), t.price);
      expect((w.plan(b.$1, b.$2) as PlanOk).upsertTxs, isEmpty);
    });
  });
}
