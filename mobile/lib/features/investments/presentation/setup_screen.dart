import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/account_migration.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/platform_setup.dart';
import 'package:orbit/features/investments/domain/unaccounted.dart';
import 'package:orbit/features/investments/presentation/investment_prereqs.dart';
import 'package:orbit/features/investments/presentation/investment_ui_state.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart' show fundingKinds;
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';

/// What a platform holds. Each ticked type gets its own account, created by Orbit (investments rework,
/// PLAN R.3 A). [other] is kept only so older `?kind=other` links still open; it is never offered.
enum PlatformHolds {
  stocks('Stocks', 'stock'),
  funds('Mutual funds', 'mf'),
  ipos('IPOs', ipoPlatformKind),
  other('Other, e.g. PF', 'other');

  const PlatformHolds(this.label, this.assetKind);
  final String label, assetKind;

  static const offered = [stocks, funds, ipos];
}

/// "Stocks · Mutual funds": what [p] holds, from the accounts it links.
String platformHoldsText(Platform p) => [
  if (p.stocksAccountId != null) PlatformHolds.stocks.label,
  if (p.mfAccountId != null) PlatformHolds.funds.label,
  if (p.ipoAccountId != null) PlatformHolds.ipos.label,
].join(' · ');

/// "Platforms and accounts": each platform with its Stocks and Mutual funds accounts (balance, invested,
/// Unaccounted), plain Investments accounts, and the one-time update when it applies.
class InvestmentSetupScreen extends StatefulWidget {
  const InvestmentSetupScreen({super.key, this.preset});
  final PlatformHolds? preset;
  @override
  State<InvestmentSetupScreen> createState() => _InvestmentSetupScreenState();
}

class _InvestmentSetupScreenState extends State<InvestmentSetupScreen> with InvestmentSavedUi<InvestmentSetupScreen> {
  static const route = 'investments/setup';
  String? editing;
  int formEpoch = 0;
  @override
  String get uiPrefix => 'setup';
  @override
  Map<String, Object?> get savedFields => {
    'editing': editing,
    'formEpoch': formEpoch,
  };
  @override
  void restoreFields() {
    editing = readUi('editing', editing);
    formEpoch = readUi('formEpoch', formEpoch);
  }

  void edit(String? value) {
    forgetUi('platform.$formEpoch', PlatformForm.savedKeys);
    changeUi(() {
      editing = value;
      formEpoch++;
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final ledger = LedgerScope.of(context).state;
      void back() => editing != null ? edit(null) : Navigator.maybePop(context);
      if (editing != null) {
        return PlatformForm(
          key: ValueKey((editing, formEpoch)),
          uiPrefix: 'platform.$formEpoch',
          existing: view.snapshot.platforms.where((p) => p.id == editing).firstOrNull,
          preset: widget.preset,
          onBack: back,
          onSaved: (id) {
            if (widget.preset == null) {
              edit(null);
            } else {
              Navigator.of(context).pop(id);
            }
          },
        );
      }
      final s = view.snapshot;
      final platforms = s.platforms.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final balances = todayBalances(ledger);
      final rows = Unaccounted.of(s, balances);
      final linked = {for (final p in s.platforms) ...p.accountIds};
      final investmentGroups = {
        for (final g in ledger.groups)
          if (g.kind == GroupKind.investment) g.id,
      };
      final plain = ledger.accounts
          .where((a) => investmentGroups.contains(a.groupId) && !a.hidden && !a.deleted && !linked.contains(a.id))
          .toList();
      final update = AccountMigration.needed(s, ledger.groups, ledger.accounts);
      return PageFrame(
        route: route,
        child: OrbitScaffold(
          title: 'Platforms and accounts',
          leading: OrbitLeading.back,
          bottomBar: Padding(
            padding: const EdgeInsets.all(OrbitSpacing.gutter),
            child: OrbitButton.primary(label: 'Add platform', icon: Icons.add, onPressed: () => edit('new')),
          ),
          body: ListView(
            key: PageStorageKey('setup-list-$formEpoch'),
            children: [
              Padding(
                padding: const EdgeInsets.all(OrbitSpacing.gutter),
                child: Text(
                  'Each platform has its own Stocks and Mutual funds accounts. Orbit creates them when you add it.',
                  style: OrbitText.dim(context, OrbitText.row),
                ),
              ),
              if (update)
                OrbitSection(
                  children: [
                    OrbitListRow(
                      key: const Key('investments-update-row'),
                      leading: const Icon(Icons.update),
                      headline: 'Update investment accounts',
                      supporting: 'Name and group your platform accounts',
                      chevron: true,
                      onTap: () => navigate(context, migrationRoute),
                    ),
                  ],
                ),
              if (platforms.isEmpty)
                const EmptyState(
                  compact: true,
                  icon: Icons.account_balance_outlined,
                  title: 'Add your first platform',
                  message: 'Orbit creates its Stocks and Mutual funds accounts when you save.',
                ),
              for (final p in platforms)
                OrbitSection(
                  key: ValueKey('platform-section-${p.id}'),
                  title: p.name,
                  children: [
                    OrbitListRow(
                      leading: const Icon(Icons.account_balance_outlined),
                      headline: 'Platform settings',
                      supporting: [
                        platformHoldsText(p),
                        if (ledger.accountById[p.fundingAccountId] case final a?) 'Trades from ${a.name}',
                      ].where((t) => t.isNotEmpty).join(' · '),
                      supportingLines: 2,
                      chevron: true,
                      onTap: () => edit(p.id),
                    ),
                    for (final r in rows.where((r) => r.platform.id == p.id)) _typeRow(context, ledger, r),
                  ],
                ),
              if (plain.isNotEmpty)
                OrbitSection(
                  title: 'Other investment accounts',
                  children: [
                    for (final a in plain)
                      OrbitListRow(
                        headline: a.name,
                        supporting: 'Not part of Investments',
                        trailing: investmentMoney(context, balances[a.id] ?? 0),
                      ),
                  ],
                ),
              const SizedBox(height: OrbitSpacing.l),
            ],
          ),
        ),
      );
    },
  );

  Widget _typeRow(BuildContext context, LedgerView ledger, TypeAccount r) {
    final unaccounted = r.unaccountedPaise;
    final secondary = OrbitText.dim(context, OrbitText.rowSecondary);
    return MergeSemantics(
      key: ValueKey('type-account-${r.accountId}'),
      child: InkWell(
        onTap: () => navigate(context, unaccountedRoute(r.accountId)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OrbitListRow(
              leading: Icon(kindIcon(r.kind)),
              headline: ledger.accountById[r.accountId]?.name ?? r.typeLabel,
              trailing: investmentMoney(context, r.balancePaise),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: OrbitSpacing.gutter + OrbitDimensions.rowIcon + OrbitSpacing.l,
                end: OrbitSpacing.gutter,
                bottom: OrbitSpacing.s,
              ),
              child: Wrap(
                spacing: OrbitSpacing.m,
                children: [
                  Text('Invested ${shown(context, r.investedPaise)}', style: secondary),
                  if (unaccounted == null)
                    Text('Needs attention', style: secondary)
                  else if (unaccounted != 0)
                    Text('Unaccounted ${shown(context, unaccounted)}', style: secondary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PlatformForm extends StatefulWidget {
  const PlatformForm({
    super.key,
    this.existing,
    this.preset,
    required this.onSaved,
    required this.uiPrefix,
    this.onBack,
  });
  final String uiPrefix;
  final Platform? existing;
  final PlatformHolds? preset;
  final ValueChanged<String> onSaved;
  final VoidCallback? onBack;

  static const savedKeys = ['name', 'holds', 'split', 'categoriesOpen', 'funding', 'mfFunding', 'fees', 'gain', 'loss'];

  @override
  State<PlatformForm> createState() => _PlatformFormState();
}

enum _Row { name, holds, funding, mfFunding }

class _PlatformFormState extends State<PlatformForm> with InvestmentSavedUi<PlatformForm> {
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late String? funding = widget.existing?.fundingAccountId,
      mfFunding = widget.existing?.mfFundingAccountId,
      fees = widget.existing?.chargesCategoryId,
      gain = widget.existing?.gainCategoryId,
      loss = widget.existing?.lossCategoryId;

  /// Editing pre-ticks the types that have accounts; a new platform starts with the preset (or Stocks).
  late Set<PlatformHolds> holds = widget.existing == null
      ? {
          if (widget.preset case final p? when PlatformHolds.offered.contains(p)) p else PlatformHolds.stocks,
          if (widget.preset == PlatformHolds.ipos) PlatformHolds.stocks,
        }
      : {
          if (widget.existing!.stocksAccountId != null) PlatformHolds.stocks,
          if (widget.existing!.mfAccountId != null) PlatformHolds.funds,
          if (widget.existing!.ipoAccountId != null) PlatformHolds.ipos,
        };
  late bool split = mfFunding != null;
  bool categoriesOpen = false, saving = false;
  String? error;
  final Map<_Row, String> missing = {};
  final Map<_Row, GlobalKey> keys = {for (final r in _Row.values) r: GlobalKey()};

  @override
  String get uiPrefix => widget.uiPrefix;
  @override
  Map<String, TextEditingController> get draftControllers => {'name': name};
  @override
  Map<String, Object?> get savedFields => {
    'holds': [for (final h in holds) h.name],
    'split': split,
    'categoriesOpen': categoriesOpen,
    'funding': funding,
    'mfFunding': mfFunding,
    'fees': fees,
    'gain': gain,
    'loss': loss,
  };
  @override
  void restoreFields() {
    final names = readUi<List<Object?>?>('holds', null);
    if (names != null) {
      holds = {
        for (final h in PlatformHolds.offered)
          if (names.contains(h.name)) h,
      };
    }
    split = readUi('split', split);
    categoriesOpen = readUi('categoriesOpen', categoriesOpen);
    funding = readUi('funding', funding);
    mfFunding = readUi('mfFunding', mfFunding);
    fees = readUi('fees', fees);
    gain = readUi('gain', gain);
    loss = readUi('loss', loss);
  }

  @override
  void initState() {
    super.initState();
    // One INR bank: it is the default account (owner: "each platform should have a default account").
    if (widget.existing == null && funding == null) {
      final banks = _banks(LedgerScope.read(context).state);
      if (banks.length == 1) funding = banks.single.id;
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  static List<Account> _banks(LedgerView ledger) {
    final kinds = {for (final g in ledger.groups) g.id: g.kind};
    return [
      for (final a in ledger.accounts)
        if (!a.hidden &&
            !a.deleted &&
            a.currency == InvestmentLedger.currency &&
            fundingKinds.contains(kinds[a.groupId]))
          a,
    ];
  }

  void toggle(PlatformHolds h, bool on) => changeUi(() {
    if (on) {
      holds.add(h);
      if (h == PlatformHolds.ipos) holds.add(PlatformHolds.stocks);
    } else {
      holds.remove(h);
      if (h == PlatformHolds.funds) {
        split = false;
        mfFunding = null;
      }
      if (h == PlatformHolds.stocks) holds.remove(PlatformHolds.ipos);
    }
    missing.remove(_Row.holds);
  });

  Map<_Row, String> check() => {
    if (name.text.trim().isEmpty) _Row.name: 'Enter a name',
    if (!holds.contains(PlatformHolds.stocks) && !holds.contains(PlatformHolds.funds))
      _Row.holds: 'Choose stocks or mutual funds',
    if (funding == null) _Row.funding: 'Choose the default account for trades',
    if (split && mfFunding == null) _Row.mfFunding: 'Choose the bank for mutual funds',
  };

  Future<void> save() async {
    final rows = check();
    if (rows.isNotEmpty) {
      changeUi(() {
        missing
          ..clear()
          ..addAll(rows);
      });
      final target = keys[rows.keys.first]!.currentContext;
      if (target != null) await Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 200));
      return;
    }
    changeUi(() => saving = true);
    final (id, failed) = await investments(context).savePlatformSetup(
      PlatformSetupDraft(
        id: widget.existing?.id,
        name: name.text,
        stocks: holds.contains(PlatformHolds.stocks),
        funds: holds.contains(PlatformHolds.funds),
        ipos: holds.contains(PlatformHolds.ipos),
        fundingAccountId: funding,
        mfFundingAccountId: holds.contains(PlatformHolds.funds) && split ? mfFunding : null,
        chargesCategoryId: fees,
        gainCategoryId: gain,
        lossCategoryId: loss,
      ),
    );
    if (!mounted) return;
    if (id == null) {
      changeUi(() {
        saving = false;
        error = failed;
      });
    } else {
      widget.onSaved(id);
    }
  }

  Widget _categoryRow(LedgerView ledger, String label, String type, String? id, ValueChanged<String?> pick) =>
      OrbitListRow(
        headline: label,
        supporting: ledger.categories.where((c) => c.id == id).firstOrNull?.name ?? 'Unaccounted (Orbit)',
        chevron: true,
        actions: [
          if (id != null) OrbitRowAction(label: 'Clear', onSelected: () => changeUi(() => pick(null))),
        ],
        onTap: () async {
          final picked = await showCategoryPicker(
            context,
            title: label,
            selectedId: id,
            categories: [
              for (final c in ledger.categories)
                if (c.type == type && !c.isSystem)
                  CategoryOption(id: c.id, name: c.name, groupId: c.parentId, archived: c.archived),
            ],
          );
          if (picked != null && mounted) changeUi(() => pick(picked));
        },
      );

  Widget _bankField(BuildContext context, _Row row, String label, String? value, ValueChanged<String> set) {
    final ledger = LedgerScope.of(context).state;
    return Padding(
      key: keys[row],
      padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.s, OrbitSpacing.gutter, OrbitSpacing.s),
      child: SelectorField<String>(
        label: label,
        value: value,
        display: (id) => ledger.accountById[id]?.name ?? 'Choose',
        pick: (context) => pickInrAccount(context, title: label, selectedId: value, excluded: _notFunding(ledger)),
        onChanged: (id) => changeUi(() {
          set(id);
          missing.remove(row);
        }),
        error: missing[row],
      ),
    );
  }

  /// Accounts that can't pay for this platform's trades: Shared accounts (F4) and the platform's own accounts.
  Set<String> _notFunding(LedgerView ledger) {
    final shared = {
      for (final g in ledger.groups)
        if (g.kind == GroupKind.shared) g.id,
    };
    return {
      for (final a in ledger.accounts)
        if (shared.contains(a.groupId)) a.id,
      if (widget.existing case final p?) ...[?p.stocksAccountId, ?p.mfAccountId, ?p.ipoAccountId, ?p.otherAccountId],
    };
  }

  /// The account a type uses: the linked one, or the one Orbit creates on save.
  Widget _typeAccountRow(LedgerView ledger, PlatformHolds h, String? linked) {
    final typeName = h == PlatformHolds.ipos ? 'IPO' : h.label;
    final platformName = name.text.trim().isEmpty ? 'Platform' : name.text.trim();
    return OrbitListRow(
      leading: Icon(h == PlatformHolds.funds ? kindIcon(AssetKind.mf) : kindIcon(AssetKind.stock)),
      headline: ledger.accountById[linked]?.name ?? PlatformSetup.accountName(platformName, typeName),
      supporting: linked == null ? 'Created when you save' : 'Linked',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ledger = LedgerScope.of(context).state;
    final existing = widget.existing;
    final noBank = _banks(ledger).isEmpty && funding == null;
    return PageFrame(
      route: 'investments/setup',
      onBack: widget.onBack,
      child: OrbitScaffold(
        title: existing == null ? 'New platform' : 'Edit platform',
        leading: OrbitLeading.back,
        onLeading: widget.onBack,
        resizeForKeyboard: true,
        bottomBar: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          child: OrbitButton.primary(
            label: saving ? 'Saving…' : 'Save platform',
            onPressed: saving || noBank ? null : save,
          ),
        ),
        body: ListView(
          key: PageStorageKey('$uiPrefix.scroll'),
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.m, OrbitSpacing.gutter, 0),
                child: ValidationMessage(error!),
              ),
            Padding(
              key: keys[_Row.name],
              padding: const EdgeInsets.all(OrbitSpacing.gutter),
              child: TextField(
                controller: name,
                onChanged: (_) => changeUi(() => missing.remove(_Row.name)),
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: 'Platform name',
                  errorText: missing[_Row.name],
                ),
              ),
            ),
            OrbitSection(
              key: keys[_Row.holds],
              title: 'What do you hold here?',
              dividers: false,
              padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
              children: [
                Wrap(
                  spacing: OrbitSpacing.s,
                  runSpacing: OrbitSpacing.s,
                  children: [
                    for (final h in PlatformHolds.offered)
                      FilterChip(
                        label: Text(h.label),
                        selected: holds.contains(h),
                        onSelected: (on) => toggle(h, on),
                      ),
                  ],
                ),
                if (missing[_Row.holds] != null) ...[
                  const SizedBox(height: OrbitSpacing.s),
                  ValidationMessage(missing[_Row.holds]!),
                ],
              ],
            ),
            if (holds.isNotEmpty)
              OrbitSection(
                title: 'Accounts',
                children: [
                  if (holds.contains(PlatformHolds.stocks))
                    _typeAccountRow(ledger, PlatformHolds.stocks, existing?.stocksAccountId),
                  if (holds.contains(PlatformHolds.funds))
                    _typeAccountRow(ledger, PlatformHolds.funds, existing?.mfAccountId),
                  if (holds.contains(PlatformHolds.ipos))
                    _typeAccountRow(ledger, PlatformHolds.ipos, existing?.ipoAccountId),
                ],
              ),
            OrbitSection(
              title: 'Default account for trades',
              dividers: false,
              children: [
                if (noBank)
                  PrereqBanner(
                    missing: [investmentAccountPrereq(GroupKind.bank)],
                    openCreator: (p) => createInvestmentAccount(context, p),
                    onCreated: (_, id) {
                      if (mounted && id != null) changeUi(() => funding = id);
                    },
                  )
                else
                  _bankField(context, _Row.funding, 'Trades from', funding, (id) => funding = id),
                if (holds.contains(PlatformHolds.funds)) ...[
                  SwitchListTile(
                    value: split,
                    title: const Text('Funds use a different bank'),
                    onChanged: (v) => changeUi(() {
                      split = v;
                      if (!v) mfFunding = null;
                      missing.remove(_Row.mfFunding);
                    }),
                  ),
                  if (split)
                    _bankField(
                      context,
                      _Row.mfFunding,
                      'Funds paid from, redeemed to',
                      mfFunding,
                      (id) => mfFunding = id,
                    ),
                ],
              ],
            ),
            if (existing?.otherAccountId != null)
              OrbitSection(
                children: [
                  OrbitListRow(
                    leading: const Icon(Icons.info_outline),
                    headline: '${ledger.accountById[existing!.otherAccountId]?.name ?? 'An account'} is linked here',
                    supporting: 'Update investment accounts to make it a plain account.',
                    supportingLines: 2,
                    chevron: true,
                    onTap: () => navigate(context, migrationRoute),
                  ),
                ],
              ),
            OrbitSection(
              children: [
                Semantics(
                  expanded: categoriesOpen,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
                    title: const Text('Categories (optional)', style: OrbitText.row),
                    subtitle: Text(
                      'For charges, profit and loss',
                      style: OrbitText.dim(context, OrbitText.rowSecondary),
                    ),
                    trailing: Icon(categoriesOpen ? Icons.expand_less : Icons.expand_more),
                    onTap: () => changeUi(() => categoriesOpen = !categoriesOpen),
                  ),
                ),
                if (categoriesOpen) ...[
                  _categoryRow(ledger, 'Charges', TxType.expense, fees, (v) => fees = v),
                  _categoryRow(ledger, 'Profit', TxType.income, gain, (v) => gain = v),
                  _categoryRow(ledger, 'Loss', TxType.expense, loss, (v) => loss = v),
                ],
              ],
            ),
            const SizedBox(height: OrbitSpacing.l),
          ],
        ),
      ),
    );
  }
}
