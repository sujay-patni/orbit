// Synthetic Splitwise API for F5 tests: no network, no real key, no real people.
import 'dart:convert';
import 'dart:typed_data';

import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_client.dart';

const fakeKey = 'synthetic-test-key';

/// One synthetic expense: I (user 1) owe [owed] of [cost] that friend 7 paid, unless [iPaid].
Map<String, dynamic> fakeExpense(
  String id, {
  String updated = '2026-11-10T08:00:00Z',
  String cost = '2400.00',
  String owed = '600.00',
  bool iPaid = false,
  bool deleted = false,
}) {
  final total = double.parse(cost), mine = double.parse(owed);
  String fmt(double v) => v.toStringAsFixed(2);
  return {
    'id': int.parse(id),
    'description': 'Synthetic $id',
    'cost': cost,
    'currency_code': 'INR',
    'date': '2026-11-02T07:30:00Z',
    'updated_at': updated,
    'deleted_at': deleted ? updated : null,
    'payment': false,
    'group_id': null,
    'users': [
      {'user_id': 1, 'paid_share': iPaid ? cost : '0.00', 'owed_share': owed},
      {'user_id': 7, 'paid_share': iPaid ? '0.00' : cost, 'owed_share': fmt(total - mine)},
    ],
  };
}

/// Answers like Splitwise v3 from in-memory lists; records every call.
class FakeSplitwise implements SplitwiseTransport {
  FakeSplitwise({List<Map<String, dynamic>>? expenses}) : expenses = expenses ?? [];
  List<Map<String, dynamic>> expenses;
  final calls = <Uri>[];
  final keys = <String>[];
  int status = 200;

  /// Friend A's overall balance as Splitwise reports it (negative = you owe).
  String friendBalance = '-600.0';
  String? rawBody;
  Exception? fail;

  @override
  Future<SplitwiseResponse> get(Uri uri, String apiKey) async {
    calls.add(uri);
    keys.add(apiKey);
    if (fail != null) throw fail!;
    if (rawBody != null || status != 200) return SplitwiseResponse(status, rawBody ?? '{}');
    final path = uri.pathSegments.last;
    final body = switch (path) {
      'get_current_user' => {
        'user': {'id': 1, 'first_name': 'Me'},
      },
      'get_groups' => {
        'groups': [
          {'id': 0, 'name': 'Non-group expenses'},
        ],
      },
      'get_friends' => {
        'friends': [
          {
            'id': 7,
            'first_name': 'Friend',
            'last_name': 'A',
            'balance': [
              {'currency_code': 'INR', 'amount': friendBalance},
            ],
          },
        ],
      },
      'get_expenses' => () {
        final after = uri.queryParameters['updated_after'];
        final list = [
          for (final e in expenses)
            if (after == null || DateTime.parse(e['updated_at'] as String).isAfter(DateTime.parse(after))) e,
        ];
        final offset = int.parse(uri.queryParameters['offset'] ?? '0'),
            limit = int.parse(uri.queryParameters['limit']!);
        return {'expenses': list.skip(offset).take(limit).toList()};
      }(),
      _ => throw StateError('unexpected path $path'),
    };
    return SplitwiseResponse(200, jsonEncode(body));
  }

  List<Uri> get expenseCalls => [
    for (final c in calls)
      if (c.pathSegments.last == 'get_expenses') c,
  ];
}

/// Reversible, clearly-not-plain cipher standing in for the Keystore.
class FakeCipher implements JournalCipher {
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([9, for (final b in plain) b ^ 0x5a]);
  @override
  Future<Uint8List> open(Uint8List sealed) async {
    if (sealed.isEmpty || sealed[0] != 9) throw const FormatException('bad');
    return Uint8List.fromList([for (final b in sealed.skip(1)) b ^ 0x5a]);
  }
}
