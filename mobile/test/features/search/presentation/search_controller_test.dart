import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/search/presentation/search_controller.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';

const tx = Tx(
  id: 'row',
  type: TxType.expense,
  date: 1,
  accountId: 'cash',
  amount: 100,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  test('inactive and unready queries never evaluate as all rows', () async {
    var calls = 0;
    final c = MoneySearchController(
      generation: 0,
      evaluate: (q, rows, ctx) async {
        calls++;
        return QueryResult(rows);
      },
    );
    final state = LedgerView(loaded: true, txs: [tx]);
    c.update(state, 0, true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, 0);
    expect(c.result.rows, isEmpty);
    c.update(state, 0, false);
    c.apply(const TransactionQuery(text: 'row'));
    await Future<void>.delayed(Duration.zero);
    expect(calls, 0);
    expect(c.loading, isTrue);
    c.update(state, 0, true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    expect(c.resultState, same(state));
    c.dispose();
  });

  test(
    '150ms debounce retains visible pending text and cancels obsolete text',
    () async {
      final seen = <String>[], persisted = <String>[];
      final c = MoneySearchController(
        generation: 0,
        onChanged: (q, text, gen) => persisted.add(text),
        evaluate: (q, rows, ctx) async {
          seen.add(q.text);
          return QueryResult(rows);
        },
      );
      c.update(LedgerView(loaded: true, txs: [tx]), 0, true);
      c.setText('old');
      c.setText('new');
      expect(c.text, 'new');
      expect(c.query.active, isFalse);
      expect(persisted.last, 'new');
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(seen, ['new']);
      expect(c.resultQuery!.text, 'new');
      c.dispose();
    },
  );

  test('superseded asynchronous results and generation replacement cannot revive old rows', () async {
    final jobs = <Completer<QueryResult>>[];
    final c = MoneySearchController(
      generation: 0,
      evaluate: (q, rows, ctx) {
        final job = Completer<QueryResult>();
        jobs.add(job);
        return job.future;
      },
    );
    final oldState = LedgerView(loaded: true, txs: [tx]);
    c.update(oldState, 0, true);
    c.apply(const TransactionQuery(text: 'one'));
    c.apply(const TransactionQuery(text: 'two'));
    jobs[1].complete(const QueryResult([tx]));
    await Future<void>.delayed(Duration.zero);
    expect(c.resultQuery!.text, 'two');
    jobs[0].complete(const QueryResult([]));
    await Future<void>.delayed(Duration.zero);
    expect(c.result.rows, [tx]);
    c.apply(const TransactionQuery(text: 'three'));
    c.setText('pending');
    final replaced = LedgerView(loaded: true);
    c.update(replaced, 1, true);
    jobs[2].complete(const QueryResult([tx]));
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(c.displayedQuery.active, isFalse);
    expect(c.text, '');
    expect(c.result.rows, isEmpty);
    expect(c.resultState, same(replaced));
    expect(jobs, hasLength(3));
    c.dispose();
  });

  test(
    'evaluation errors are safe notices and current metadata is re-evaluated',
    () async {
      var calls = 0;
      final c = MoneySearchController(
        query: const TransactionQuery(text: 'row'),
        generation: 0,
        evaluate: (q, rows, ctx) async {
          calls++;
          if (calls == 1) throw StateError('raw database secret');
          return QueryResult(rows);
        },
      );
      c.update(LedgerView(loaded: true, txs: [tx]), 0, true);
      await Future<void>.delayed(Duration.zero);
      expect(
        c.result.issues.single.message,
        'Search could not be evaluated. Update the filters to retry.',
      );
      final updated = LedgerView(loaded: true, txs: [tx]);
      c.update(updated, 0, true);
      await Future<void>.delayed(Duration.zero);
      expect(c.result.issues, isEmpty);
      expect(c.resultState, same(updated));
      c.dispose();
    },
  );
}
