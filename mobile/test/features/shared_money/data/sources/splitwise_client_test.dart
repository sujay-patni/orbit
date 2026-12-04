// F5 D1 client: fake transport only; the real transport is checked only for refusals that happen before any socket.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_client.dart';

import '../../splitwise_fake.dart';

void main() {
  test('reads user, groups, friends and every expense page from the fixed host with the key', () async {
    final fake = FakeSplitwise(
      expenses: [for (var i = 1; i <= 5; i++) fakeExpense('$i', updated: '2026-11-1${i}T08:00:00Z')],
    );
    final out = await SplitwiseClient(fake, pageSize: 2).fetch(fakeKey);
    expect(fake.calls.map((c) => c.host).toSet(), {SplitwiseClient.host});
    expect(fake.calls.map((c) => c.scheme).toSet(), {'https'});
    expect(fake.keys.toSet(), {fakeKey});
    expect(fake.expenseCalls.map((c) => c.queryParameters['offset']), ['0', '2', '4']);
    expect(out.expensePages.expand((p) => p['expenses'] as List), hasLength(5));
    expect((out.currentUser['user'] as Map<String, Object?>)['id'], 1);
    expect(out.newestUpdate, '2026-11-15T08:00:00Z');
  });

  test('passes the cursor as updated_after; no changes means no new cursor', () async {
    final fake = FakeSplitwise(expenses: [fakeExpense('1')]);
    final out = await SplitwiseClient(fake).fetch(fakeKey, updatedAfter: '2026-11-10T08:00:00Z');
    expect(fake.expenseCalls.single.queryParameters['updated_after'], '2026-11-10T08:00:00Z');
    expect(out.newestUpdate, isNull);
  });

  test('refused key, server errors, bad JSON and transport failures become owner messages', () async {
    final fake = FakeSplitwise()..status = 401;
    await expectLater(SplitwiseClient(fake).fetch(fakeKey), throwsA(SplitwiseFetchError.keyRefused));
    fake.status = 503;
    await expectLater(SplitwiseClient(fake).fetch(fakeKey), throwsA(SplitwiseFetchError.unreachable));
    fake
      ..status = 200
      ..rawBody = 'not json';
    await expectLater(SplitwiseClient(fake).fetch(fakeKey), throwsA(SplitwiseFetchError.unexpected));
    fake
      ..rawBody = null
      ..fail = const SocketException('offline');
    await expectLater(SplitwiseClient(fake).fetch(fakeKey), throwsA(SplitwiseFetchError.unreachable));
    expect(SplitwiseFetchError.keyRefused.message, isNot(contains(fakeKey)));
  });

  test('a never-ending page run stops instead of looping', () async {
    final fake = FakeSplitwise(expenses: [for (var i = 1; i <= 10; i++) fakeExpense('$i')]);
    await expectLater(
      SplitwiseClient(fake, pageSize: 1, maxPages: 3).fetch(fakeKey),
      throwsA(SplitwiseFetchError.unexpected),
    );
  });

  test('the real transport refuses any other host or plain http before connecting', () async {
    final io = IoSplitwiseTransport();
    expect(() => io.get(Uri.https('example.com', '/api/v3.0/get_current_user'), fakeKey), throwsArgumentError);
    expect(() => io.get(Uri.http(SplitwiseClient.host, '/api/v3.0/get_current_user'), fakeKey), throwsArgumentError);
  });
}
