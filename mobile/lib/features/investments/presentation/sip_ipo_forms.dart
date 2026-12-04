import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart' show showOrbitDatePicker;
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/features/investments/presentation/investment_prereqs.dart';
import 'package:orbit/features/investments/presentation/investment_ui_state.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/features/investments/presentation/sip_ipo_lists.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';
import 'package:uuid/uuid.dart';

class SipFormScreen extends StatefulWidget {
  const SipFormScreen({super.key, this.platformId});

  /// The platform selected on Investments home: asked first and preset (B2).
  final String? platformId;
  @override
  State<SipFormScreen> createState() => _SipFormScreenState();
}

class _SipFormScreenState extends State<SipFormScreen> with InvestmentSavedUi<SipFormScreen> {
  String? fund, platform, error;
  bool? adding;
  bool saving = false;
  final name = TextEditingController(), amount = TextEditingController();
  SipFrequency frequency = SipFrequency.monthly;
  LocalDate start = LocalDate.today();
  bool defaultsInitialized = false;
  @override
  String get uiPrefix => 'sip';
  @override
  Map<String, TextEditingController> get draftControllers => {
    'name': name,
    'amount': amount,
  };
  @override
  Map<String, Object?> get savedFields => {
    'frequency': frequency,
    'start': start.toString(),
    if (defaultsInitialized) ...{
      'fund': fund,
      'platform': platform,
      'adding': adding,
    },
  };
  @override
  void restoreFields() {
    frequency = readUi('frequency', frequency);
    start = LocalDate.parse(readUi('start', start.toString()));
  }

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final repo = investments(context), snapshot = view.snapshot;
      final fundPlatforms = snapshot.platforms.where((p) => p.mfAccountId != null).toList();
      List<Instrument> fundsOn(String? platformId) => snapshot.instruments
          .where((i) => i.kind == AssetKind.mf && i.mode == HoldingMode.amount && i.platformId == platformId)
          .toList();
      if (!defaultsInitialized && view.ready) {
        final preset = fundPlatforms.where((p) => p.id == widget.platformId).firstOrNull?.id;
        platform = readUi('platform', preset ?? fundPlatforms.firstOrNull?.id);
        final initial = fundsOn(platform);
        adding = readUi('adding', initial.isEmpty);
        fund = readUi('fund', initial.firstOrNull?.id);
        defaultsInitialized = true;
        saveFields();
      }
      // Only this platform's funds (B2): a fund on another platform is never offered or saved.
      final funds = fundsOn(platform);
      final chosenFund = funds.any((i) => i.id == fund) ? fund : null;
      final platformName = fundPlatforms.where((p) => p.id == platform).firstOrNull?.name;
      final missing = missingInvestmentPlatform(
        context,
        OrbitFeature.sipIpo,
        kind: AssetKind.mf.name,
        hasPlatform: fundPlatforms.isNotEmpty,
      );
      return AmountEditorReveal(
        child: InvestmentPage(
          route: 'investments/sip/new',
          title: 'New SIP',
          child: view.ready && missing.isNotEmpty
              ? ListView(
                  children: [
                    PrereqBanner(
                      missing: missing,
                      onCreated: (_, id) async {
                        if (id == null || !mounted) return;
                        final refreshed = await repo.snapshot();
                        if (mounted && refreshed.platforms.any((p) => p.id == id && p.mfAccountId != null)) {
                          changeUi(() => platform = id);
                        }
                      },
                    ),
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: OrbitButton.primary(label: 'Save', onPressed: null),
                    ),
                  ],
                )
              : SingleChildScrollView(
                  key: const PageStorageKey('investment-sip-form'),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    16 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      _PlanPicker(
                        label: 'Platform',
                        value: platform,
                        options: [
                          for (final p in fundPlatforms) (p.id, p.name),
                        ],
                        onPick: (v) => changeUi(() {
                          if (platform == v) return;
                          platform = v;
                          final onIt = fundsOn(v);
                          fund = onIt.firstOrNull?.id;
                          if (onIt.isEmpty) adding = true;
                        }),
                      ),
                      if ((adding ?? funds.isEmpty) || funds.isEmpty) ...[
                        TextField(
                          controller: name,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            labelText: 'Name',
                          ),
                          maxLines: 1,
                        ),
                        Text(
                          'The fund is tracked by amount; units and NAV stay unknown.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        if (funds.isNotEmpty)
                          OutlinedButton(
                            onPressed: () => changeUi(() => adding = false),
                            child: const Text('Choose an existing fund'),
                          ),
                      ] else ...[
                        _PlanPicker(
                          label: 'Fund',
                          value: chosenFund,
                          options: [for (final i in funds) (i.id, i.name)],
                          group: platformName,
                          onPick: (v) => changeUi(() => fund = v),
                        ),
                        OutlinedButton(
                          onPressed: () => changeUi(() => adding = true),
                          child: const Text('New fund'),
                        ),
                      ],
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final f in SipFrequency.values)
                            FilterChip(
                              label: Text(frequencyLabel(f)),
                              selected: frequency == f,
                              onSelected: (_) => changeUi(() => frequency = f),
                            ),
                        ],
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final d = await showOrbitDatePicker(context, start);
                          if (mounted && d != null) changeUi(() => start = d);
                        },
                        child: Text(
                          'First instalment: ${dayLabel(start.startOfDayEpochMs)}',
                        ),
                      ),
                      TextField(
                        controller: amount,
                        decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          labelText: 'Amount per instalment',
                          prefixText: '${investmentSymbol(context)} ',
                        ),
                        maxLines: 1,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      if (!start.isAfter(LocalDate.today()))
                        Text(
                          'Instalments already due are recorded as soon as you save.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      if (error != null)
                        Text(
                          error!,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: Theme.of(context).colorScheme.error),
                        ),
                      OrbitButton.primary(
                        label: 'Save',
                        onPressed: saving
                            ? null
                            : () async {
                                final paise = rupeesToPaise(amount.text);
                                if (paise == null || paise <= 0) {
                                  changeUi(() => error = 'Enter the amount');
                                  return;
                                }
                                changeUi(() => saving = true);
                                String? fundId = chosenFund;
                                if ((adding ?? funds.isEmpty) || funds.isEmpty) {
                                  if (platform == null || name.text.trim().isEmpty) {
                                    changeUi(() {
                                      error = platform == null ? 'Choose a platform' : 'Enter the fund name';
                                      saving = false;
                                    });
                                    return;
                                  }
                                  final created = Instrument(
                                    id: const Uuid().v4(),
                                    platformId: platform!,
                                    name: name.text.trim(),
                                    kind: AssetKind.mf,
                                    mode: HoldingMode.amount,
                                  );
                                  final result = await repo.saveInstrument(created);
                                  if (!mounted) return;
                                  if (result is InvestmentFailed) {
                                    changeUi(() {
                                      error = result.reason;
                                      saving = false;
                                    });
                                    return;
                                  }
                                  fundId = created.id;
                                }
                                if (fundId == null) {
                                  changeUi(() {
                                    error = 'Choose a fund';
                                    saving = false;
                                  });
                                  return;
                                }
                                final r = await repo.saveSip(
                                  SipSchedule(
                                    id: const Uuid().v4(),
                                    instrumentId: fundId,
                                    frequency: frequency,
                                    start: start.toString(),
                                    amountPaise: paise,
                                  ),
                                  LocalDate.today(),
                                );
                                if (!context.mounted) return;
                                if (r is InvestmentFailed) {
                                  changeUi(() {
                                    error = r.reason;
                                    saving = false;
                                  });
                                } else {
                                  Navigator.pop(context);
                                }
                              },
                      ),
                    ],
                  ),
                ),
        ),
      );
    },
  );
}

class IpoApplyScreen extends StatefulWidget {
  const IpoApplyScreen({super.key});
  @override
  State<IpoApplyScreen> createState() => _IpoApplyScreenState();
}

class _IpoApplyScreenState extends State<IpoApplyScreen> with InvestmentSavedUi<IpoApplyScreen> {
  String? platform, funding, error;
  bool initialized = false, saving = false;
  final name = TextEditingController(), amount = TextEditingController();
  LocalDate day = LocalDate.today();
  @override
  String get uiPrefix => 'ipoApply';
  @override
  Map<String, TextEditingController> get draftControllers => {
    'name': name,
    'amount': amount,
  };
  @override
  Map<String, Object?> get savedFields => {
    'day': day.toString(),
    if (initialized) ...{'platform': platform, 'funding': funding},
  };
  @override
  void restoreFields() {
    day = LocalDate.parse(readUi('day', day.toString()));
  }

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final repo = investments(context), snapshot = view.snapshot, s = LedgerScope.of(context).state;
      final platforms = snapshot.platforms.where((p) => p.ipoAccountId != null).toList();
      final missing = missingInvestmentPlatform(
        context,
        OrbitFeature.sipIpo,
        kind: ipoPlatformKind,
        hasPlatform: platforms.isNotEmpty,
      );
      if (!initialized && view.ready) {
        platform = readUi('platform', platforms.firstOrNull?.id);
        funding = readUi('funding', platforms.firstOrNull?.fundingAccountId);
        initialized = true;
        saveFields();
      }
      return AmountEditorReveal(
        child: InvestmentPage(
          route: 'investments/ipo/new',
          title: 'Apply for IPO',
          child: SingleChildScrollView(
            key: const PageStorageKey('investment-ipo-form'),
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: missing.isNotEmpty
                  ? [
                      PrereqBanner(
                        missing: missing,
                        onCreated: (_, id) async {
                          if (id == null || !mounted) return;
                          final refreshed = await repo.snapshot();
                          final picked = refreshed.platforms
                              .where((p) => p.id == id && p.ipoAccountId != null)
                              .firstOrNull;
                          if (picked != null && mounted) {
                            changeUi(() {
                              platform = picked.id;
                              funding = picked.fundingAccountId;
                            });
                          }
                        },
                      ),
                      const OrbitButton.primary(label: 'Save', onPressed: null),
                    ]
                  : [
                      _PlanPicker(
                        label: 'Platform',
                        value: platform,
                        options: [for (final p in platforms) (p.id, p.name)],
                        onPick: (v) => changeUi(() {
                          platform = v;
                          funding = platforms.firstWhere((p) => p.id == v).fundingAccountId;
                        }),
                      ),
                      TextField(
                        controller: name,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          labelText: 'Company',
                        ),
                        maxLines: 1,
                      ),
                      SelectorField<String>(
                        label: 'Money blocked from',
                        value: funding,
                        display: (id) => s.accountById[id]?.name ?? 'Choose',
                        pick: (context) => pickInrAccount(context, title: 'Money blocked from', selectedId: funding),
                        onChanged: (v) => changeUi(() => funding = v),
                      ),
                      TextField(
                        controller: amount,
                        decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          labelText: 'Amount blocked',
                          prefixText: '${investmentSymbol(context)} ',
                        ),
                        maxLines: 1,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final d = await showOrbitDatePicker(context, day);
                          if (mounted && d != null) changeUi(() => day = d);
                        },
                        child: Text('Date: ${dayLabel(day.startOfDayEpochMs)}'),
                      ),
                      Text(
                        'The blocked money moves to the IPO account until the allotment or refund.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      if (error != null)
                        Text(
                          error!,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: Theme.of(context).colorScheme.error),
                        ),
                      OrbitButton.primary(
                        label: 'Save',
                        onPressed: saving
                            ? null
                            : () async {
                                final paise = rupeesToPaise(amount.text);
                                if (paise == null || paise <= 0) {
                                  changeUi(
                                    () => error = 'Enter the amount blocked',
                                  );
                                  return;
                                }
                                final p = platform, f = funding;
                                if (p == null || f == null) return;
                                if (name.text.trim().isEmpty) {
                                  changeUi(() => error = 'Enter the company');
                                  return;
                                }
                                changeUi(() => saving = true);
                                final existing = snapshot.instruments
                                    .where(
                                      (i) =>
                                          i.platformId == p &&
                                          i.kind == AssetKind.stock &&
                                          i.name.toLowerCase() == name.text.trim().toLowerCase(),
                                    )
                                    .firstOrNull;
                                final inst =
                                    existing ??
                                    Instrument(
                                      id: const Uuid().v4(),
                                      platformId: p,
                                      name: name.text.trim(),
                                      kind: AssetKind.stock,
                                      mode: HoldingMode.units,
                                    );
                                if (existing == null) {
                                  final result = await repo.saveInstrument(
                                    inst,
                                  );
                                  if (!mounted) return;
                                  if (result is InvestmentFailed) {
                                    changeUi(() {
                                      error = result.reason;
                                      saving = false;
                                    });
                                    return;
                                  }
                                }
                                final r = await repo.ipoApply(
                                  inst.id,
                                  f,
                                  paise,
                                  day.startOfDayEpochMs,
                                );
                                if (!context.mounted) return;
                                if (r is InvestmentFailed) {
                                  changeUi(() {
                                    error = r.reason;
                                    saving = false;
                                  });
                                } else {
                                  Navigator.pop(context);
                                }
                              },
                      ),
                    ],
            ),
          ),
        ),
      );
    },
  );
}

/// A SIP or IPO selector through F1's two-level picker (DESIGN-OVERHAUL §3.7): a plain sheet for six or fewer
/// choices, a search header above that. The fund list is platform → fund: the form asks Platform first (B2), so
/// the sheet holds that platform's group only. Eligibility remains with the form that supplies the options.
class _PlanPicker extends StatelessWidget {
  const _PlanPicker({
    required this.label,
    required this.value,
    required this.options,
    required this.onPick,
    this.group,
  });

  final String label;
  final String? value;
  final List<(String, String)> options;
  final ValueChanged<String> onPick;

  /// The level-1 group the options belong to (the fund list's platform); [label] when null.
  final String? group;

  @override
  Widget build(BuildContext context) => SelectorField<String>(
    label: label,
    value: value,
    display: (id) => options.where((option) => option.$1 == id).firstOrNull?.$2 ?? 'Choose',
    placeholder: options.isEmpty ? 'No eligible choices' : 'Choose',
    enabled: options.isNotEmpty,
    onChanged: onPick,
    pick: (context) => showOrbitPickerSheet<String>(
      context,
      builder: (_, select, close) => OrbitTwoLevelPicker<String>(
        title: label,
        selected: value,
        groups: [
          PickerGroup(
            label: group ?? label,
            items: [for (final (id, title) in options) PickerItem(value: id, label: title, supporting: group)],
          ),
        ],
        onSelect: select,
        onClose: close,
      ),
    ),
  );
}
