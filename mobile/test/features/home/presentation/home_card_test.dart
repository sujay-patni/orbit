import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/home/presentation/home_card.dart';

String describe(HomeCardState s) => switch (s) {
  HomeCardLoading() => 'loading',
  HomeCardReady(:final lines) => 'ready ${lines.length}',
  HomeCardUnavailable(:final reason) => 'unavailable $reason',
  HomeCardNotSetUp(:final prompt) => 'not set up $prompt',
};

String value(HomeValue v) => switch (v) {
  HomeAmount(:final minor, :final currency) => '$minor $currency',
  HomeAmountRatio(:final minor, :final ofMinor, :final currency) => '$minor of $ofMinor $currency',
  HomePercent(:final percent) => '$percent%',
  HomeCount(:final count) => '$count',
};

String target(HomeTarget t) => switch (t) {
  PushRoute(:final route) => 'push $route',
  MoneyPage(:final page) => 'money $page',
  OpenTab(:final tab) => 'tab $tab',
};

void main() {
  test('the contract types build as plain data and switch exhaustively', () {
    final ready = HomeCardReady(
      asOf: LocalDate(2026, 11, 12),
      lines: const [
        HomeLine(
          label: 'Used',
          value: HomeAmount(minor: 1234500, currency: 'INR'),
        ),
        HomeLine(label: 'Of limit', value: HomePercent(80), tone: HomeTone.bad),
      ],
      attention: const [
        HomeAttention(
          id: 'budgets.over.food',
          text: 'Food budget is over by {amount}',
          amount: HomeAmount(minor: 50000, currency: 'INR'),
          severity: 2,
          target: PushRoute('budget'),
        ),
      ],
    );
    final source = HomeCardSource(
      id: 'budgets',
      title: 'Spending & budgets',
      open: const PushRoute('budget'),
      watch: (_) => ValueNotifier<HomeCardState>(ready),
    );
    expect(source.hasCard, isTrue);
    expect(source.practice, isFalse);
    expect(describe(ready), 'ready 2');
    expect(describe(const HomeCardLoading()), 'loading');
    expect(describe(const HomeCardUnavailable('Not available')), 'unavailable Not available');
    expect(
      describe(const HomeCardNotSetUp(prompt: 'Set a budget', target: OpenTab('money'))),
      'not set up Set a budget',
    );
    expect(ready.lines.map((l) => value(l.value!)), ['1234500 INR', '80%']);
    expect(value(const HomeCount(3)), '3');
    expect(value(const HomeAmountRatio(minor: 50, ofMinor: 100, currency: 'INR')), '50 of 100 INR');
    expect([const PushRoute('goals'), const MoneyPage('stats'), const OpenTab('investments')].map(target), [
      'push goals',
      'money stats',
      'tab investments',
    ]);
    const action = HomeQuickAction(
      id: 'goals.reserve',
      label: 'Reserve for a goal',
      icon: Icons.savings_outlined,
      target: PushRoute('goals'),
    );
    expect(target(action.target), 'push goals');
  });
}
