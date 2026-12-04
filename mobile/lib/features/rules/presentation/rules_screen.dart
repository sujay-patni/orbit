import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/capture/capture.dart' show CaptureRepository;
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/features/rules/presentation/rules_editor.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// Recreate transient editors and dialogs for each dataset generation.
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final runtime = LedgerScope.read(context).runtime;
    return ValueListenableBuilder<int>(
      valueListenable: runtime.datasetGeneration,
      builder: (_, generation, _) => AmountEditorReveal(
        child: _RulesPage(
          key: ValueKey(generation),
          runtime: runtime,
          generation: generation,
        ),
      ),
    );
  }
}

class _RulesPage extends StatefulWidget {
  const _RulesPage({
    super.key,
    required this.runtime,
    required this.generation,
  });
  final OrbitRuntime runtime;
  final int generation;
  @override
  State<_RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<_RulesPage> {
  late final repository = RuleStore(
    widget.runtime,
    expectedDatasetGeneration: widget.generation,
  );
  StreamSubscription<List<CategorisationRule>>? subscription;
  List<CategorisationRule> rules = [];

  /// Rule id → trusted revision (F1 phase C; trust lives in capture settings, not in the rule).
  Map<String, int> trusted = const {};
  CategorisationRule? editing, deleting;
  int? editingRevision;
  bool loaded = false, busy = false;
  String? error;
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    listen();
  }

  void listen() {
    final current = ++epoch;
    unawaited(subscription?.cancel());
    loaded = false;
    subscription = repository.rules.listen(
      (value) {
        if (mounted && current == epoch) {
          setState(() {
            rules = value;
            loaded = true;
            error = null;
          });
          unawaited(loadTrust(current));
        }
      },
      onError: (Object _) {
        if (mounted && current == epoch) {
          setState(() {
            loaded = false;
            error = 'Rules could not be loaded. Retry to refresh.';
          });
        }
      },
      cancelOnError: true,
    );
  }

  Future<void> loadTrust(int current) async {
    try {
      final r = widget.runtime;
      final config = await CaptureRepository(r.db, r.boundary, r.datasetGeneration).config();
      if (mounted && current == epoch) {
        setState(() => trusted = {for (final t in config.trusted.values) t.ruleId: t.ruleRevision});
      }
    } catch (_) {
      // Trust is a hint here; Capture settings shows the real state.
    }
  }

  @override
  void dispose() {
    epoch++;
    unawaited(subscription?.cancel());
    super.dispose();
  }

  bool get canWrite => loaded && !busy && widget.runtime.startup.value is StartupReady;
  Future<void> mutate(Future<void> Function() action) async {
    if (!canWrite) return;
    setState(() => busy = true);
    try {
      await action();
      if (mounted) setState(() => error = null);
    } catch (e) {
      if (mounted) setState(() => error = ruleError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void move(int index, int destination) {
    final ids = rules.map((r) => r.id).toList();
    ids.insert(destination, ids.removeAt(index));
    final revisions = {for (final r in rules) r.id: r.revision};
    unawaited(mutate(() => repository.reorder(ids, revisions)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime.startup,
    builder: (_, _) {
      final options = RuleEditorOptions(LedgerScope.of(context).state);
      if (editing != null) {
        return RuleEditor(
          key: ValueKey(editing!.id),
          original: editing!,
          all: rules,
          options: options,
          busy: busy,
          canSave: canWrite,
          error: error,
          cancel: () {
            if (!busy) {
              setState(() {
                editing = null;
                error = null;
              });
            }
          },
          save: (candidate) => mutate(() async {
            await repository.save(candidate, editingRevision);
            if (mounted) setState(() => editing = null);
          }),
        );
      }
      final page = PageFrame(
        route: 'rules',
        onBack: deleting == null
            ? null
            : () {
                if (!busy) setState(() => deleting = null);
              },
        child: Column(
          children: [
            const OrbitTopBar(title: 'Categorisation rules', back: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'The first matching rule suggests choices for a new entry. Your own choices always win.',
                  ),
                  const Text('Saved transactions stay as they are.'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      onPressed: !canWrite
                          ? null
                          : () => setState(() {
                              editingRevision = null;
                              editing = CategorisationRule(
                                id: const Uuid().v4(),
                                name: '',
                                position: rules.isEmpty
                                    ? 0
                                    : rules.map((r) => r.position).reduce((a, b) => a > b ? a : b) + 1,
                                conditions: const RuleConditions(
                                  type: 'expense',
                                  text: '',
                                ),
                                actions: const RuleActions(),
                              );
                            }),
                      child: const Text('Create rule'),
                    ),
                  ),
                  if (!loaded)
                    Text(
                      error == null ? 'Loading rules…' : 'Rules unavailable',
                    ),
                  if (error != null) ...[
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(listen),
                      child: const Text('Retry'),
                    ),
                  ],
                  if (loaded && rules.isEmpty) const Text('No rules yet. Try “Swiggy → Food”.'),
                  for (final (index, rule) in rules.indexed)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Card.outlined(
                        key: ValueKey(rule.id),
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${index + 1}. ${rule.name}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                '${rule.enabled ? 'Enabled' : 'Disabled'} · ${rule.conditions.type} · contains “${rule.conditions.text}”',
                              ),
                              Text(
                                [
                                  if (rule.actions.categoryId != null)
                                    'Category: ${options.categoryNames[rule.actions.categoryId] ?? 'Unavailable'}',
                                  if (rule.actions.accountId != null)
                                    'Account: ${options.accountNames[rule.actions.accountId] ?? 'Unavailable'}',
                                  if (rule.actions.tagIds.isNotEmpty)
                                    'Tags: ${rule.actions.tagIds.map((id) => options.tagNames[id] ?? 'Unavailable').join(', ')}',
                                ].join(' · '),
                              ),
                              if (trusted.containsKey(rule.id)) ...[
                                Text(
                                  trusted[rule.id] == rule.revision
                                      ? 'Trusted: saves captured payments without review.'
                                      : 'Was trusted before this edit. Trust it again to keep saving automatically.',
                                ),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                    key: ValueKey('rules.trust.${rule.id}'),
                                    onPressed: () => OrbitShell.of(context).nav.push<void>('capture/setup'),
                                    child: const Text('Capture settings'),
                                  ),
                                ),
                              ],
                              if (_issues(rule, options).isNotEmpty)
                                Text(
                                  'Needs review: ${_issues(rule, options).join(' ')}',
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              Wrap(
                                spacing: 4,
                                children: [
                                  TextButton(
                                    onPressed: !canWrite
                                        ? null
                                        : () => setState(() {
                                            editingRevision = rule.revision;
                                            editing = rule;
                                          }),
                                    child: const Text('Edit / try'),
                                  ),
                                  TextButton(
                                    onPressed: !canWrite
                                        ? null
                                        : () => mutate(() async {
                                            await repository.save(
                                              rule.copyWith(
                                                enabled: !rule.enabled,
                                              ),
                                              rule.revision,
                                            );
                                          }),
                                    child: Text(
                                      rule.enabled ? 'Disable' : 'Enable',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: !canWrite ? null : () => setState(() => deleting = rule),
                                    child: const Text('Delete'),
                                  ),
                                  TextButton(
                                    onPressed: !canWrite || index == 0 ? null : () => move(index, index - 1),
                                    child: const Text('Move up'),
                                  ),
                                  TextButton(
                                    onPressed: !canWrite || index == rules.length - 1
                                        ? null
                                        : () => move(index, index + 1),
                                    child: const Text('Move down'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
      final captured = deleting;
      return captured == null
          ? page
          : RuleDialogOverlay(
              busy: busy,
              dismiss: () {
                if (!busy) setState(() => deleting = null);
              },
              dialog: AlertDialog(
                title: const Text('Delete rule?'),
                content: Text(
                  'Delete “${captured.name}”? Saved transactions stay as they are.',
                ),
                actions: [
                  TextButton(
                    onPressed: busy ? null : () => setState(() => deleting = null),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: !canWrite
                        ? null
                        : () => mutate(() async {
                            await repository.delete(
                              captured.id,
                              captured.revision,
                            );
                            if (mounted) setState(() => deleting = null);
                          }),
                    child: const Text('Delete'),
                  ),
                ],
              ),
              child: page,
            );
    },
  );

  List<String> _issues(CategorisationRule rule, RuleEditorOptions options) => RuleValidation.targetIssues(
    rule,
    RuleInput(
      type: rule.conditions.type,
      note: '',
      currency: rule.conditions.amount?.currency ?? options.targets.accounts[rule.actions.accountId]?.currency,
    ),
    options.targets,
  );
}
