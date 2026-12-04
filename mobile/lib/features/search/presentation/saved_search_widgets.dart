import 'package:flutter/material.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/features/search/data/saved_search.dart';
import 'package:orbit/features/search/data/saved_search_repository.dart';
import 'package:orbit/features/search/presentation/search_controller.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

String _failure(Object error, String fallback) {
  final message = error is StateError
      ? error.message
      : error is ArgumentError
      ? '${error.message}'
      : '';
  return const {
        'Use a name of 1–80 characters.',
        'A search with this name already exists.',
        'Saved search no longer exists.',
        'Transactions changed. Reopen saved searches to continue.',
      }.contains(message)
      ? message
      : fallback;
}

class SavedSearchActions extends StatefulWidget {
  const SavedSearchActions({
    super.key,
    required this.query,
    required this.issues,
    required this.queryContext,
    this.onLoad,
  });
  final TransactionQuery query;
  final List<QueryIssue> issues;
  final QueryContext queryContext;
  final ValueChanged<TransactionQuery>? onLoad;
  @override
  State<SavedSearchActions> createState() => _SavedSearchActionsState();
}

class _SavedSearchActionsState extends State<SavedSearchActions> {
  OrbitRouteUiState? _ui;
  late SavedSearchRepository _repository;
  late Stream<List<SavedSearch>> _stream;
  String? _currentId, _currentJson;
  late int _generation;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final runtime = LedgerScope.read(context).runtime;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _repository = SavedSearchRepository.of(runtime);
    _stream = _repository.searches;
    _generation = runtime.datasetGeneration.value;
    if (ui.read<int>('saved.generation') == _generation) {
      _currentId = ui.read<String>('saved.currentId');
      _currentJson = ui.read<String>('saved.currentJson');
    }
    _persist();
    runtime.datasetGeneration.addListener(_generationChanged);
    runtime.startup.addListener(_refresh);
  }

  void _persist() {
    _ui!.write('saved.currentId', _currentId);
    _ui!.write('saved.currentJson', _currentJson);
    _ui!.write('saved.generation', _generation);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _generationChanged() {
    if (!mounted) return;
    setState(() {
      _generation = _repository.runtime.datasetGeneration.value;
      _currentId = null;
      _currentJson = null;
      _persist();
    });
  }

  @override
  void dispose() {
    _repository.runtime.datasetGeneration.removeListener(_generationChanged);
    _repository.runtime.startup.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _save({SavedSearch? current}) async {
    final generation = _generation;
    if (current == null) {
      setState(() {
        _currentId = null;
        _currentJson = null;
        _persist();
      });
    }
    final saved = await showDialog<SavedSearch>(
      context: context,
      builder: (_) => _SearchNameDialog(
        repository: _repository,
        query: widget.query,
        current: current,
        generation: generation,
        ui: _ui!,
      ),
    );
    if (!mounted || saved == null || generation != _repository.runtime.datasetGeneration.value) {
      return;
    }
    setState(() {
      _currentId = saved.id;
      _currentJson = saved.queryJson;
      _persist();
    });
  }

  Future<void> _open() async {
    final generation = _generation;
    final saved = await showDialog<SavedSearch>(
      context: context,
      builder: (_) => _SavedSearchList(
        repository: _repository,
        queryContext: widget.queryContext,
        canLoad: widget.onLoad != null,
        generation: generation,
        ui: _ui!,
      ),
    );
    if (!mounted || saved == null || generation != _repository.runtime.datasetGeneration.value) {
      return;
    }
    final decoded = SavedSearchCodec.decode(saved.queryJson);
    if (decoded is! SupportedSearch) return;
    setState(() {
      _currentId = saved.id;
      _currentJson = saved.queryJson;
      _persist();
    });
    widget.onLoad?.call(decoded.query);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<SavedSearch>>(
    stream: _stream,
    builder: (context, snapshot) {
      final current = snapshot.data?.where((s) => s.id == _currentId).firstOrNull;
      final ready = _repository.runtime.startup.value is StartupReady && LedgerScope.of(context).state.loaded;
      final canWrite = ready && snapshot.hasData && !snapshot.hasError;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: ready ? _open : null,
                  child: const Text('Saved searches'),
                ),
                TextButton(
                  onPressed: canWrite && widget.query.active && widget.issues.isEmpty ? _save : null,
                  child: const Text('Save search'),
                ),
                if (current != null)
                  TextButton(
                    onPressed: canWrite && widget.query.active && widget.issues.isEmpty
                        ? () => _save(current: current)
                        : null,
                    child: const Text('Update'),
                  ),
              ],
            ),
            if (current != null)
              Text(
                '${current.name}${_currentJson != SavedSearchCodec.encode(widget.query) ? ' · Modified' : ''}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            if (snapshot.hasError) ...[
              Text(
                'Saved searches could not be loaded. Retry to refresh.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                onPressed: () => setState(() => _stream = _repository.searches),
                child: const Text('Retry'),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _SearchNameDialog extends StatefulWidget {
  const _SearchNameDialog({
    required this.repository,
    required this.generation,
    required this.ui,
    this.query,
    this.current,
    this.rename,
  });
  final SavedSearchRepository repository;
  final int generation;
  final OrbitRouteUiState ui;
  final TransactionQuery? query;
  final SavedSearch? current, rename;
  @override
  State<_SearchNameDialog> createState() => _SearchNameDialogState();
}

class _SearchNameDialogState extends State<_SearchNameDialog> {
  late final _name = TextEditingController(
    text: widget.rename?.name ?? widget.current?.name ?? '',
  );
  bool _busy = false;
  String? _error;
  bool get _ready =>
      widget.repository.runtime.startup.value is StartupReady &&
      widget.generation == widget.repository.runtime.datasetGeneration.value;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final clean = QueryInput.name(_name.text);
    if (_busy || !_ready || clean == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.all();
      final own = widget.rename?.id ?? widget.current?.id;
      final conflict = rows
          .where(
            (s) => s.id != own && s.name.toLowerCase() == clean.toLowerCase(),
          )
          .firstOrNull;
      if (!mounted) return;
      if (conflict != null) {
        final replace = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Replace saved search?'),
            content: const Text(
              'A search with this name already exists. Replace it with these criteria?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Replace'),
              ),
            ],
          ),
        );
        if (!mounted || replace != true) return;
      }
      SavedSearch saved;
      if (widget.rename != null) {
        await widget.repository.rename(
          widget.rename!.id,
          clean,
          replaceId: conflict?.id,
          generation: widget.generation,
        );
        saved = (await widget.repository.all()).firstWhere(
          (s) => s.id == widget.rename!.id,
        );
      } else {
        saved = await widget.repository.save(
          clean,
          widget.query!,
          currentId: widget.current?.id,
          replaceId: conflict?.id,
          generation: widget.generation,
        );
      }
      if (mounted) Navigator.pop(context, saved);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _failure(error, 'Could not save search. Retry.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.repository.runtime.startup,
      widget.repository.runtime.datasetGeneration,
    ]),
    builder: (context, _) => PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(
          widget.rename != null
              ? 'Rename search'
              : widget.current != null
              ? 'Update search'
              : 'Save search',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                enabled: !_busy,
                maxLines: 1,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Name',
                  helperText: '1–80 characters',
                  errorText: QueryInput.name(_name.text) == null ? 'Use a name of 1–80 characters.' : null,
                ),
              ),
              if (!_ready)
                Text(
                  'Transactions changed. Reopen saved searches to continue.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: !_busy && _ready && QueryInput.name(_name.text) != null ? _save : null,
            child: Text(_busy ? 'Saving…' : 'Save'),
          ),
        ],
      ),
    ),
  );
}

class _SavedSearchList extends StatefulWidget {
  const _SavedSearchList({
    required this.repository,
    required this.queryContext,
    required this.canLoad,
    required this.generation,
    required this.ui,
  });
  final SavedSearchRepository repository;
  final QueryContext queryContext;
  final bool canLoad;
  final int generation;
  final OrbitRouteUiState ui;
  @override
  State<_SavedSearchList> createState() => _SavedSearchListState();
}

class _SavedSearchListState extends State<_SavedSearchList> {
  late Stream<List<SavedSearch>> _stream = widget.repository.searches;
  bool _busy = false;
  String? _error;
  bool get _ready =>
      widget.repository.runtime.startup.value is StartupReady &&
      widget.generation == widget.repository.runtime.datasetGeneration.value;
  Future<void> _delete(SavedSearch saved) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete saved search?'),
        content: Text('Delete “${saved.name}”? Transactions are unchanged.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || !_ready) return;
    setState(() => _busy = true);
    try {
      await widget.repository.delete(saved.id, generation: widget.generation);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not delete search. Retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.repository.runtime.startup,
      widget.repository.runtime.datasetGeneration,
    ]),
    builder: (context, _) => PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Saved searches'),
        content: SizedBox(
          width: double.maxFinite,
          child: StreamBuilder<List<SavedSearch>>(
            stream: _stream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Saved searches could not be loaded. Retry to refresh.',
                    ),
                    TextButton(
                      onPressed: () => setState(() => _stream = widget.repository.searches),
                      child: const Text('Retry'),
                    ),
                  ],
                );
              }
              if (!snapshot.hasData) {
                return const Text('Loading saved searches…');
              }
              if (snapshot.data!.isEmpty) {
                return const Text('No saved searches yet.');
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (!_ready)
                      Text(
                        'Transactions changed. Reopen saved searches to continue.',
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    for (final saved in snapshot.data!)
                      Builder(
                        builder: (context) {
                          DecodedSearch? decoded;
                          try {
                            decoded = SavedSearchCodec.decode(saved.queryJson);
                          } catch (_) {
                            /* Retain unreadable rows for explicit deletion. */
                          }
                          final supported = decoded is SupportedSearch ? decoded : null;
                          final issues = supported == null
                              ? const <QueryIssue>[]
                              : TransactionQueryEvaluator.validate(
                                  supported.query,
                                  searchContext(LedgerScope.of(context).state),
                                );
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  saved.name,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                if (supported == null)
                                  const Text(
                                    'Unsupported search format. Retained for a compatible version.',
                                  ),
                                if (issues.isNotEmpty)
                                  Text(
                                    'Needs review: ${issues.map((i) => i.message).join(' ')}',
                                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                                  ),
                                Wrap(
                                  children: [
                                    TextButton(
                                      onPressed: !_busy && _ready && widget.canLoad && supported != null
                                          ? () => Navigator.pop(context, saved)
                                          : null,
                                      child: const Text('Load'),
                                    ),
                                    TextButton(
                                      onPressed: !_busy && _ready
                                          ? () => showDialog<SavedSearch>(
                                              context: context,
                                              builder: (_) => _SearchNameDialog(
                                                repository: widget.repository,
                                                generation: widget.generation,
                                                ui: widget.ui,
                                                rename: saved,
                                              ),
                                            )
                                          : null,
                                      child: const Text('Rename'),
                                    ),
                                    TextButton(
                                      onPressed: !_busy && _ready ? () => _delete(saved) : null,
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  );
}
