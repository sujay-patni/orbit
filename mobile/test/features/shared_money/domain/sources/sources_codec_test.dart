// Strict codec for shared_source_records / the sharedSources backup module.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_codec.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';

void main() {
  const incoming = ImportedBill(
    externalId: '7',
    remoteVersion: '2026-10-12T07:00:00Z',
    kind: BillKind.bill,
    title: 'Dinner',
    date: 20738,
    currency: 'INR',
    total: 240000,
    paid: 0,
    owed: 60000,
    counterpartyExternalId: 'user:2',
    payers: 1,
  );
  final full = SourcesSnapshot(
    bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
    counterparties: const [
      Counterparty(id: 'a', name: 'Test friend', externalId: 'user:2'),
      Counterparty(id: 'b', name: 'Other friend', archived: true),
      Counterparty(id: 'g', source: SourceKind.splitkaro, name: 'Flat', group: true),
    ],
    assignments: const [
      Assignment(
        id: 'as',
        source: SourceKind.splitkaro,
        counterpartyId: 'g',
        amount: -5000,
        currency: 'INR',
        date: 20739,
        note: 'Cab',
      ),
    ],
    bills: const [
      SourceBill(
        id: 'bill',
        source: SourceKind.splitwise,
        externalId: '7',
        kind: BillKind.bill,
        counterpartyId: 'a',
        title: 'Dinner',
        date: 20738,
        currency: 'INR',
        total: 240000,
        paid: 0,
        owed: 60000,
        revision: 2,
        remoteVersion: 'v',
        privateDate: 20737,
        categoryId: 'food',
      ),
    ],
    roles: const [RoleLink(txId: 't1', billId: 'bill', role: EntryRole.ownShare)],
    reviews: [
      ReviewItem(
        id: ReviewItem.idFor(incoming),
        kind: ReviewKind.newBill,
        incoming: incoming,
        state: ReviewState.skipped,
      ),
    ],
    cutovers: const [Cutover(source: SourceKind.splitwise, date: 20700)],
  );

  test('round trip keeps every record and field', () {
    final rows = SourcesCodec.encode(full);
    expect(rows.keys.toSet(), {
      'binding:splitwise',
      'counterparty:a',
      'counterparty:b',
      'counterparty:g',
      'assignment:as',
      'bill:bill',
      'role:t1',
      'review:7@2026-10-12T07:00:00Z',
      'cutover:splitwise',
    });
    expect(SourcesCodec.encode(SourcesCodec.decode(rows)), rows);
    final back = SourcesCodec.decode(rows);
    expect(back.bills, full.bills);
    expect(back.reviews, full.reviews);
    expect(back.counterparties.toSet(), full.counterparties.toSet());
    expect(back.assignments, full.assignments);
    expect(SourcesCodec.decode(const {}), SourcesSnapshot.empty);
  });

  Map<String, String> edit(String key, void Function(Map<String, dynamic>) change) {
    final rows = SourcesCodec.encode(full);
    final o = jsonDecode(rows[key]!) as Map<String, dynamic>;
    change(o);
    return {...rows, key: jsonEncode(o)};
  }

  test('unknown kinds, extra or missing fields, coerced numbers and wrong keys are refused', () {
    for (final bad in <Map<String, String>>[
      {
        'thing:x': jsonEncode({'kind': 'thing', 'id': 'x'}),
      },
      edit('bill:bill', (o) => o['extra'] = 1),
      edit('bill:bill', (o) => o.remove('privateDate')),
      edit('bill:bill', (o) => o['owed'] = '60000'),
      edit('bill:bill', (o) => o['owed'] = 600.0),
      edit('bill:bill', (o) => o['source'] = 'paypal'),
      edit('role:t1', (o) => o['role'] = 'other'),
      edit('counterparty:a', (o) => o['id'] = 'z'),
      edit('review:7@2026-10-12T07:00:00Z', (o) => (o['incoming'] as Map)['remoteVersion'] = 'other'),
      edit('review:7@2026-10-12T07:00:00Z', (o) => (o['incoming'] as Map)['new'] = true),
      edit('assignment:as', (o) => o['amount'] = '-5000'),
      edit('assignment:as', (o) => o['source'] = 'friends'),
      {'bill:x': '[]'},
    ]) {
      expect(() => SourcesCodec.decode(bad), throwsFormatException, reason: '$bad');
    }
  });
  test('each record rejects extra and missing fields and preserves exact JSON types', () {
    final rows = SourcesCodec.encode(full);
    for (final key in rows.keys) {
      expect(() => SourcesCodec.decode(edit(key, (o) => o['futureField'] = true)), throwsFormatException, reason: key);
      final o = jsonDecode(rows[key]!) as Map<String, dynamic>;
      for (final field in o.keys) {
        expect(
          () => SourcesCodec.decode(edit(key, (o) => o.remove(field))),
          throwsFormatException,
          reason: '$key.$field',
        );
      }
    }
    for (final bad in [
      edit('binding:splitwise', (o) => o['accountId'] = 7),
      edit('counterparty:a', (o) => o['group'] = 'false'),
      edit('counterparty:b', (o) => o['archived'] = 1),
      edit('bill:bill', (o) => o['billKind'] = 'newKind'),
      edit('bill:bill', (o) => o['privateDate'] = 1.0),
      edit('review:7@2026-10-12T07:00:00Z', (o) => o['state'] = 'unknown'),
      edit('review:7@2026-10-12T07:00:00Z', (o) => o['reviewKind'] = 'unknown'),
      edit('review:7@2026-10-12T07:00:00Z', (o) => (o['incoming'] as Map)['deleted'] = 'false'),
      edit('cutover:splitwise', (o) => o['date'] = '20700'),
    ]) {
      expect(() => SourcesCodec.decode(bad), throwsFormatException);
    }
  });

  test('duplicate record keys cannot silently overwrite an encoded record', () {
    expect(() => SourcesCodec.encode(full.copyWith(bills: [...full.bills, full.bills.single])), throwsFormatException);
    expect(() => SourcesCodec.encode(full.copyWith(roles: [...full.roles, full.roles.single])), throwsFormatException);
  });

  test('malformed JSON, scalar rows and empty identities are refused', () {
    for (final value in ['{', 'null', '42', 'true', '"text"']) {
      expect(() => SourcesCodec.decode({'bill:x': value}), throwsFormatException);
    }
    expect(
      () => SourcesCodec.decode({
        'link:': jsonEncode({'kind': 'link', 'id': '', 'name': 'Test', 'counterpartyIds': <Object?>[]}),
      }),
      throwsFormatException,
    );
  });

  test('0.5 upgrade: people lose their source and linked people become one global person', () {
    String row(Map<String, Object?> o) => jsonEncode(o);
    final old = {
      'binding:splitkaro': row({'kind': 'binding', 'id': 'splitkaro', 'accountId': 'sk'}),
      'counterparty:p1': row({
        'kind': 'counterparty',
        'id': 'p1',
        'source': 'splitwise',
        'name': 'Test A',
        'group': false,
        'externalId': 'user:9',
        'archived': false,
      }),
      'counterparty:p2': row({
        'kind': 'counterparty',
        'id': 'p2',
        'source': 'splitkaro',
        'name': 'Test A (SK)',
        'group': false,
        'externalId': null,
        'archived': false,
      }),
      'link:l': row({
        'kind': 'link',
        'id': 'l',
        'name': 'Test A',
        'counterpartyIds': ['p1', 'p2'],
      }),
    };
    final s = SourcesCodec.decode(old);
    expect(s.counterparties, [const Counterparty(id: 'p1', name: 'Test A', externalId: 'user:9')]);
    expect(SourcesCodec.encode(s).keys.toSet(), {'binding:splitkaro', 'counterparty:p1'});
  });
}
