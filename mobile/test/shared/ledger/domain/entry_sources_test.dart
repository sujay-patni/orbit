import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';

void main() {
  const capture = EntrySource('capture', 'pay-81f', 1);
  SourceRecord rec(int revision, List<String> ids, {int at = 10}) => SourceRecord(
    kind: 'splitwise',
    externalId: 'bill-7',
    revision: revision,
    txIds: ids,
    updatedAt: at,
  );

  group('decide', () {
    test(
      'never seen runs the block',
      () => expect(EntrySources.decide(null, capture), isA<SourceNew>()),
    );

    test(
      'same revision again is already saved (a retried capture writes nothing)',
      () {
        const r = SourceRecord(
          kind: 'capture',
          externalId: 'pay-81f',
          revision: 1,
          txIds: ['e1'],
          updatedAt: 5,
        );
        expect(
          EntrySources.decide(r, capture),
          isA<SourceAlreadySaved>().having((d) => d.record, 'record', r),
        );
      },
    );

    test(
      'an older revision arriving late is already saved, not a downgrade',
      () {
        expect(
          EntrySources.decide(
            rec(3, ['e1']),
            const EntrySource('splitwise', 'bill-7', 2),
          ),
          isA<SourceAlreadySaved>(),
        );
      },
    );

    test('a newer revision runs the block with the previous record', () {
      final previous = rec(1, ['e1']);
      expect(
        EntrySources.decide(
          previous,
          const EntrySource('splitwise', 'bill-7', 2),
        ),
        isA<SourceUpdate>().having((d) => d.previous, 'previous', previous),
      );
    });

    test('seen but every entry deleted for ever still blocks a retry', () {
      expect(
        EntrySources.decide(
          const SourceRecord(
            kind: 'capture',
            externalId: 'pay-81f',
            revision: 1,
            updatedAt: 1,
          ),
          capture,
        ),
        isA<SourceAlreadySaved>(),
      );
    });
  });

  group('afterBlock', () {
    test('a new source records the saved ids at its revision', () {
      final r = EntrySources.afterBlock(
        null,
        capture,
        linked: ['e1'],
        now: 100,
      );
      expect(
        (r.kind, r.externalId, r.revision, r.updatedAt),
        ('capture', 'pay-81f', 1, 100),
      );
      expect(r.txIds, ['e1']);
    });

    test('a bill revision adds its paid transfer and keeps the own-share expense (two entries per source)', () {
      final r = EntrySources.afterBlock(
        rec(1, ['share']),
        const EntrySource('splitwise', 'bill-7', 2),
        linked: ['paid'],
        now: 100,
      );
      expect(r.revision, 2);
      expect(r.txIds, ['share', 'paid']);
    });

    test('unlink detaches an entry; linking an id twice keeps it once', () {
      final r = EntrySources.afterBlock(
        rec(1, ['a', 'b']),
        const EntrySource('splitwise', 'bill-7', 2),
        linked: ['b', 'c'],
        unlinked: ['a'],
        now: 100,
      );
      expect(r.txIds, ['b', 'c']);
    });

    test('updatedAt strictly increases even within the same millisecond', () {
      expect(
        EntrySources.afterBlock(
          rec(1, ['a'], at: 100),
          const EntrySource('splitwise', 'bill-7', 2),
          now: 100,
        ).updatedAt,
        101,
      );
    });
  });

  test('prune drops purged ids, keeps the record, and returns only changed records', () {
    final changed = EntrySources.prune(
      [
        rec(1, ['a', 'b']),
        rec(1, ['c']),
      ],
      {'a', 'c'},
      now: 50,
    );
    expect(changed.map((r) => r.txIds), [
      ['b'],
      <String>[],
    ]);
    expect(
      EntrySources.prune(
        [
          rec(1, ['x']),
        ],
        {'a'},
        now: 50,
      ),
      isEmpty,
    );
  });

  test('restore keeps records and drops ids missing from the restored ledger and bin', () {
    final out = EntrySources.afterRestore(
      [
        rec(1, ['a', 'gone']),
        rec(2, ['b']),
      ],
      {'a', 'b'},
    );
    expect(out.map((r) => r.revision), [1, 2]);
    expect(out.map((r) => r.txIds), [
      ['a'],
      ['b'],
    ]);
  });

  test('states: active, in the bin, or left out when gone', () {
    expect(EntrySources.states(rec(1, ['a', 'b', 'c']), {'a'}, {'b'}), [
      ('a', SourceEntryState.active),
      ('b', SourceEntryState.inBin),
    ]);
  });

  group('id list codec', () {
    test(
      'round trip',
      () => expect(SourceRecord.decodeIds(SourceRecord.encodeIds(['a', 'b'])), [
        'a',
        'b',
      ]),
    );
    for (final bad in ['{}', '[1]', '[""]', 'not json']) {
      test(
        'rejects $bad',
        () => expect(() => SourceRecord.decodeIds(bad), throwsFormatException),
      );
    }
  });

  test('nextStamp', () {
    expect(nextStamp(100, null), 100);
    expect(nextStamp(100, 50), 100);
    expect(nextStamp(100, 100), 101);
    expect(nextStamp(100, 300), 301);
  });
}
