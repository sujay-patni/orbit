// Splitwise parsing from synthetic JSON fixtures (no network, no real account).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';

Map<String, dynamic> user(int id, String paid, String owed) => {'user_id': id, 'paid_share': paid, 'owed_share': owed};

Map<String, dynamic> expense(
  int id,
  List<Map<String, dynamic>> users, {
  String cost = '2400.0',
  int? group = 0,
  bool payment = false,
  String? deletedAt,
  String currency = 'INR',
  String date = '2026-10-12T06:00:00Z',
}) => {
  'id': id,
  'group_id': group,
  'description': ' Dinner ',
  'payment': payment,
  'cost': cost,
  'currency_code': currency,
  'date': date,
  'updated_at': '2026-10-12T07:00:00Z',
  'deleted_at': deletedAt,
  'users': users,
};

void main() {
  const me = 1;

  test('amounts convert exactly; a third decimal or an exponent is refused', () {
    expect(SplitwiseParser.minor('333.33', 'INR'), 33333);
    expect(SplitwiseParser.minor('25.0', 'INR'), 2500);
    expect(SplitwiseParser.minor('25.000', 'INR'), 2500);
    expect(SplitwiseParser.minor('100', 'JPY'), 10000); // Orbit stores hundredths for every currency.
    for (final bad in ['1.234', '1e3', '', 'abc', '12,5']) {
      expect(() => SplitwiseParser.minor(bad, 'INR'), throwsFormatException, reason: bad);
    }
    expect(SplitwiseParser.minor('100.5', 'JPY'), 10050);
  });

  test('example A: friend paid, split four ways, you owe your share to the payer', () {
    final b = SplitwiseParser.expense(
      expense(7, [
        user(2, '2400.0', '600.0'),
        user(me, '0.0', '600.0'),
        user(3, '0.0', '600.0'),
        user(4, '0.0', '600.0'),
      ]),
      '$me',
    )!;
    expect(b.kind, BillKind.bill);
    expect((b.total, b.paid, b.owed, b.net), (240000, 0, 60000, -60000));
    expect(b.counterpartyExternalId, 'user:2');
    expect(b.title, 'Dinner');
    expect(b.date, LocalDate(2026, 10, 12).epochDay);
  });

  test('you paid for several friends outside a group: counterparty left for you to choose', () {
    final b = SplitwiseParser.expense(
      expense(8, [user(me, '3000.0', '1000.0'), user(2, '0.0', '1000.0'), user(3, '0.0', '1000.0')], cost: '3000.0'),
      '$me',
    )!;
    expect((b.paid, b.owed, b.net), (300000, 100000, 200000));
    expect(b.counterpartyExternalId, isNull);
  });

  test('group bill: the group is the counterparty (D9); multi-payer counted exactly', () {
    final b = SplitwiseParser.expense(
      expense(
        9,
        [user(me, '1000.0', '1000.0'), user(2, '2000.0', '1000.0'), user(3, '0.0', '1000.0')],
        cost: '3000.0',
        group: 55,
      ),
      '$me',
    )!;
    expect(b.counterpartyExternalId, 'group:55');
    expect((b.paid, b.owed, b.payers), (100000, 100000, 2));
  });

  test('payments and deletions', () {
    final p = SplitwiseParser.expense(
      expense(10, [user(2, '600.0', '0.0'), user(me, '0.0', '600.0')], cost: '600.0', payment: true),
      '$me',
    )!;
    expect(p.kind, BillKind.money);
    expect((p.paid, p.owed), (0, 60000));
    expect(p.counterpartyExternalId, 'user:2');
    final d = SplitwiseParser.expense(
      expense(11, [user(2, '2400.0', '1200.0'), user(me, '0.0', '1200.0')], deletedAt: '2026-11-01T00:00:00Z'),
      '$me',
    )!;
    expect(d.deleted, isTrue);
  });

  test('a bill you are not part of is ignored', () {
    expect(
      SplitwiseParser.expense(expense(12, [user(2, '2400.0', '1200.0'), user(3, '0.0', '1200.0')]), '$me'),
      isNull,
    );
    expect(SplitwiseParser.expense(expense(13, [user(2, '2400.0', '2400.0'), user(me, '0.0', '0.0')]), '$me'), isNull);
  });

  test('a damaged expense becomes a problem; the rest of the read goes on; duplicates across pages are dropped', () {
    final good = expense(20, [user(2, '2400.0', '1200.0'), user(me, '0.0', '1200.0')]);
    final r = SplitwiseParser.read(
      currentUser: {
        'user': {'id': me},
      },
      groups: {
        'groups': [
          {'id': 0, 'name': 'Non-group expenses'},
          {'id': 55, 'name': 'Flat'},
        ],
      },
      friends: {
        'friends': [
          {'id': 2, 'first_name': 'Test', 'last_name': 'Friend'},
        ],
      },
      expensePages: [
        {
          'expenses': [
            good,
            expense(21, [user(2, '2400.0', '1000.0'), user(me, '0.0', '1200.0')]),
          ],
        },
        {
          'expenses': [
            good,
            expense(22, [user(2, '1.234', '0'), user(me, '0', '1.234')], cost: '1.234'),
          ],
        },
      ],
    );
    expect(r.myUserId, '1');
    expect(r.bills.map((b) => b.externalId), ['20']);
    expect(r.problems.map((p) => p.externalId), ['21', '22']);
    expect(r.parties, const [
      SplitwiseParty(externalId: 'group:55', name: 'Flat', group: true),
      SplitwiseParty(externalId: 'user:2', name: 'Test Friend', group: false),
    ]);
  });

  test('dates become the local calendar day', () {
    final t = DateTime.parse('2026-10-12T20:00:00Z').toLocal();
    expect(SplitwiseParser.localDay('2026-10-12T20:00:00Z'), LocalDate(t.year, t.month, t.day).epochDay);
    if (DateTime(2026, 10, 12).timeZoneOffset == const Duration(hours: 5, minutes: 30)) {
      expect(SplitwiseParser.localDay('2026-10-12T20:00:00Z'), LocalDate(2026, 10, 13).epochDay);
    }
    expect(() => SplitwiseParser.localDay('12/10/2026'), throwsFormatException);
  });

  test('a known bill edited to remove you still reaches review with a zero own share', () {
    final removed = expense(35, [user(2, '2400', '1200'), user(3, '0', '1200')]);
    final r = SplitwiseParser.read(
      currentUser: {
        'user': {'id': me},
      },
      expensePages: [
        {
          'expenses': [
            removed,
            expense(36, [user(2, '2400', '2400')]),
          ],
        },
      ],
      knownExpenseIds: {'35'},
    );
    expect(r.bills.single.externalId, '35');
    expect((r.bills.single.paid, r.bills.single.owed), (0, 0));
  });

  test('impossible days, times and timestamps without a zone are refused', () {
    for (final invalid in [
      '2026-02-30T00:00:00Z',
      '2026-13-12T00:00:00Z',
      '2026-10-12T24:00:00Z',
      '2026-10-12T12:60:00Z',
      '2026-10-12T12:00:00+05:99',
      '2026-10-12T12:00:00',
    ]) {
      expect(() => SplitwiseParser.localDay(invalid), throwsFormatException, reason: invalid);
    }
    const withOffset = '2026-10-12T23:30:00+05:30';
    expect(SplitwiseParser.localDay(withOffset), LocalDate.fromDateTime(DateTime.parse(withOffset).toLocal()).epochDay);
    final badVersion = expense(34, [user(2, '2400', '1200'), user(me, '0', '1200')])..['updated_at'] = 'bad';
    expect(() => SplitwiseParser.expense(badVersion, '$me'), throwsFormatException);
  });

  test('damaged expense shapes do not hide later good expenses', () {
    final good = expense(31, [user(2, '2400', '1200'), user(me, '0', '1200')]);
    final r = SplitwiseParser.read(
      currentUser: {
        'user': {'id': me},
      },
      expensePages: [
        {
          'expenses': [
            null,
            {'id': 'bad'},
            good,
          ],
        },
      ],
    );
    expect(r.problems, hasLength(2));
    expect(r.bills.single.externalId, '31');
  });

  test('duplicate participants and overflowing share sums are refused', () {
    expect(
      () => SplitwiseParser.expense(expense(32, [user(me, '1200', '1200'), user(me, '1200', '1200')]), '$me'),
      throwsFormatException,
    );
    expect(
      () => SplitwiseParser.expense(
        expense(33, [
          user(me, '92233720368547758.07', '0'),
          user(2, '92233720368547758.07', '0'),
          user(3, '0.03', '0.01'),
        ], cost: '0.01'),
        '$me',
      ),
      throwsFormatException,
    );
    expect(() => SplitwiseParser.minor('92233720368547758.08', 'INR'), throwsFormatException);
  });

  test('other currencies are kept as sent (review asks for the account amount)', () {
    final b = SplitwiseParser.expense(
      expense(30, [user(2, '90.0', '45.0'), user(me, '0.0', '45.0')], cost: '90.0', currency: 'EUR'),
      '$me',
    )!;
    expect((b.currency, b.owed), ('EUR', 4500));
  });
}
