import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/currency_grouping.dart';
import 'package:orbit/features/onboarding/domain/setup_presets.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

/// Whether the ledger holds anything a person made. Orbit's own system categories and the seeded
/// currency do not count.
bool ledgerIsEmpty(LedgerView s) =>
    s.accounts.isEmpty && s.txs.isEmpty && s.recurring.isEmpty && s.categories.every((c) => c.isSystem);

/// A restore supersedes local progress. A setup in progress can already have created ledger data.
enum SetupDecision { show, markDone }

SetupDecision setupDecision({required LedgerView ledger, SetupProgress? progress, bool restored = false}) =>
    !restored && (progress != null || ledgerIsEmpty(ledger)) ? SetupDecision.show : SetupDecision.markDone;

/// One chosen account from the accounts step.
typedef ChosenAccount = ({AccountPreset preset, String name, int openingMinor});

/// Writes setup steps through the ledger store using identities scoped to this setup session.
class SetupWriter {
  SetupWriter(this.store, this.progress) : _generation = store.stateGeneration;
  final LedgerStore store;
  final SetupProgress progress;
  final int _generation;

  LedgerView get _s => store.state;

  /// Step 1. Null when done; else the refusal (the ledger already has accounts or entries).
  Future<String?> currency(CurrencyChoice c) async {
    if (_s.mainCurrency == c.code && _s.currencies.length == 1) return null;
    return store.setFirstMainCurrency(c.code, c.name, c.symbol);
  }

  /// Step 2.
  Future<void> grouping(String value) => store.updateSettings(_s.settings.copyWith(digitGrouping: value));

  /// The id of a group of [kind], creating it when there is none. Setup always creates the preset groups,
  /// so Add account never opens with an empty group list (finding 2).
  Future<String> ensureGroup(String kind) async {
    final existing = _s.groups.where((g) => g.kind == kind).firstOrNull;
    if (existing != null) return existing.id;
    final order = _s.groups.isEmpty ? 0 : _s.groups.map((g) => g.sortOrder).reduce((a, b) => a > b ? a : b) + 1;
    final g = AccountGroup(id: const Uuid().v4(), name: groupNameFor(kind), kind: kind, sortOrder: order);
    await store.saveGroup(g);
    return g.id;
  }

  Future<void> presetGroups() async {
    for (final p in accountPresets) {
      await ensureGroup(p.kind);
    }
  }

  /// Step 3. Reconcile this session's accounts, preserving any account with independent references.
  Future<String?> accounts(List<ChosenAccount> chosen) async {
    await presetGroups();
    final byKind = {for (final account in chosen) account.preset.kind: account};
    for (final preset in accountPresets) {
      final id = progress.accountId(preset.kind);
      final existing = _s.accounts.where((account) => account.id == id).firstOrNull;
      final choice = byKind[preset.kind];
      if (choice == null && existing == null) continue;
      final group = await ensureGroup(preset.kind);
      final account = choice == null
          ? null
          : existing?.copyWith(name: choice.name.trim()) ??
                Account(
                  id: id,
                  name: choice.name.trim(),
                  groupId: group,
                  currency: _s.mainCurrency,
                  hidden: false,
                  sortOrder: _s.accounts.where((a) => a.groupId == group).length + 1,
                  statementDay: preset.kind == GroupKind.card ? 1 : null,
                  paymentDay: preset.kind == GroupKind.card ? 20 : null,
                );
      final error = await store.reconcileSetupAccount(
        id: id,
        account: account,
        openingId: progress.openingId(preset.kind),
        openingMinor: choice?.openingMinor ?? 0,
        expectedDatasetGeneration: _generation,
      );
      if (error != null) return error;
    }
    return null;
  }

  /// Step 4. Preserve matching rows and replace only unused rows owned by this setup session.
  Future<String?> categories(CategorySet set) async {
    final owned = {
      for (final preset in [CategorySet.starter, CategorySet.detailed])
        for (final row in _categoryRows(preset)) row.id,
    };
    return store.reconcileSetupCategories(
      owned: owned,
      desired: _categoryRows(set),
      expectedDatasetGeneration: _generation,
    );
  }

  List<Category> _categoryRows(CategorySet set) {
    final (expense, income) = categoryTrees(set);
    var order = _s.categories.fold(0, (max, c) => c.sortOrder > max ? c.sortOrder : max);
    final rows = <Category>[];
    void add(String type, CategoryTree tree) {
      for (final (name, subs) in tree) {
        final parent = Category(
          id: progress.categoryId(type, null, name),
          name: name,
          type: type,
          parentId: null,
          sortOrder: ++order,
          archived: false,
        );
        rows.add(parent);
        for (final sub in subs) {
          rows.add(
            Category(
              id: progress.categoryId(type, name, sub),
              name: sub,
              type: type,
              parentId: parent.id,
              sortOrder: ++order,
              archived: false,
            ),
          );
        }
      }
    }

    add(TxType.expense, expense);
    add(TxType.income, income);
    return rows;
  }

  /// Step 5.
  Future<void> modules(String setting) => store.updateSettings(_s.settings.copyWith(modules: setting));

  Future<void> saveProgress(SetupProgress next) => store.runtime.settingsStore.saveSetupProgress(next.encode());

  /// Done or Skip: never shown again on this phone.
  Future<void> finish() => store.runtime.settingsStore.markSetupDone();
}

/// The grouping a currency suggests (lakh where that currency is written so, else thousands).
String suggestedGrouping(String currency) =>
    usesLakhGrouping(currency) ? Settings.groupingIndian : Settings.groupingThousands;
