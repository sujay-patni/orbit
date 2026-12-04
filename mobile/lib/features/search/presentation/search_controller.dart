import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';

QueryContext searchContext(LedgerView state) => QueryContext(
  accounts: state.accounts,
  categories: state.categories,
  tags: state.tags,
  currencies: state.currencies,
  mainCurrency: state.mainCurrency,
);

typedef SearchEvaluation = Future<QueryResult> Function(
  TransactionQuery,
  List<Tx>,
  QueryContext,
);
Future<QueryResult> _evaluate(
  TransactionQuery query,
  List<Tx> rows,
  QueryContext context,
) => Isolate.run(() => TransactionQueryEvaluator.evaluate(query, rows, context));

/// Screen-owned search state. Result rows and summary use the exact evaluated
/// ledger snapshot; superseded queries and dataset replacements cannot publish stale results.
class MoneySearchController extends ChangeNotifier {
  MoneySearchController({
    TransactionQuery query = const TransactionQuery(),
    required this._generation,
    this.onChanged,
    SearchEvaluation? evaluate,
  }) : _query = query,
       _text = query.text,
       _evaluateQuery = evaluate ?? _evaluate;
  final SearchEvaluation _evaluateQuery;
  final void Function(TransactionQuery query, String text, int generation)? onChanged;
  TransactionQuery _query;
  String _text;
  int _generation, _token = 0;
  LedgerView? _state;
  bool _ready = false, _disposed = false;
  Timer? _debounce;
  TransactionQuery get query => _query;
  String get text => _text;
  TransactionQuery get displayedQuery => _query.copyWith(text: _text);
  bool get ready => _ready && (_state?.loaded ?? false);
  bool loading = false;
  QueryResult result = const QueryResult([]);
  LedgerView? resultState;
  TransactionQuery? resultQuery;

  void update(LedgerView state, int generation, bool ready) {
    if (identical(state, _state) && generation == _generation && ready == _ready) {
      return;
    }
    if (generation != _generation) {
      _debounce?.cancel();
      _generation = generation;
      _query = const TransactionQuery();
      _text = '';
      _persist();
    }
    _state = state;
    _ready = ready;
    unawaited(_run());
  }

  void _persist() => onChanged?.call(_query, _text, _generation);
  void setText(String value) {
    _text = value;
    _persist();
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 150),
      () => apply(_query.copyWith(text: _text)),
    );
    notifyListeners();
  }

  void apply(TransactionQuery query) {
    _debounce?.cancel();
    _query = query;
    _text = query.text;
    _persist();
    unawaited(_run());
  }

  Future<void> _run() async {
    final token = ++_token, generation = _generation, snapshot = _state, query = _query;
    result = const QueryResult([]);
    resultState = snapshot;
    resultQuery = query;
    loading = !ready;
    if (snapshot == null || !ready || !query.active) {
      notifyListeners();
      return;
    }
    loading = true;
    notifyListeners();
    QueryResult next;
    try {
      next = await _evaluateQuery(query, snapshot.txs, searchContext(snapshot));
    } catch (_) {
      next = const QueryResult([], [
        QueryIssue(
          'query',
          'Search could not be evaluated. Update the filters to retry.',
        ),
      ]);
    }
    if (_disposed || token != _token || generation != _generation) return;
    result = next;
    resultState = snapshot;
    resultQuery = query;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _token++;
    _debounce?.cancel();
    super.dispose();
  }
}
