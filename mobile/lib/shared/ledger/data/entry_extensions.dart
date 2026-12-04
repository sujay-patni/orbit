// F10 slice C, saving contract item 9: how other features open the entry editor prefilled and add actions to it
// without editing the entry form (`features/transactions/presentation/entry/`). R1 registers each feature's
// provider / action in the app wiring.
import 'package:flutter/widgets.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/capture/data/capture_prefill.dart';
import 'package:orbit/features/goals/presentation/goal_editor_action.dart';
import 'package:orbit/features/shared_money/presentation/sources/shared_bill_action.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Values a feature hands the editor for `edit/new?preset=prefill:<kind>:<id>`. Null = leave the editor's default.
/// Amounts are minor units in the account's currency (or [currency] when set).
class EntryPrefill {
  const EntryPrefill({
    this.type,
    this.dateMs,
    this.accountId,
    this.toAccountId,
    this.amountMinor,
    this.currency,
    this.note,
    this.description,
    this.categoryId,
    this.tags,
    this.source,
    this.accountFixed = false,
    this.merchant,
    this.sourceLabel,
  });

  final String? type, accountId, toAccountId, currency, note, description, categoryId, tags;
  final int? dateMs, amountMinor;

  /// Saved with the entry (`store.atomic(source: …)`): a retry of the same item answers "already saved".
  final EntrySource? source;

  /// The account came from the item itself (a bank SMS names it); the editor treats it as filled.
  final bool accountFixed;

  /// Rule hints for `RuleInput` (F1 extends the rules adapter to read them; the editor passes them through).
  final String? merchant, sourceLabel;
}

/// One per prefill kind (for example F1's `capture`).
abstract class EntryPrefillProvider {
  const EntryPrefillProvider();

  /// The kind in `prefill:<kind>:<id>`.
  String get kind;

  /// The item's values, or null when it no longer exists (the editor says so and opens empty).
  /// Read-only: may run more than once for one editor (on open and again at save).
  Future<EntryPrefill?> load(String id);

  /// Runs inside the same transaction as the save, after the entries are written: mark the item resolved here
  /// with `w.db` (own tables only). A refusal (`w.refuse`) or an error rolls back the save too.
  Future<void> onSaved(LedgerWriter w, String id, List<String> savedIds) async {}
}

/// A feature's entry point shown on a saved entry in the editor (for example F6 "Link to goal"). The editor lists
/// it as a row in the saved entry's More section.
class EditorAction {
  const EditorAction({
    required this.id,
    required this.label,
    required this.icon,
    required this.run,
    this.appliesTo,
    this.offerAfterSave = false,
  });
  final String id, label;
  final IconData icon;

  /// Opt-in (F3 D-F3-5, for F4's "Split this bill"): after Save of a new entry it [appliesTo], the "Saved"
  /// snackbar offers this action, which then runs with the saved entry. Continue never offers it. The editor
  /// writes nothing beyond its normal save.
  final bool offerAfterSave;

  /// Null = every saved entry.
  final bool Function(Tx entry)? appliesTo;

  /// Opens the feature's own screen or command; writes go through that feature's engine or `store.atomic`.
  final Future<void> Function(BuildContext context, Tx entry) run;
}

/// The registered prefill providers and editor actions. Empty by default (0.4.2 behaviour).
class EditorExtensions {
  const EditorExtensions({this.prefills = const [], this.actions = const []});
  final List<EntryPrefillProvider> prefills;
  final List<EditorAction> actions;

  EntryPrefillProvider? prefill(String kind) => prefills.where((p) => p.kind == kind).firstOrNull;
  List<EditorAction> actionsFor(Tx entry) => [
    for (final a in actions)
      if (a.appliesTo?.call(entry) ?? true) a,
  ];
}

/// The app's registered editor extensions (R1, 13 Nov: each feature adds its own one line here in its own branch,
/// like `appLedgerGuards`; R1 checks the lines at merge). Prefill kinds and action ids must be unique.
EditorExtensions appEditorExtensions(OrbitRuntime runtime) {
  final prefills = <EntryPrefillProvider>[
    CapturePrefill(runtime), // F1, kind `capture`
    GoalTransferPrefill(runtime), // F6, kind `goal-transfer`
  ];
  final actions = <EditorAction>[
    sharedBillAction(), // F5, id `shared-bill`
    linkToGoalAction(), // F6, id `goal-link`
  ];
  return EditorExtensions(prefills: prefills, actions: actions);
}
