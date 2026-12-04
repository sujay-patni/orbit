import 'package:flutter/material.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/search/data/saved_search.dart';
import 'package:orbit/features/search/presentation/saved_search_widgets.dart';
import 'package:orbit/features/search/presentation/search_controller.dart';
import 'package:orbit/features/transactions/transactions.dart' show SearchResults;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery});
  final String? initialQuery;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  OrbitRouteUiState? _ui;
  late LedgerStore _store;
  late MoneySearchController _search;
  final _text = TextEditingController();
  String? _handoffIssue;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    _store = LedgerScope.read(context);
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final generation = _store.runtime.datasetGeneration.value;
    final previousGeneration = ui.read<int>('search.generation');
    final replaced = previousGeneration != null && previousGeneration != generation;
    var query = const TransactionQuery();
    final raw = replaced ? null : ui.read<String>('search.query') ?? widget.initialQuery;
    if (raw != null) {
      try {
        final decoded = SavedSearchCodec.decode(raw);
        if (decoded is SupportedSearch) {
          query = decoded.query;
        } else {
          _handoffIssue = 'Unsupported search format. Retained for a compatible version.';
        }
      } catch (_) {
        _handoffIssue = 'Search criteria could not be loaded. Choose filters to continue.';
      }
    }
    if (!replaced) {
      query = query.copyWith(
        text: ui.read<String>('search.text') ?? query.text,
      );
    }
    _search = MoneySearchController(
      query: query,
      generation: generation,
      onChanged: (query, text, generation) {
        ui.write('search.query', SavedSearchCodec.encode(query));
        ui.write('search.text', text);
        ui.write('search.generation', generation);
      },
    );
    ui.write('search.query', SavedSearchCodec.encode(query));
    ui.write('search.generation', generation);
    _store.addListener(_sync);
    _store.runtime.datasetGeneration.addListener(_sync);
    _store.runtime.startup.addListener(_sync);
    _sync();
  }

  void _sync() => _search.update(
    _store.state,
    _store.runtime.datasetGeneration.value,
    _store.runtime.startup.value is StartupReady,
  );
  void _apply(TransactionQuery query) {
    _handoffIssue = null;
    _search.apply(query);
  }

  Future<void> _filters() async {
    final generation = _store.runtime.datasetGeneration.value;
    final query = await showDialog<TransactionQuery>(
      context: context,
      builder: (_) => SearchFilterDialog(
        store: _store,
        query: _search.displayedQuery,
        generation: generation,
      ),
    );
    if (mounted && query != null && generation == _store.runtime.datasetGeneration.value) {
      _apply(query);
    }
  }

  @override
  void dispose() {
    _store.removeListener(_sync);
    _store.runtime.datasetGeneration.removeListener(_sync);
    _store.runtime.startup.removeListener(_sync);
    _search.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _search,
    builder: (context, _) {
      final s = _store.state, query = _search.displayedQuery;
      if (_text.text != _search.text) {
        _text.value = TextEditingValue(
          text: _search.text,
          selection: TextSelection.collapsed(offset: _search.text.length),
        );
      }
      final queryContext = searchContext(s);
      final validation = TransactionQueryEvaluator.validate(
        query,
        queryContext,
      );
      final issues = [
        ...validation,
        if (_search.resultQuery == query) ..._search.result.issues,
      ];
      String? notice;
      if (!_search.ready) {
        notice = 'Loading transactions…';
      } else if (_handoffIssue != null) {
        notice = _handoffIssue;
      } else if (!query.active) {
        notice = 'Search transactions or choose filters.';
      } else if (validation.isNotEmpty) {
        notice = 'Needs review: ${validation.map((i) => i.message).join(' ')}';
      } else if (_search.result.issues.isNotEmpty && _search.resultQuery == query) {
        notice = _search.result.issues.map((i) => i.message).join(' ');
      } else if (_search.loading || !identical(_search.resultState, s) || _search.resultQuery != query) {
        notice = 'Searching…';
      }
      final nav = OrbitShell.of(context).nav;
      return PageFrame(
        route: 'search',
        child: Column(
          children: [
            OrbitTopBar(
              title: 'Search',
              back: true,
              actions: [
                TextButton(
                  onPressed: _search.ready ? _filters : null,
                  child: const Text('Filters'),
                ),
              ],
            ),
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: TextField(
                        controller: _text,
                        maxLines: 1,
                        enabled: _search.ready,
                        decoration: const InputDecoration(
                          labelText: 'Search transactions',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          _handoffIssue = null;
                          _search.setText(value);
                        },
                      ),
                    ),
                    ActiveSearchCriteria(
                      query: query,
                      store: _store,
                      onChange: _apply,
                    ),
                    SavedSearchActions(
                      query: query,
                      issues: issues,
                      queryContext: queryContext,
                      onLoad: _apply,
                    ),
                  ],
                ),
              ),
            ),
            if (notice != null)
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      notice,
                      style: TextStyle(
                        color: validation.isNotEmpty || _handoffIssue != null || _search.result.issues.isNotEmpty
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    countOf(_search.result.rows.length, 'transaction'),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ),
              Expanded(
                child: SearchResults(
                  s: _search.resultState!,
                  hits: _search.result.rows,
                  onOpen: nav.openTx<void>,
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class ActiveSearchCriteria extends StatelessWidget {
  const ActiveSearchCriteria({
    super.key,
    required this.query,
    required this.store,
    required this.onChange,
  });
  final TransactionQuery query;
  final LedgerStore store;
  final ValueChanged<TransactionQuery> onChange;
  @override
  Widget build(BuildContext context) {
    if (!query.active) return const SizedBox.shrink();
    final s = store.state;
    Widget chip(String text, TransactionQuery next) => InputChip(
      selected: true,
      label: Text('$text · Remove'),
      onPressed: () => onChange(next),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 4,
            children: [
              if (query.text.trim().isNotEmpty) chip('Text: ${query.text}', query.copyWith(text: '')),
              for (final id in query.accounts)
                chip(
                  'Account: ${s.accountById[id]?.name ?? 'Missing account'}',
                  query.copyWith(accounts: {...query.accounts}..remove(id)),
                ),
              for (final id in query.categories)
                chip(
                  'Category: ${id.startsWith('none:')
                      ? 'Modified Bal. (${id.substring(5)})'
                      : s.categoryById[id] == null
                      ? 'Missing category'
                      : s.categoryLabel(id)}',
                  query.copyWith(categories: {...query.categories}..remove(id)),
                ),
              for (final id in query.tags)
                chip(
                  'Tag: ${s.tagById[id]?.name ?? 'Missing tag'}',
                  query.copyWith(tags: {...query.tags}..remove(id)),
                ),
              for (final type in query.types)
                chip(
                  'Type: ${_typeLabel(type)}',
                  query.copyWith(types: {...query.types}..remove(type)),
                ),
              if (query.start != null || query.end != null)
                chip(
                  'Dates: ${query.start ?? 'Any'} to ${query.end ?? 'Any'}',
                  query.copyWith(start: null, end: null),
                ),
              if (query.amount case final range?)
                chip(
                  'Signed ${range.currency}: ${QueryInput.input(range.minimum).isEmpty ? 'Any' : QueryInput.input(range.minimum)} to ${QueryInput.input(range.maximum).isEmpty ? 'Any' : QueryInput.input(range.maximum)}',
                  query.copyWith(amount: null),
                ),
              TextButton(
                onPressed: () => onChange(const TransactionQuery()),
                child: const Text('Clear all'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            query.selectionMode == SelectionMode.anyAccountOrCategory
                ? 'Accounts OR categories; other criteria must all match'
                : 'Match all criteria',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

String _typeLabel(String type) => switch (type) {
  TxType.income => 'Income',
  TxType.expense => 'Expense',
  TxType.transfer => 'Transfer',
  _ => type,
};

class SearchFilterDialog extends StatefulWidget {
  const SearchFilterDialog({
    super.key,
    required this.store,
    required this.query,
    required this.generation,
  });
  final LedgerStore store;
  final TransactionQuery query;
  final int generation;
  @override
  State<SearchFilterDialog> createState() => _SearchFilterDialogState();
}

class _SearchFilterDialogState extends State<SearchFilterDialog> {
  late TransactionQuery _draft = widget.query;
  late String _currency = widget.query.amount?.currency ?? widget.store.state.mainCurrency;
  late final _low = TextEditingController(
    text: QueryInput.input(widget.query.amount?.minimum),
  );
  late final _high = TextEditingController(
    text: QueryInput.input(widget.query.amount?.maximum),
  );
  late final _start = TextEditingController(
    text: widget.query.start?.toString() ?? '',
  );
  late final _end = TextEditingController(
    text: widget.query.end?.toString() ?? '',
  );
  List<QueryIssue> _errors = [];
  final _errorKey = GlobalKey();
  @override
  void dispose() {
    _low.dispose();
    _high.dispose();
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  Future<void> _pick(String kind) async {
    final s = widget.store.state;
    final options = switch (kind) {
      'account' => [
        for (final a in sortedStable(
          s.accounts,
          (a, b) => (a.deleted || a.hidden ? 1 : 0).compareTo(
            b.deleted || b.hidden ? 1 : 0,
          ),
        ))
          (
            a.id,
            '${a.name}${a.deleted || a.hidden ? ' (Historical account)' : ''}',
          ),
      ],
      'category' => [
        for (final c in sortedStable(
          s.categories,
          (a, b) => (a.archived ? 1 : 0).compareTo(b.archived ? 1 : 0),
        ))
          (c.id, '${s.categoryLabel(c.id)}${c.archived ? ' (Archived)' : ''}'),
        ('none:income', 'Modified Bal. (income)'),
        ('none:expense', 'Modified Bal. (expense)'),
      ],
      'tag' => [for (final tag in s.tags) (tag.id, tag.name)],
      'type' => [
        (TxType.income, 'Income'),
        (TxType.expense, 'Expense'),
        (TxType.transfer, 'Transfer'),
      ],
      _ => [
        for (final currency in s.currencies) (currency.code, currency.code),
      ],
    };
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Choose $kind'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (kind != 'currency')
                TextButton(
                  onPressed: () => Navigator.pop(c, ''),
                  child: const Text('All'),
                ),
              for (final (id, label) in options)
                TextButton(
                  onPressed: () => Navigator.pop(c, id),
                  child: Text(label),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      final selected = picked.isEmpty ? <String>{} : {picked};
      switch (kind) {
        case 'account':
          _draft = _draft.copyWith(accounts: selected);
        case 'category':
          _draft = _draft.copyWith(categories: selected);
        case 'tag':
          _draft = _draft.copyWith(tags: selected);
        case 'type':
          _draft = _draft.copyWith(types: selected);
        default:
          _currency = picked;
      }
    });
  }

  void _apply() {
    final (amount, errors) = QueryInput.amount(
      _low.text,
      _high.text,
      _currency,
    );
    final dateErrors = <QueryIssue>[];
    LocalDate? date(String raw, String part) {
      try {
        return QueryInput.date(raw);
      } catch (_) {
        dateErrors.add(QueryIssue('date', 'Use YYYY-MM-DD for $part date.'));
        return null;
      }
    }

    final start = date(_start.text, 'start'), end = date(_end.text, 'end');
    final next = _draft.copyWith(
      text: widget.query.text,
      amount: amount,
      start: start,
      end: end,
    );
    final issues = [
      ...errors,
      ...dateErrors,
      ...TransactionQueryEvaluator.validate(
        next,
        searchContext(widget.store.state),
      ),
      if (widget.generation != widget.store.runtime.datasetGeneration.value ||
          widget.store.runtime.startup.value is! StartupReady)
        const QueryIssue(
          'query',
          'Transactions changed. Reopen filters to continue.',
        ),
    ];
    if (issues.isEmpty) {
      Navigator.pop(context, next);
      return;
    }
    setState(() => _errors = issues);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _errorKey.currentContext;
      if (mounted && c != null) Scrollable.ensureVisible(c);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store.state;
    String selected(Set<String> ids, String Function(String) label) => ids.isEmpty ? 'All' : ids.map(label).join(', ');
    Widget option(String label, String value, String kind) => SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: () => _pick(kind),
        child: Text('$label: $value'),
      ),
    );
    return AlertDialog(
      title: const Text('Transaction filters'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _draft.selectionMode == SelectionMode.allCriteria
                  ? 'Match all criteria'
                  : 'Accounts OR categories; all other criteria must match',
            ),
            option(
              'Account',
              selected(
                _draft.accounts,
                (id) => s.accountById[id]?.name ?? 'Missing account',
              ),
              'account',
            ),
            option(
              'Category',
              selected(
                _draft.categories,
                (id) => id.startsWith('none:')
                    ? 'Modified Bal. (${id.substring(5)})'
                    : s.categoryById[id] == null
                    ? 'Missing category'
                    : s.categoryLabel(id),
              ),
              'category',
            ),
            option(
              'Tag',
              selected(
                _draft.tags,
                (id) => s.tagById[id]?.name ?? 'Missing tag',
              ),
              'tag',
            ),
            option('Type', selected(_draft.types, _typeLabel), 'type'),
            TextField(
              controller: _start,
              maxLines: 1,
              decoration: const InputDecoration(
                labelText: 'Start date (YYYY-MM-DD)',
              ),
            ),
            TextField(
              controller: _end,
              maxLines: 1,
              decoration: const InputDecoration(
                labelText: 'End date (YYYY-MM-DD)',
              ),
            ),
            option('Amount currency', _currency, 'currency'),
            const Text(
              'Signed source amount at configured exchange rates. Negative expense amounts are refunds.',
            ),
            TextField(
              controller: _low,
              maxLines: 1,
              decoration: const InputDecoration(
                labelText: 'Minimum (optional)',
              ),
            ),
            TextField(
              controller: _high,
              maxLines: 1,
              decoration: const InputDecoration(
                labelText: 'Maximum (optional)',
              ),
            ),
            Column(
              key: _errorKey,
              children: [
                for (final issue in _errors)
                  Text(
                    issue.message,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
              ],
            ),
            TextButton(
              onPressed: () => setState(() {
                _draft = TransactionQuery(text: widget.query.text);
                _low.clear();
                _high.clear();
                _start.clear();
                _end.clear();
                _currency = s.mainCurrency;
                _errors = [];
              }),
              child: const Text('Reset filters'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _apply, child: const Text('Apply')),
      ],
    );
  }
}
