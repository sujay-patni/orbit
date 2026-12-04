import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart' show countOf;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';

/// The current stage of restore review.
sealed class RestoreReviewState {
  const RestoreReviewState();
}

class ReviewIdle extends RestoreReviewState {
  const ReviewIdle();
}

class ReviewLoading extends RestoreReviewState {
  const ReviewLoading(this.label);
  final String label;
}

class ReviewReady extends RestoreReviewState {
  const ReviewReady(this.prepared, {this.stale = false});
  final PreparedRestore prepared;
  final bool stale;
}

class ReviewConfirm extends RestoreReviewState {
  const ReviewConfirm(this.prepared);
  final PreparedRestore prepared;
}

class ReviewCommitting extends RestoreReviewState {
  const ReviewCommitting(this.prepared);
  final PreparedRestore prepared;
}

class ReviewIntegrity extends RestoreReviewState {
  const ReviewIntegrity(this.report);
  final IntegrityReport report;
}

class ReviewError extends RestoreReviewState {
  const ReviewError(this.message);
  final String message;
}

class ReviewComplete extends RestoreReviewState {
  const ReviewComplete();
}

class ReviewRecoveryRequired extends RestoreReviewState {
  const ReviewRecoveryRequired(this.message);
  final String message;
}

String _message(Object e, String fallback) => switch (e) {
  final StateError e => e.message,
  final ArgumentError e => '${e.message ?? fallback}',
  final FormatException e => e.message,
  _ => fallback,
};

/// The Backup page owns this controller. [dispose] discards any prepared token.
/// Dart futures cannot be cancelled, so a superseded result is ignored by its [_epoch] instead.
class RestoreReviewController extends ValueNotifier<RestoreReviewState> {
  RestoreReviewController(this.gateway) : super(const ReviewIdle());
  final RestoreGateway gateway;
  PreparedRestore? _prepared;
  bool _working = false;
  int _epoch = 0;

  Future<void> _run(
    Future<RestoreReviewState> Function() work,
    String fallback,
  ) async {
    final epoch = ++_epoch;
    _working = true;
    RestoreReviewState next;
    try {
      next = await work();
    } catch (e) {
      next = ReviewError(_message(e, fallback));
    } finally {
      if (epoch == _epoch) _working = false;
    }
    if (epoch == _epoch) {
      value = next;
    } else if (next is ReviewReady) {
      gateway.discard(next.prepared.token); // cancelled while preparing
    }
  }

  void load(Future<RestoreCandidate> Function() read) {
    if (_working || value is ReviewRecoveryRequired) return;
    _discard();
    value = const ReviewLoading('Reading and checking backup…');
    unawaited(
      _run(() async {
        final candidate = await read();
        _prepared = await gateway.prepare(candidate);
        return ReviewReady(_prepared!);
      }, 'The backup could not be checked.'),
    );
  }

  void inspectCurrent() {
    if (_working || value is ReviewRecoveryRequired) return;
    _discard();
    value = const ReviewLoading('Checking current data…');
    unawaited(
      _run(
        () async => ReviewIntegrity(await gateway.inspectCurrent()),
        'The data could not be checked.',
      ),
    );
  }

  void refresh() {
    final current = value;
    if (current is! ReviewReady || _working) return;
    value = const ReviewLoading('Refreshing comparison…');
    unawaited(
      _run(() async {
        _prepared = await gateway.refresh(current.prepared.token);
        return ReviewReady(_prepared!);
      }, 'The preview could not be refreshed.'),
    );
  }

  /// Early UI hint when the ledger changes underneath an open review; not the commit lock.
  void markStale() {
    switch (value) {
      case ReviewReady(:final prepared):
        value = ReviewReady(prepared, stale: true);
      case ReviewConfirm(:final prepared):
        value = ReviewReady(prepared, stale: true);
      default:
    }
  }

  void requestConfirmation() {
    final current = value;
    if (current is ReviewReady && !current.stale && current.prepared.preview.canReplace) {
      value = ReviewConfirm(current.prepared);
    }
  }

  void dismissConfirmation() {
    final current = value;
    if (current is ReviewConfirm) value = ReviewReady(current.prepared);
  }

  void commit() {
    final current = value;
    if (current is! ReviewConfirm || _working) return;
    value = ReviewCommitting(current.prepared);
    final epoch = ++_epoch;
    _working = true;
    unawaited(() async {
      RestoreCommitResult result;
      try {
        result = await gateway.commit(current.prepared.token);
      } catch (_) {
        // An unexpected failure is conservatively gated: data may be partly applied.
        result = const RestoreRecoveryRequired(
          'Replacement could not finish. Recovery is required before using the ledger.',
        );
      }
      _working = false;
      if (epoch != _epoch) return;
      value = switch (result) {
        RestoreSuccess() => () {
          _prepared = null;
          return const ReviewComplete();
        }(),
        RestoreStale() => ReviewReady(current.prepared, stale: true),
        RestoreBlocked(:final reason) => ReviewError(reason),
        RestoreFailed(:final reason) => ReviewError(reason),
        RestoreRecoveryRequired(:final reason) => ReviewRecoveryRequired(
          reason,
        ),
      };
    }());
  }

  /// A commit/recovery cannot be dismissed as though cancelling rolled back written data.
  void cancel() {
    if (value is ReviewCommitting || value is ReviewRecoveryRequired) return;
    _epoch++;
    _working = false;
    _discard();
    value = const ReviewIdle();
  }

  bool get locked => value is ReviewCommitting || value is ReviewRecoveryRequired;

  void _discard() {
    final p = _prepared;
    if (p != null) gateway.discard(p.token);
    _prepared = null;
  }

  @override
  void dispose() {
    _discard();
    super.dispose();
  }
}

/// Display names for backup record groups. Show unknown names as stored.
String tableLabel(String table) => switch (table) {
  'groups' => 'Account groups',
  'accounts' => 'Accounts',
  'categories' => 'Categories',
  'txs' => 'Entries',
  'recurring' => 'Repeats',
  'currencies' => 'Currencies',
  'bookmarks' => 'Bookmarks',
  'budgets' => 'Budgets',
  'tags' => 'Tags',
  'memos' => 'Memos',
  'savedSearches' => 'Saved searches',
  _ => table,
};

/// Restore review uses the hide-amounts setting.
class RestoreReviewScreen extends StatelessWidget {
  const RestoreReviewScreen({
    super.key,
    required this.controller,
    required this.amountLabel,
  });
  final RestoreReviewController controller;
  final String Function(int minor, String code) amountLabel;

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<RestoreReviewState>(
    valueListenable: controller,
    builder: (context, state, _) {
      final locked = controller.locked;
      Widget pad(Widget w) => Padding(padding: const EdgeInsets.all(20), child: w);
      final Widget body = switch (state) {
        ReviewLoading(:final label) => _Progress(label),
        ReviewCommitting() => const _Progress(
          'Replacing data and checking recovery state…',
        ),
        ReviewError(:final message) => pad(Text(message)),
        ReviewRecoveryRequired(:final message) => pad(
          Text('$message Reopen Orbit to retry recovery.'),
        ),
        ReviewIntegrity(:final report) => _IntegrityContent(report),
        ReviewComplete() => pad(
          const Text('Replacement complete. You can undo it from Backup.'),
        ),
        ReviewIdle() => const SizedBox.shrink(),
        ReviewReady(:final prepared, :final stale) => _PreviewContent(
          prepared: prepared,
          stale: stale,
          amount: amountLabel,
          onRefresh: controller.refresh,
          onContinue: controller.requestConfirmation,
          onCancel: controller.cancel,
        ),
        ReviewConfirm(:final prepared) => _PreviewContent(
          prepared: prepared,
          stale: false,
          amount: amountLabel,
          onRefresh: controller.refresh,
          onContinue: () {},
          onCancel: controller.cancel,
        ),
      };
      final page = Column(
        children: [
          OrbitTopBar(
            title: 'Review replacement',
            back: !locked,
            onBack: locked ? null : controller.cancel,
          ),
          Expanded(child: body),
        ],
      );
      return PageFrame(
        route: 'backup',
        // Recovery/commit cannot be cancelled through Back.
        onBack: locked ? () {} : controller.cancel,
        child: state is! ReviewConfirm
            ? page
            : Stack(
                children: [
                  page,
                  const ModalBarrier(color: Colors.black54, dismissible: false),
                  Center(
                    child: AlertDialog(
                      title: const Text('Replace all data?'),
                      content: Text(
                        'All current backed-up records and portable settings will be replaced with the reviewed data. '
                        '${countOf(state.prepared.preview.trashCount, 'recycle-bin entry', 'recycle-bin entries')} will be cleared. '
                        'A verified copy is saved first so you can undo the replacement. Undo cannot recover the old recycle bin.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: controller.dismissConfirmation,
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: controller.commit,
                          child: const Text('Replace all data'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      );
    },
  );
}

class _Progress extends StatelessWidget {
  const _Progress(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [const CircularProgressIndicator(), Text(label)],
    ),
  );
}

class _PreviewContent extends StatelessWidget {
  const _PreviewContent({
    required this.prepared,
    required this.stale,
    required this.amount,
    required this.onRefresh,
    required this.onContinue,
    required this.onCancel,
  });
  final PreparedRestore prepared;
  final bool stale;
  final String Function(int, String) amount;
  final VoidCallback onRefresh, onContinue, onCancel;

  @override
  Widget build(BuildContext context) {
    final preview = prepared.preview;
    final theme = Theme.of(context);
    final error = TextStyle(color: theme.colorScheme.error);
    Widget row(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: child,
    );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.all(20),
      child: Text(text, style: theme.textTheme.titleMedium),
    );
    return ListView(
      key: const PageStorageKey('restore-review'),
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(prepared.sourceLabel, style: theme.textTheme.titleMedium),
              const Text(
                'This replaces your current dataset. It does not add or merge records.',
              ),
              if (preview.firstDate != null && preview.lastDate != null)
                Text(
                  'Transactions: ${LocalDate.fromEpochMs(preview.firstDate!)} to ${LocalDate.fromEpochMs(preview.lastDate!)}',
                ),
              if (stale)
                Text(
                  'Data changed. Refresh and review the comparison before continuing.',
                  style: error,
                ),
              if (!preview.canReplace)
                Text(
                  'Resolve the blocking findings in the source backup before replacement.',
                  style: error,
                ),
              Text(
                '${countOf(preview.trashCount, 'recycle-bin entry', 'recycle-bin entries')} will be cleared and cannot be restored by Undo.',
              ),
              if (!preview.identitiesComparable)
                const Text(
                  'Record identities cannot be compared across these sources. Account names are not treated as matches.',
                ),
              if (preview.generatedRecurringCount > 0)
                Text(
                  'Includes ${countOf(preview.generatedRecurringCount, 'due recurring entry', 'due recurring entries')} prepared for this replacement.',
                ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: onRefresh,
                    child: const Text('Refresh'),
                  ),
                  TextButton(onPressed: onCancel, child: const Text('Cancel')),
                ],
              ),
              FilledButton(
                onPressed: !stale && preview.canReplace ? onContinue : null,
                child: const Text('Continue'),
              ),
              Text('Records', style: theme.textTheme.titleMedium),
            ],
          ),
        ),
        for (final t in preview.tables)
          row(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${tableLabel(t.table)}: ${t.before} → ${t.after}'),
                if (t.added != null)
                  Text(
                    '${t.added} added · ${t.removed} removed · ${t.changed} changed · ${t.unchanged} unchanged',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        heading('Ledger balances, including future entries'),
        for (final a in preview.accounts)
          row(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.name),
                Text(
                  '${a.beforeCurrency == null
                      ? 'Not present'
                      : a.before == null
                      ? 'Unavailable'
                      : amount(a.before!, a.beforeCurrency!)}'
                  ' → '
                  '${a.afterCurrency == null
                      ? 'Not present'
                      : a.after == null
                      ? 'Unavailable'
                      : amount(a.after!, a.afterCurrency!)}',
                ),
                if (a.delta != null && a.afterCurrency != null)
                  Text(
                    'Change: ${a.delta! > 0 ? '+' : ''}${amount(a.delta!, a.afterCurrency!)}',
                    style: theme.textTheme.bodySmall,
                  )
                else if (a.beforeCurrency != null && a.afterCurrency != null && a.beforeCurrency != a.afterCurrency)
                  Text(
                    'Currency changed; no numeric difference is shown.',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        if (preview.settings.isNotEmpty) heading('Portable settings'),
        for (final s in preview.settings) row(Text('${s.key}: ${s.before} → ${s.after}')),
        for (final w in preview.warnings) row(Text(w)),
        heading('Incoming data findings'),
        if (preview.incomingReport.findings.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text('No issues found by the available checks.'),
          ),
        for (final f in preview.incomingReport.findings) FindingContent(f),
        if (preview.currentReport.findings.isNotEmpty) ...[
          heading('Current data findings'),
          for (final f in preview.currentReport.findings) FindingContent(f),
        ],
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Checks report known structural issues and do not repair records or certify financial correctness.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _IntegrityContent extends StatelessWidget {
  const _IntegrityContent(this.report);
  final IntegrityReport report;
  @override
  Widget build(BuildContext context) => ListView(
    children: [
      Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          '${countOf(report.blockingCount, 'blocking finding')} · ${countOf(report.warningCount, 'warning')}',
        ),
      ),
      if (report.findings.isEmpty)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('No issues found by the available checks.'),
        ),
      for (final f in report.findings) FindingContent(f),
    ],
  );
}

class FindingContent extends StatefulWidget {
  const FindingContent(this.finding, {super.key});
  final Finding finding;
  @override
  State<FindingContent> createState() => _FindingContentState();
}

class _FindingContentState extends State<FindingContent> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final f = widget.finding;
    final theme = Theme.of(context);
    final samples = f.sampleIds.where((s) => s.trim().isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${f.severity == Severity.blocking ? 'Blocking' : 'Warning'} · ${f.table} · ${f.count}',
            style: theme.textTheme.labelLarge,
          ),
          Text(f.message),
          Text(
            f.code,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (samples.isNotEmpty) ...[
            TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(
                expanded ? 'Hide affected records' : 'Show affected records',
              ),
            ),
            if (expanded) ...[
              for (final s in samples) Text(s, style: theme.textTheme.bodySmall),
              if (f.count > f.sampleIds.length)
                Text(
                  'Showing ${f.sampleIds.length} of ${f.count} findings.',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ],
        ],
      ),
    );
  }
}
