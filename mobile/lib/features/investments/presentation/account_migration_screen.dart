import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/account_migration.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// The one-time update to platform × type accounts (investments rework, PLAN R.4, R.12): a preview of every
/// change, a backup first, one write, and Undo.
class AccountMigrationScreen extends StatefulWidget {
  const AccountMigrationScreen({super.key});

  /// Tests replace the backup step (host tests have no backup folder or key).
  @visibleForTesting
  static Future<void> Function()? backupOverride;

  @override
  State<AccountMigrationScreen> createState() => _AccountMigrationScreenState();
}

class _AccountMigrationScreenState extends State<AccountMigrationScreen> {
  bool running = false;
  String? error;

  Future<void> _apply() async {
    final runtime = LedgerScope.read(context).runtime;
    final messenger = ScaffoldMessenger.of(context);
    final repo = investments(context);
    setState(() {
      running = true;
      error = null;
    });
    Future<void> backup() async {
      if (AccountMigrationScreen.backupOverride case final f?) return f();
      if (!runtime.backups.status.configured) throw StateError('Turn on automatic backups in Backup first.');
      await runtime.backups.runNow();
    }

    final (undo, failed) = await repo.applyAccountMigration(backup);
    if (!mounted) return;
    if (undo == null) {
      setState(() {
        running = false;
        error = failed;
      });
      return;
    }
    Navigator.of(context).maybePop();
    OrbitSnackBar.showWithAction(
      messenger,
      content: const Text('Investment accounts updated. A backup was saved first.'),
      actionLabel: 'Undo',
      onAction: () async {
        final problem = await repo.undoAccountMigration(undo);
        messenger.showSnackBar(SnackBar(content: Text(problem ?? 'Update undone.')));
      },
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final ledger = LedgerScope.of(context).state;
      var n = 0;
      final (plan, failed) = AccountMigration.plan(view.snapshot, orbitData(ledger), () => 'preview-${n++}');
      final changes = plan != null && plan.hasChanges;
      return PageFrame(
        route: 'investments/migrate',
        child: OrbitScaffold(
          title: 'Update investment accounts',
          leading: OrbitLeading.back,
          bottomBar: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.gutter),
            child: OverflowBar(
              spacing: OrbitSpacing.s,
              overflowSpacing: OrbitSpacing.s,
              alignment: MainAxisAlignment.spaceBetween,
              children: [
                OrbitButton.secondary(
                  label: 'Not now',
                  wrapLabel: true,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                OrbitButton.primary(
                  key: const Key('migration-apply'),
                  label: running ? 'Updating…' : 'Back up and update',
                  wrapLabel: true,
                  onPressed: running || !changes ? null : _apply,
                ),
              ],
            ),
          ),
          body: !view.ready
              ? const LoadingState()
              : ListView(
                  key: const PageStorageKey('migration-list'),
                  padding: const EdgeInsets.only(bottom: OrbitSpacing.l),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(OrbitSpacing.gutter),
                      child: Text(
                        'Each platform gets one Stocks and one Mutual funds account, named after it. No transaction, '
                        'amount or balance changes. Orbit saves a backup first.',
                        style: OrbitText.dim(context, OrbitText.row),
                      ),
                    ),
                    if (error ?? failed case final message?)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
                        child: ValidationMessage(message),
                      ),
                    if (plan != null && !changes)
                      const EmptyState(title: 'Nothing to update', message: 'Your platform accounts are up to date.'),
                    if (plan != null && plan.renames.isNotEmpty)
                      OrbitSection(
                        title: 'Renamed',
                        children: [
                          for (final r in plan.renames)
                            OrbitListRow(
                              leading: const Icon(Icons.drive_file_rename_outline),
                              headline: r.to,
                              supporting: 'Was ${r.from}',
                            ),
                        ],
                      ),
                    if (plan != null && plan.unlinked.isNotEmpty)
                      OrbitSection(
                        title: 'Plain Investments accounts',
                        children: [
                          for (final name in plan.unlinked)
                            OrbitListRow(
                              leading: const Icon(Icons.link_off),
                              headline: name,
                              supporting: plan.detachedEntries == 0
                                  ? 'No longer part of a platform'
                                  : 'No longer part of a platform. Its ${plan.detachedEntries} '
                                        '${plan.detachedEntries == 1 ? 'entry stays' : 'entries stay'} as recorded.',
                              supportingLines: 2,
                            ),
                        ],
                      ),
                    if (plan != null && plan.removedPlatforms.isNotEmpty)
                      OrbitSection(
                        title: 'Platforms removed',
                        children: [
                          for (final name in plan.removedPlatforms)
                            OrbitListRow(
                              leading: const Icon(Icons.remove_circle_outline),
                              headline: name,
                              supporting: 'It has no accounts or holdings left',
                            ),
                        ],
                      ),
                    if (plan != null && plan.warnings.isNotEmpty)
                      OrbitSection(
                        title: 'Check these',
                        children: [
                          for (final w in plan.warnings)
                            OrbitListRow(
                              leading: Icon(Icons.warning_amber_outlined, color: Theme.of(context).colorScheme.error),
                              headline: w,
                              supportingLines: 2,
                            ),
                        ],
                      ),
                  ],
                ),
        ),
      );
    },
  );
}
