import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  Map<String, dynamic> legacy() => {
    'app': 'orbit',
    'version': 2,
    'groups': [
      {'id': 'g', 'name': 'Bank', 'kind': 'bank', 'sortOrder': 0},
    ],
    'accounts': [
      {
        'id': 'a',
        'name': 'Account',
        'groupId': 'g',
        'currency': 'INR',
        'hidden': false,
        'sortOrder': 0,
      },
    ],
    'categories': <Object?>[],
    'txs': [
      {
        'id': 't',
        'type': 'expense',
        'date': 10,
        'accountId': 'a',
        'amount': -12345,
        'createdAt': 1,
        'updatedAt': 2,
      },
    ],
    'currencies': [
      {'code': 'INR', 'name': 'Rupee', 'symbol': '₹', 'rate': 1, 'main': true},
    ],
  };
  OrbitData read(Map<String, dynamic> o) => Backup.fromJson(jsonEncode(o));

  test(
    'old v2 backup preserves signed minor units and missing optional defaults',
    () {
      final data = read(legacy());
      expect(data.accounts.single.includeInTotals, isTrue);
      expect(data.accounts.single.transferAsExpense, isFalse);
      expect(data.txs.single.amount, -12345);
      expect(data.txs.single.note, '');
      expect(data.txs.single.feeId, isNull);
      expect(data.recurring, isEmpty);
      expect(data.bookmarks, isEmpty);
      expect(data.budgets, isEmpty);
      expect(data.tags, isEmpty);
      expect(data.memos, isEmpty);
      expect(data.settings, isNull);
      expect(Backup.modules(jsonEncode(legacy())), isEmpty);
      final hidden = legacy();
      ((hidden['accounts'] as List).single as Map<String, Object?>)['hidden'] = true;
      expect(read(hidden).accounts.single.includeInTotals, isFalse);
    },
  );
  test(
    'required arrays cannot disappear or turn into empty defaults on damage',
    () {
      for (final key in [
        'groups',
        'accounts',
        'categories',
        'txs',
        'currencies',
      ]) {
        expect(() => read(legacy()..remove(key)), throwsException, reason: key);
      }
      for (final key in [
        'groups',
        'accounts',
        'categories',
        'txs',
        'currencies',
        'recurring',
        'bookmarks',
        'budgets',
        'tags',
        'memos',
      ]) {
        for (final damaged in [
          null,
          1,
          <Object?, Object?>{},
          '[]',
          [null],
        ]) {
          expect(
            () => read(legacy()..[key] = damaged),
            throwsException,
            reason: '$key = $damaged',
          );
        }
      }
    },
  );
  test(
    'versions are exact Ints from 2 through 12 and app identity is required',
    () {
      for (final v in [null, '6', 6.0, 1, 13, -1, 2147483648]) {
        expect(
          () => read(legacy()..['version'] = v),
          throwsException,
          reason: '$v',
        );
      }
      for (final v in [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]) {
        expect(read(legacy()..['version'] = v).txs.single.amount, -12345);
      }
      expect(() => read(legacy()..remove('version')), throwsException);
      expect(() => read(legacy()..['app'] = 'other'), throwsException);
    },
  );
  test('unsupported or malformed modules block reading', () {
    expect(() => read(legacy()..['modules'] = {'future': <Object?>[]}), throwsException);
    for (final value in [
      null,
      <Object?>[],
      {'goals': null},
      {'goals': <Object?, Object?>{}},
      {
        'goals': [1],
      },
    ]) {
      expect(() => read(legacy()..['modules'] = value), throwsException);
    }
    final text = jsonEncode(
      legacy()
        ..['modules'] = {
          'goals': [
            {'id': 'g'},
          ],
          'investments': <Object?>[],
        },
    );
    expect(Backup.modules(text), {
      'goals': [
        {'id': 'g'},
      ],
      'investments': <Object?>[],
    });
  });
  test(
    'transaction JSON uses exact historical names and omits nullable fields',
    () {
      const t = Tx(
        id: 'x',
        type: TxType.transfer,
        date: 123,
        accountId: 'a',
        toAccountId: 'b',
        amount: 9223372036854775807,
        toAmount: 77,
        categoryId: 'c',
        note: 'n',
        description: 'd',
        currency: 'USD',
        originalAmount: 1.25,
        recurringId: 'r',
        createdAt: 2,
        updatedAt: 3,
        tags: 'tag',
        splitId: 's',
        splitPart: 1,
        splitTotal: 4,
        feeId: 'f',
      );
      expect(Backup.txJson(t), {
        'id': 'x',
        'type': 'transfer',
        'date': 123,
        'accountId': 'a',
        'toAccountId': 'b',
        'amount': 9223372036854775807,
        'toAmount': 77,
        'categoryId': 'c',
        'note': 'n',
        'description': 'd',
        'currency': 'USD',
        'originalAmount': 1.25,
        'recurringId': 'r',
        'createdAt': 2,
        'updatedAt': 3,
        'tags': 'tag',
        'splitId': 's',
        'splitPart': 1,
        'splitTotal': 4,
        'feeId': 'f',
      });
      expect(Backup.txFrom(jsonDecode(jsonEncode(Backup.txJson(t))) as JsonRow), t);
      final old = read(legacy()).txs.single;
      expect(Backup.txJson(old).containsKey('toAccountId'), isFalse);
      expect(Backup.txJson(old).containsKey('originalAmount'), isFalse);
      expect(
        () => Backup.txFrom({...Backup.txJson(old), 'originalAmount': null}),
        throwsException,
      );
    },
  );
  test('portable settings retain old keys and exclude device layout', () {
    final settings = const Settings().copyWith(
      monthStartDay: 31,
      monthStartWeekend: Settings.weekendNextMonday,
      weekStart: 7,
      cardDisplay: Settings.cardLumpSum,
      repeatTiming: Settings.repeatFirstOfMonth,
      carryOver: true,
      autocomplete: false,
      showDescription: false,
      swipeChangesPeriod: false,
      inputFromAmount: true,
      subcategories: false,
      startInCalendar: true,
      accountPickerGrouped: false,
    );
    final row = Backup.settingsJson(settings);
    expect(row['swipe'], isFalse);
    expect(row.containsKey('swipeChangesPeriod'), isFalse);
    expect(row.containsKey('accountPickerGrouped'), isFalse);
    expect(
      Backup.settingsFrom(row),
      settings.copyWith(accountPickerGrouped: true),
    );
    expect(Backup.settingsFrom({}), const Settings());
    expect(() => Backup.settingsFrom({'weekStart': 0}), throwsException);
    expect(() => read(legacy()..['settings'] = <Object?>[]), throwsException);
    expect(read(legacy()..['settings'] = null).settings, isNull);
  });
  test('Home layout travels in backups only when set (F7, D1 = B)', () {
    // Default layout: the key is absent, so existing backup text is unchanged.
    expect(Backup.settingsJson(const Settings()).containsKey('homeLayout'), isFalse);
    const layout = '{"v":1,"cards":["people","budgets"],"hidden":["people"]}';
    final row = Backup.settingsJson(const Settings(homeLayout: layout));
    expect(row['homeLayout'], layout);
    expect(Backup.settingsFrom(row).homeLayout, layout);
    // Missing or non-text values restore the default layout; the restore itself still succeeds.
    expect(Backup.settingsFrom({}).homeLayout, '');
    expect(Backup.settingsFrom({'homeLayout': 7}).homeLayout, '');
    expect(Backup.settingsFrom({'homeLayout': '{broken'}).homeLayout, '{broken');
  });
  test('legacy JSONObject numeric and boolean coercions remain compatible', () {
    final o = legacy();
    final account = Map<String, dynamic>.from((o['accounts'] as List).single as Map<dynamic, dynamic>);
    o['accounts'] = [account];
    account['hidden'] = 'TRUE';
    account['sortOrder'] = 4294967297;
    account['note'] = null;
    final t = Map<String, dynamic>.from((o['txs'] as List).single as Map<dynamic, dynamic>);
    o['txs'] = [t];
    t['amount'] = '12.75';
    t['date'] = 10.9;
    t['note'] = null;
    final data = read(o);
    expect(data.accounts.single.hidden, isTrue);
    expect(data.accounts.single.sortOrder, 1);
    expect(data.accounts.single.note, isNull);
    expect(data.txs.single.amount, 12);
    expect(data.txs.single.date, 10);
    expect(data.txs.single.note, 'null');
  });
  test('all core rows and module payloads survive a v12 interchange', () {
    final seed = read(legacy());
    final data = seed.copyWith(
      recurring: [
        const Recurring(
          id: 'r',
          type: TxType.expense,
          accountId: 'a',
          amount: 100,
          frequency: 'monthly',
          nextDate: 9,
          endDate: 1000,
          currency: 'USD',
          tags: 'trip',
        ),
      ],
      bookmarks: [
        const Bookmark(
          id: 'b',
          type: TxType.expense,
          accountId: null,
          amount: null,
          note: 'later',
          sortOrder: 1,
        ),
      ],
      budgets: [
        const Budget(
          id: 'budget',
          categoryId: null,
          amount: 1234,
          sortOrder: 0,
          periods: '202611:4567',
        ),
      ],
      tags: [const Tag(id: 'tag', name: 'Trip', sortOrder: 1)],
      memos: [const Memo(id: 'm', date: 456, text: 'Synthetic', pinned: true)],
    );
    final text = Backup.toJson(
      data,
      const Settings(),
      modules: {
        'goals': [
          {'id': 'g', 'amount': 50},
        ],
      },
      exportedAt: 123,
    );
    final o = jsonDecode(text) as Map<String, dynamic>;
    expect(o['version'], 12);
    expect(o['exportedAt'], 123);
    expect(((o['bookmarks'] as List).single as Map<String, Object?>).containsKey('amount'), isFalse);
    final result = Backup.fromJson(text);
    expect(result.groups, data.groups);
    expect(result.accounts, data.accounts);
    expect(result.txs, data.txs);
    expect(result.recurring, data.recurring);
    expect(result.currencies, data.currencies);
    expect(result.bookmarks, data.bookmarks);
    expect(result.budgets, data.budgets);
    expect(result.tags, data.tags);
    expect(result.memos, data.memos);
    expect(result.settings, const Settings());
    expect(Backup.modules(text), {
      'goals': [
        {'id': 'g', 'amount': 50},
      ],
    });
  });
}
