import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/cards.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/preconditions.dart' show RuleViolation;
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_learning.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_prefill.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_account_picker.dart';
import 'package:orbit/features/capture/presentation/capture_review_sheet.dart';
import 'package:orbit/features/rules/rules.dart' show RuleStore;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Capture inbox (F1 phase A, route `capture`). Review opens the existing prefilled editor; its atomic
/// save resolves the item. Items without warnings can be approved with one tap, or selected and approved
/// together (dry run first); the last approve can be undone. Account mapping and dismissal stay in the
/// capture repository.
class CaptureInboxScreen extends StatelessWidget {
  const CaptureInboxScreen({super.key, this.bridge});

  /// Native bridge; tests pass a fake.
  final CaptureBridge? bridge;

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.read(context);
    final runtime = store.runtime;
    // PageFrame gives the page its Scaffold / Material (device wave: without it every ListTile and button failed).
    return PageFrame(
      route: 'capture',
      child: ValueListenableBuilder<int>(
        valueListenable: runtime.datasetGeneration,
        builder: (_, generation, _) {
          final repository = CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration);
          return CaptureInbox(
            key: ValueKey(generation),
            repository: repository,
            approvals: CaptureApprovals(store, repository),
            learner: CaptureLearner(store, repository, RuleStore(runtime, expectedDatasetGeneration: generation)),
            bridge: bridge ?? platformCaptureBridge(),
            capturePassGuard: runtime.capturePassGuard,
            generation: generation,
            accounts: () => LedgerScope.read(context).state.accounts,
            onOpenSetup: () => OrbitShell.of(context).nav.push<void>('capture/setup'),
            onReviewItem: (id) async => OrbitShell.of(context).nav.newTx(preset: CapturePrefill.preset(id)),
            onCreateAccount: (name, kind, currency) => OrbitShell.of(context).nav.push<String>(
              Uri(
                path: 'accountEdit/new',
                queryParameters: {'name': name, 'kind': kind, 'currency': currency},
              ).toString(),
            ),
          );
        },
      ),
    );
  }
}

/// The inbox body, independent of the app shell so it can be tested with an in-memory database.
class CaptureInbox extends StatefulWidget {
  const CaptureInbox({
    super.key,
    required this.repository,
    required this.bridge,
    required this.generation,
    required this.accounts,
    this.onOpenSetup,
    this.onReviewItem,
    this.onCreateAccount,
    this.approvals,
    this.learner,
    this.capturePassGuard,
  });
  final CaptureRepository repository;

  /// "Use this next time" after Review. Null: not offered.
  final CaptureLearner? learner;

  /// One-tap / batch approve and Undo. Null: approve is not offered.
  final CaptureApprovals? approvals;
  final CaptureBridge bridge;
  final CapturePassGuard Function()? capturePassGuard;
  final int generation;
  final List<Account> Function() accounts;

  /// Opens Capture setup; completes when the person comes back, and the inbox then refreshes (settings may have
  /// changed: capture turned on, sources, SMS, trust).
  final Future<void> Function()? onOpenSetup;
  final Future<void> Function(String id)? onReviewItem;
  final Future<String?> Function(String name, String groupKind, String currency)? onCreateAccount;

  @override
  State<CaptureInbox> createState() => _CaptureInboxState();
}

class _CaptureInboxState extends State<CaptureInbox> {
  List<CaptureItem> items = const [];
  CaptureConfig config = CaptureConfig.empty;
  bool loaded = false, busy = false;
  final selected = <String>{};
  Set<String> offeredIds = const {};
  Set<String> transferIds = const {};
  final defaultPreviews = <String, CaptureReview>{};

  /// Entries saved by the last approve / batch, for Undo.
  List<String> lastSaved = const [];

  /// "Saved automatically" in the last [autoDays] days, with the entries still in the ledger (for Undo).
  List<(CaptureItem, List<String>)> autoSaved = const [];
  static const autoDays = 7;
  String? error;
  StreamSubscription<void>? arrivals;

  @override
  void initState() {
    super.initState();
    arrivals = widget.bridge.arrivals.listen((_) => unawaited(refresh(drain: true)));
    unawaited(refresh(drain: true));
  }

  @override
  void dispose() {
    unawaited(arrivals?.cancel());
    super.dispose();
  }

  Future<void> refresh({bool drain = false}) async {
    try {
      final canProcess = widget.capturePassGuard?.call();
      if (drain) await widget.repository.drainAndProcess(widget.bridge, canProcess: canProcess);
      await widget.repository.reassess(expectedGeneration: widget.generation, canProcess: canProcess);
      final approvals = widget.approvals;
      // Trusted rules (phase C): same block and source as Approve; refused items stay for review.
      if (approvals != null && canProcess?.call() != false) await approvals.autoSave(generation: widget.generation);
      final c = await widget.repository.config();
      final open = await widget.repository.openItems();
      final offered = await approvals?.offeredIds(open) ?? const <String>{};
      final transferReviews = await approvals?.transferReviewIds(open) ?? const <String>{};
      final auto = <(CaptureItem, List<String>)>[];
      if (approvals != null) {
        for (final i in await widget.repository.autoSavedRecently(days: autoDays)) {
          auto.add((i, await approvals.activeEntries(i)));
        }
      }
      if (!mounted) return;
      setState(() {
        config = c;
        items = open;
        autoSaved = auto;
        offeredIds = offered;
        transferIds = transferReviews;
        selected.retainAll(offered);
        final revisions = {for (final item in open) item.id: item.revision};
        defaultPreviews.removeWhere((id, preview) => revisions[id] != preview.item.revision);
        loaded = true;
        error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loaded = true;
        error = 'Captured payments could not be loaded. Retry to refresh.';
      });
    }
  }

  Future<void> openSetup() async {
    await widget.onOpenSetup?.call();
    if (mounted) await refresh(drain: true);
  }

  Future<void> run(Future<void> Function() action, String failure) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      await refresh();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure)));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseAccount(AccountHint hint) => run(() async {
    await editCaptureAccountMapping(
      context,
      hint: hint,
      current: config.mappings[hint.code],
      accounts: widget.accounts(),
      repository: widget.repository,
      generation: widget.generation,
    );
  }, 'The account mapping could not be saved. Try again.');

  Future<void> createAccount(CaptureItem item) => run(() async {
    final hint = item.payment.account!;
    final kind = switch (hint.kind) {
      AccountKind.card => GroupKind.card,
      AccountKind.wallet => GroupKind.wallet,
      AccountKind.bank || AccountKind.upi => GroupKind.bank,
    };
    final issuer = describeHint(
      AccountHint(issuer: hint.issuer, kind: hint.kind),
      custom: config.customSources,
    );
    final name = hint.last4 == null ? issuer : '$issuer ••${hint.last4}';
    final created = await widget.onCreateAccount!(name, kind, item.payment.currency);
    if (created == null || !mounted) return;
    final mapped = await widget.repository.mapCreatedAccount(
      item,
      created,
      groupKind: kind,
      expectedGeneration: widget.generation,
    );
    if (!mapped && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Account created. Use Choose account to review the mapping.')),
      );
    }
  }, 'The account mapping could not be saved. Reopen Capture to review it.');

  Future<void> toggleDefaults(CaptureItem item, bool checked) async {
    if (!checked) {
      setState(() => defaultPreviews.remove(item.id));
      return;
    }
    await run(() async {
      final preview = await widget.approvals!.prepareReview(item);
      if (mounted) setState(() => defaultPreviews[item.id] = preview);
    }, 'The captured values changed. Refresh and try again.');
  }

  Future<void> review(CaptureItem item, {bool pair = false}) => run(() async {
    final approvals = widget.approvals;
    if (!pair) {
      final defaults = defaultPreviews[item.id];
      if (defaults?.canSave == true) {
        await saveReview(approvals!, defaults!, pair: false);
        return;
      }
      await reviewManual(item);
      return;
    }
    final preview = await approvals!.prepareReview(item, pair: true);
    if (!mounted) return;
    final choice = await showCaptureTransferReview(context, preview: preview, accounts: widget.accounts());
    if (choice == null || !mounted) return;
    if (choice.action == CaptureReviewAction.link) {
      final outcome = await approvals.linkTyped(preview.item, preview.existing!.id, generation: widget.generation);
      if (!mounted) return;
      final message = outcome is NotApproved ? outcome.reason : 'Linked to the existing entry.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } else {
      await saveReview(approvals, preview, pair: true, note: choice.note);
    }
  }, 'This item changed. Refresh and try again.');

  Future<void> saveReview(CaptureApprovals approvals, CaptureReview preview, {required bool pair, String? note}) async {
    final outcome = await approvals.saveReview(preview, generation: widget.generation, note: note);
    if (!mounted) return;
    defaultPreviews.remove(preview.item.id);
    switch (outcome) {
      case Saved(:final ids):
        lastSaved = ids;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(pair ? 'Transfer saved.' : 'Entry saved.')),
        );
      case Refused(:final message) || Failed(:final message):
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      case AlreadySaved():
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This payment was already saved.')));
    }
  }

  Future<void> reviewManual(CaptureItem item) async {
    final current = await widget.repository.item(item.id);
    if (!mounted) return;
    if (widget.repository.generation.value != widget.generation ||
        current == null ||
        current.state != ItemState.open ||
        current.revision != item.revision) {
      await refresh();
      throw StateError('Captured payment changed.');
    }
    final learner = widget.learner;
    final before = learner == null ? null : await learner.proposal(current);
    await widget.onReviewItem!(item.id);
    if (learner == null || before == null || !mounted) return;
    final offer = await learner.afterReview(current, before);
    if (offer == null || !mounted) return;
    await offerRule(learner, offer);
  }

  /// "Use this next time": a normal rule, never trusted from here (trust is in Capture settings).
  Future<void> offerRule(CaptureLearner learner, LearnSuggestion offer) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Use this next time?'),
        content: Text(
          'Payments to ${offer.merchant} will get ${learner.categoryName(offer.categoryId)}. '
          'You still review them; you can change the rule in Rules.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
          TextButton(
            key: const ValueKey('capture.learn.yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Use this next time'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await learner.create(offer);
      messenger.showSnackBar(const SnackBar(content: Text('Rule saved. Find it in Rules.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is RuleViolation ? e.message : 'The rule could not be saved.')));
    }
  }

  /// "Already entered": pick which typed entry this payment is; it is linked, not saved again.
  Future<void> linkTyped(CaptureItem item) async {
    final approvals = widget.approvals!;
    final candidates = approvals.typedCandidates(item);
    if (busy || candidates.isEmpty) return;
    final names = {for (final a in widget.accounts()) a.id: a.name};
    final privacy = AmountPrivacy.of(context);
    String day(int ms) {
      final d = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    }

    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text('Which entry is ${describe(item)}?', style: OrbitText.on(context, OrbitText.section)),
            ),
            for (final t in candidates)
              ListTile(
                key: ValueKey('capture.typed.${t.id}'),
                title: Text(t.note.isEmpty ? (names[t.accountId] ?? 'Entry') : t.note),
                subtitle: Text(
                  [
                    day(t.date),
                    ?names[t.accountId],
                    if (item.match.typedDeltas[t.id] case final delta?)
                      '${privacy.show(_formatDifference(delta, item.payment.currency))} different',
                  ].join(' · '),
                  style: OrbitText.dim(context, OrbitText.rowSecondary),
                ),
                trailing: Text(privacy.show(moneyAbs(_candidateAmount(item, t), item.payment.currency))),
                onTap: () => Navigator.of(context).pop(t.id),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => busy = true);
    final outcome = await approvals.linkTyped(item, picked, generation: widget.generation);
    await refresh();
    if (!mounted) return;
    setState(() => busy = false);
    OrbitShell.showMessage(context, switch (outcome) {
      Approved() || ApprovedEarlier() => 'Marked as already entered. Nothing new was saved.',
      NotApproved(:final reason) => reason,
    });
  }

  String _formatDifference(int delta, String currency) {
    final amount = moneyAbs(delta, currency);
    return delta % 100 == 0 ? amount.substring(0, amount.length - 3) : amount;
  }

  int _candidateAmount(CaptureItem item, Tx tx) =>
      item.payment.direction == PaymentDirection.credit && tx.type == TxType.transfer
      ? tx.toAmount ?? tx.amount
      : tx.amount.abs();

  Future<void> resolveDuplicate(CaptureItem item) => run(() async {
    final other = await widget.repository.item(item.match.duplicateOf!);
    if (!mounted) return;
    final bool? merge = await showDialog<bool>(
      context: context,
      builder: (context) {
        final privacy = AmountPrivacy.of(context);
        final currency = item.payment.currency;
        String money(int value) => privacy.show(moneyAbs(value, currency));
        return AlertDialog(
          title: const Text('Possible duplicate'),
          content: Text(
            other == null
                ? 'The other capture is no longer available. Keep this payment for review.'
                : 'Maybe the same payment as ${money(other.payment.amount)} at ${other.payment.counterparty ?? 'an unknown merchant'}. '
                      '${privacy.show(_formatDifference((other.payment.amount - item.payment.amount).abs(), currency))} different.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep both')),
            if (other != null) TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Merge')),
          ],
        );
      },
    );
    if (merge == null || !mounted) return;
    await widget.repository.resolveDuplicate(item, merge: merge, expectedGeneration: widget.generation);
  }, 'Could not resolve the duplicate. Refresh and try again.');

  /// Undo for one automatically saved payment: its entry goes to the bin; the item stays saved (ruling 34).
  Future<void> undoAuto(List<String> ids) async {
    if (busy || ids.isEmpty) return;
    setState(() => busy = true);
    final r = await widget.approvals!.undo(ids, generation: widget.generation);
    await refresh();
    if (!mounted) return;
    setState(() => busy = false);
    OrbitShell.showMessage(
      context,
      r is Saved
          ? 'Moved to the bin. Restore from the bin to bring it back.'
          : 'Could not undo. The entry is unchanged.',
    );
  }

  String describe(CaptureItem item) {
    final p = item.payment;
    final amount = AmountPrivacy.of(context).show(moneyAbs(p.amount, p.currency));
    return '${p.counterparty ?? 'Payment'} $amount';
  }

  Future<void> approve(List<CaptureItem> chosen) async {
    final approvals = widget.approvals!;
    if (busy || chosen.isEmpty) return;
    setState(() => busy = true);
    try {
      var toSave = chosen;
      if (chosen.length > 1) {
        final forecast = await approvals.check(chosen, generation: widget.generation);
        if (!mounted) return;
        if (forecast.refused.isNotEmpty) {
          final byId = {for (final i in chosen) i.id: i};
          final go = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('${forecast.refused.length} of ${chosen.length} cannot be saved'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final r in forecast.refused)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${describe(byId[r.itemId]!)}: ${r.reason}',
                        style: OrbitText.dim(context, OrbitText.rowSecondary),
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
                if (forecast.refused.length < chosen.length)
                  TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Save the rest')),
              ],
            ),
          );
          if (go != true || !mounted) return;
          // Everything not refused: saved-earlier items go through too, so they are closed.
          final refused = {for (final r in forecast.refused) r.itemId};
          toSave = [
            for (final i in chosen)
              if (!refused.contains(i.id)) i,
          ];
        }
      }
      final run = await approvals.approveAll(toSave, generation: widget.generation);
      lastSaved = run.entryIds;
      selected.clear();
      await refresh();
      if (!mounted) return;
      final saved = run.approved.length;
      final parts = [
        if (saved > 0) saved == 1 ? 'Saved 1 entry' : 'Saved $saved entries',
        if (run.earlier > 0) run.earlier == 1 ? '1 was already saved' : '${run.earlier} were already saved',
        if (run.refused.isNotEmpty)
          run.refused.length == 1 ? run.refused.single.reason : '${run.refused.length} need a look',
      ];
      final message = parts.isEmpty ? 'Nothing saved' : parts.join(' · ');
      if (lastSaved.isEmpty) {
        OrbitShell.showMessage(context, message);
      } else {
        OrbitShell.showUndo(context, message, () => unawaited(undo()));
      }
    } catch (_) {
      if (mounted) OrbitShell.showMessage(context, 'Could not save. Refresh and try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Moves the last approve's entries to the bin. The items stay saved (R1 ruling 34): restore from the bin.
  Future<void> undo() async {
    final ids = lastSaved;
    if (ids.isEmpty || widget.approvals == null) return;
    lastSaved = const [];
    final r = await widget.approvals!.undo(ids, generation: widget.generation);
    await refresh();
    if (!mounted) return;
    OrbitShell.showMessage(
      context,
      r is Saved
          ? 'Moved to the bin. Restore from the bin to bring it back.'
          : 'Could not undo. The entries are unchanged.',
    );
  }

  /// "Saved automatically" (trusted rules): newest first, each with Undo while its entry is in the ledger.
  Widget autoSection() => Column(
    key: const ValueKey('capture.auto'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(
          'Saved automatically',
          style: OrbitText.dim(context, OrbitText.rowSecondary).copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      for (final (item, ids) in autoSaved)
        ListTile(
          key: ValueKey('capture.auto.${item.id}'),
          title: Text(describe(item)),
          subtitle: Text(
            ids.isEmpty ? 'In the bin' : 'Saved by a trusted rule',
            style: OrbitText.dim(context, OrbitText.rowSecondary),
          ),
          trailing: ids.isEmpty
              ? null
              : TextButton(onPressed: busy ? null : () => undoAuto(ids), child: const Text('Undo')),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final names = {for (final a in widget.accounts()) a.id: a.name};
    final Widget body;
    if (!loaded) {
      body = const Center(child: CircularProgressIndicator());
    } else if (error != null) {
      body = ListView(
        // Explicit: a null padding would add the status-bar inset again under the bar (§3.9).
        padding: EdgeInsets.zero,
        children: [
          EmptyNote(error!),
          Center(
            child: TextButton(onPressed: () => refresh(drain: true), child: const Text('Retry')),
          ),
        ],
      );
    } else if (items.isEmpty && autoSaved.isEmpty) {
      body = ListView(
        // Explicit: a null padding would add the status-bar inset again under the bar (§3.9).
        padding: EdgeInsets.zero,
        children: [
          EmptyNote(
            config.settings.enabled ? 'Nothing to review. New payments appear here when Orbit is open.' : 'Automatic capture is not set up yet. Orbit can read payment notifications from the apps you choose, on this phone only.',
          ),
          if (!config.settings.enabled && widget.onOpenSetup != null)
            Center(
              child: TextButton(onPressed: openSetup, child: const Text('Set up')),
            ),
        ],
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => refresh(drain: true),
        child: ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: items.length + (autoSaved.isEmpty ? 0 : 1),
          separatorBuilder: (_, _) => Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
          itemBuilder: (context, i) {
            if (i == items.length) return autoSection();
            final canApprove = offeredIds.contains(items[i].id);
            final duplicate = items[i].match.duplicateOf != null;
            final defaults = defaultPreviews[items[i].id];
            final defaultCategory = widget.approvals?.store.state.categories
                .where((category) => category.id == defaults?.proposal?.categoryId)
                .firstOrNull
                ?.name;
            final row = _ItemRow(
              key: ValueKey('capture.item.${items[i].id}'),
              item: items[i],
              accountName: names[items[i].match.accountId],
              customSources: config.customSources,
              busy: busy,
              onApprove: canApprove ? () => approve([items[i]]) : null,
              refundOf: widget.approvals?.refundPurchase(items[i]),
              onAlreadyEntered: !duplicate && widget.approvals != null && items[i].match.typedCandidates.isNotEmpty
                  ? () => linkTyped(items[i])
                  : null,
              onReview: duplicate || (widget.onReviewItem == null && defaults?.canSave != true)
                  ? null
                  : () => review(items[i]),
              onToggleDefaults: duplicate || widget.approvals == null
                  ? null
                  : (checked) => toggleDefaults(items[i], checked),
              useDefaults: defaults?.canSave == true,
              defaultsDetail: defaults?.problem ?? (defaultCategory == null ? null : 'Category: $defaultCategory'),
              onReviewTransfer: duplicate || !transferIds.contains(items[i].id)
                  ? null
                  : () => review(items[i], pair: true),
              onResolveDuplicate: duplicate ? () => resolveDuplicate(items[i]) : null,
              onChooseAccount: items[i].payment.account == null ? null : () => chooseAccount(items[i].payment.account!),
              onCreateAccount:
                  widget.onCreateAccount != null &&
                      items[i].match.accountId == null &&
                      (items[i].payment.account?.issuer.trim().isNotEmpty ?? false)
                  ? () => createAccount(items[i])
                  : null,
              onDismiss: () => run(
                () => widget.repository.dismiss(
                  items[i].id,
                  expectedRevision: items[i].revision,
                  expectedGeneration: widget.generation,
                ),
                'This item changed. Refresh and try again.',
              ),
            );
            if (!canApprove) return row;
            return SelectableRow(
              key: ValueKey('capture.select.${items[i].id}'),
              selected: selected.contains(items[i].id),
              onChanged: (on) => setState(() => on ? selected.add(items[i].id) : selected.remove(items[i].id)),
              child: row,
            );
          },
        ),
      );
    }
    final chosen = [
      for (final i in items)
        if (selected.contains(i.id)) i,
    ];
    return Column(
      children: [
        OrbitTopBar(
          title: 'Capture',
          back: true,
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: busy ? null : () => refresh(drain: true),
              icon: const Icon(Icons.refresh),
            ),
            if (widget.onOpenSetup != null)
              IconButton(
                tooltip: 'Capture setup',
                onPressed: openSetup,
                icon: const Icon(Icons.settings_outlined),
              ),
          ],
        ),
        Expanded(child: body),
        if (chosen.isNotEmpty)
          ActionBar(
            secondaryLabel: 'Clear',
            onSecondary: busy ? null : () => setState(selected.clear),
            primaryLabel: chosen.length == 1 ? 'Approve 1' : 'Approve ${chosen.length}',
            onPrimary: busy ? null : () => approve(chosen),
          ),
      ],
    );
  }
}

String warningText(MatchWarning w) => switch (w) {
  MatchWarning.noAccount => 'Choose the account',
  MatchWarning.accountMissing => 'The mapped account was deleted',
  MatchWarning.reviewOnly => 'Unfamiliar format: check the details',
  MatchWarning.foreignCurrency => 'Different currency from the account',
  MatchWarning.possibleDuplicate => 'Possible duplicate payment',
  MatchWarning.typedCandidate => 'Looks like an entry you already typed',
  MatchWarning.possibleTransfer => 'Possible transfer between your accounts',
  MatchWarning.transferPair => 'Transfer between your accounts',
  MatchWarning.refundUnmatched => 'Refund: the purchase was not found. Check the category',
};

String _dayMonth(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.accountName,
    this.customSources = const {},
    required this.busy,
    required this.onChooseAccount,
    required this.onDismiss,
    required this.onReview,
    this.onReviewTransfer,
    this.onToggleDefaults,
    this.useDefaults = false,
    this.defaultsDetail,
    this.onApprove,
    this.onAlreadyEntered,
    this.onResolveDuplicate,
    this.onCreateAccount,
    this.refundOf,
  });
  final CaptureItem item;

  /// D6: the purchase this refund belongs to, if found.
  final Tx? refundOf;
  final String? accountName;
  final Map<String, CaptureSource> customSources;
  final bool busy;
  final VoidCallback? onChooseAccount;
  final VoidCallback? onCreateAccount;
  final VoidCallback onDismiss;
  final VoidCallback? onReview;
  final VoidCallback? onReviewTransfer;
  final ValueChanged<bool>? onToggleDefaults;
  final bool useDefaults;
  final String? defaultsDetail;

  /// One-tap approve; only for items without warnings.
  final VoidCallback? onApprove;

  /// "Already entered": link to a typed entry; only when there are candidates.
  final VoidCallback? onAlreadyEntered;
  final VoidCallback? onResolveDuplicate;

  @override
  Widget build(BuildContext context) {
    final p = item.payment;
    final debit = p.direction == PaymentDirection.debit;
    final amount = AmountPrivacy.of(context).show('${debit ? '−' : '+'}${moneyAbs(p.amount, p.currency)}');
    final when = DateTime.fromMillisecondsSinceEpoch(item.occurredAt);
    final whenText =
        '${when.day.toString().padLeft(2, '0')}/${when.month.toString().padLeft(2, '0')} '
        '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    final account =
        accountName ?? (p.account == null ? 'Account unknown' : describeHint(p.account!, custom: customSources));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.counterparty ?? _kindLabel(p.kind),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OrbitText.on(context, OrbitText.row),
                ),
              ),
              Text(amount, style: OrbitText.amount.copyWith(color: debit ? MoneyColors.expense : MoneyColors.income)),
              const SizedBox(width: 8),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '$account · $whenText · ${item.evidence.length == 1 ? '1 message' : '${item.evidence.length} messages'}',
            style: OrbitText.dim(context, OrbitText.rowSecondary),
          ),
          if (refundOf case final t?)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Refund of ${t.note.isEmpty ? 'a purchase' : t.note} on ${_dayMonth(t.date)}',
                key: ValueKey('capture.refund.${item.id}'),
                style: OrbitText.dim(context, OrbitText.rowSecondary),
              ),
            ),
          if (p.confidence != null && !p.reviewOnly)
            Text("Read by Orbit's general reader", style: OrbitText.dim(context, OrbitText.rowSecondary)),
          for (final w in item.match.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(warningText(w), style: OrbitText.dim(context, OrbitText.rowSecondary)),
            ),
          if (onToggleDefaults != null)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Save with defaults'),
              subtitle: defaultsDetail == null ? null : Text(defaultsDetail!),
              value: useDefaults,
              onChanged: busy ? null : (value) => onToggleDefaults!(value ?? false),
            ),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (onApprove != null) TextButton(onPressed: busy ? null : onApprove, child: const Text('Approve')),
              if (onReviewTransfer != null)
                TextButton(onPressed: busy ? null : onReviewTransfer, child: const Text('Review transfer')),
              if (onReview != null)
                TextButton(onPressed: busy ? null : onReview, child: Text(useDefaults ? 'Save' : 'Review / Save')),
              if (onResolveDuplicate != null)
                TextButton(onPressed: busy ? null : onResolveDuplicate, child: const Text('Resolve duplicate')),
              if (onAlreadyEntered != null)
                TextButton(onPressed: busy ? null : onAlreadyEntered, child: const Text('Already entered')),
              if (onChooseAccount != null)
                TextButton(
                  onPressed: busy ? null : onChooseAccount,
                  child: Text(item.match.accountId == null ? 'Choose account' : 'Change account'),
                ),
              if (onCreateAccount != null)
                TextButton(onPressed: busy ? null : onCreateAccount, child: const Text('Create account')),
              TextButton(onPressed: busy ? null : onDismiss, child: const Text('Dismiss')),
            ],
          ),
        ],
      ),
    );
  }

  static String _kindLabel(PaymentKind k) => switch (k) {
    PaymentKind.expense => 'Payment',
    PaymentKind.income => 'Money received',
    PaymentKind.cardRepayment => 'Card bill payment',
    PaymentKind.walletTopUp => 'Wallet top-up',
    PaymentKind.refund => 'Refund',
    PaymentKind.reversal => 'Reversal',
  };
}
