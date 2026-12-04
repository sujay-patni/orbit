import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/search/data/saved_search.dart';
import 'package:orbit/features/search/data/saved_search_repository.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';

import '../../transactions/money_harness.dart';

void main() {
  testWidgets(
    'preset save trims/validates, observes sorted rows, backup module shares same data',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'home');
      var time = 10, id = 0;
      final repo = SavedSearchRepository(
        h.runtime,
        clock: () => time++,
        newId: () => 'search${id++}',
      );
      await t.runAsync(() async {
        final second = await repo.save(
          ' Zebra ',
          const TransactionQuery(text: 'Coffee'),
        );
        final first = await repo.save(
          'alpha',
          const TransactionQuery(
            accounts: {'cash'},
            selectionMode: SelectionMode.anyAccountOrCategory,
          ),
        );
        expect(
          (second.name, second.createdAt, first.createdAt),
          ('Zebra', 10, 11),
        );
        expect((await repo.searches.first).map((s) => s.name), [
          'alpha',
          'Zebra',
        ]);
        final restored = SavedSearchModule.decodeRows(
          (await SavedSearchModule(h.db).capture()).rows,
        );
        expect(restored.toSet(), (await repo.all()).toSet());
        expect(
          () => repo.save(' ', const TransactionQuery(text: 'x')),
          throwsArgumentError,
        );
        expect(
          () => repo.save('x' * 81, const TransactionQuery(text: 'x')),
          throwsArgumentError,
        );
      });
      expect(h.store.state.txs, isEmpty);
      await h.close(t);
    },
  );

  testWidgets(
    'case-insensitive collision needs explicit replace and preserves created identity',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'home');
      var now = 100;
      final repo = SavedSearchRepository(h.runtime, clock: () => now++);
      await t.runAsync(() async {
        final initial = await repo.save(
          'Coffee',
          const TransactionQuery(text: 'old'),
        );
        await expectLater(
          repo.save('COFFEE', const TransactionQuery(text: 'new')),
          throwsStateError,
        );
        expect((await repo.all()).single, initial);
        final replacement = await repo.save(
          'coffee',
          const TransactionQuery(text: 'new'),
          replaceId: initial.id,
        );
        expect(
          (replacement.id, replacement.createdAt, replacement.updatedAt),
          (initial.id, 100, 101),
        );
        expect(
          (SavedSearchCodec.decode(
            replacement.queryJson,
          ) as SupportedSearch).query.text,
          'new',
        );
        final other = await repo.save(
          'Other',
          const TransactionQuery(text: 'other'),
        );
        final merged = await repo.save(
          'coffee',
          const TransactionQuery(text: 'merged'),
          currentId: other.id,
          replaceId: initial.id,
        );
        expect((merged.id, merged.createdAt), (other.id, other.createdAt));
        expect(await repo.all(), [merged]);
      });
      await h.close(t);
    },
  );

  testWidgets(
    'rename requires collision confirmation and deleted current record cannot resurrect',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'home');
      final repo = SavedSearchRepository.of(h.runtime);
      expect(identical(repo, SavedSearchRepository.of(h.runtime)), isTrue);
      await t.runAsync(() async {
        final a = await repo.save('A', const TransactionQuery(text: 'first'));
        final b = await repo.save('B', const TransactionQuery(text: 'second'));
        await expectLater(repo.rename(a.id, 'b'), throwsStateError);
        await repo.rename(a.id, 'b', replaceId: b.id);
        final kept = (await repo.all()).single;
        expect(
          (kept.id, kept.createdAt, kept.queryJson),
          (a.id, a.createdAt, a.queryJson),
        );
        await repo.delete(a.id);
        await expectLater(
          repo.save('A', const TransactionQuery(text: 'x'), currentId: a.id),
          throwsStateError,
        );
        await expectLater(repo.rename(a.id, 'gone'), throwsStateError);
        expect(await repo.all(), isEmpty);
      });
      await h.close(t);
    },
  );

  testWidgets(
    'concurrent duplicate creates serialize and stale generation write is refused',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'home');
      final repo = SavedSearchRepository.of(h.runtime);
      await t.runAsync(() async {
        final first = repo.save('Same', const TransactionQuery(text: 'a'));
        final second = repo.save('same', const TransactionQuery(text: 'b'));
        final rejected = expectLater(second, throwsStateError);
        await first;
        await rejected;
        expect(await repo.all(), hasLength(1));
        final release = Completer<void>();
        final held = h.runtime.boundary.mutate(() => release.future);
        final queued = repo.save(
          'Stale',
          const TransactionQuery(text: 'stale'),
        );
        final refused = expectLater(queued, throwsStateError);
        h.runtime.datasetGeneration.value++;
        release.complete();
        await held;
        await refused;
        expect((await repo.all()).map((s) => s.name), ['Same']);
      });
      await h.close(t);
    },
  );

  testWidgets(
    'future-format preset is retained through rename and can be explicitly deleted',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'home');
      final repo = SavedSearchRepository.of(h.runtime);
      await t.runAsync(() async {
        const future = SavedSearch(
          id: 'future',
          name: 'Future',
          queryJson: '{"formatVersion":2,"kept":"value"}',
          createdAt: 1,
          updatedAt: 2,
        );
        await h.runtime.boundary.mutate(
          () => h.db.transaction(
            () => SavedSearchModule(h.db).replace(SavedSearchModule.rows([future])),
          ),
        );
        await repo.rename('future', 'Retained');
        final saved = (await repo.all()).single;
        expect(saved.queryJson, future.queryJson);
        expect(
          SavedSearchCodec.decode(saved.queryJson),
          isA<UnsupportedSearch>(),
        );
        await repo.delete(saved.id);
        expect(await repo.all(), isEmpty);
      });
      await h.close(t);
    },
  );
}
