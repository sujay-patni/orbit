import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/inputs/orbit_segmented_control.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/onboarding/data/setup_writer.dart';
import 'package:orbit/features/onboarding/domain/setup_presets.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:orbit/features/onboarding/presentation/features_screen.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';
import 'package:orbit/features/onboarding/sample/sample_ui.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show TxType;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// First-run setup (F8 PLAN §2): Welcome → Currency → Number format → Accounts → Categories → Features →
/// Done. Every step is skippable and writes as it goes; Skip and Done mark setup finished.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, this.regionCode, this.progress});

  /// The device region (tests pass one); defaults to the platform locale's country.
  final String? regionCode;
  final SetupProgress? progress;

  static const route = 'setup';

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late SetupStep _step;
  late SetupProgress _progress;
  late SetupWriter _writer;
  bool _busy = false;
  String? _error;
  late CurrencyChoice _currency;
  late String _grouping;
  final _chosen = <int>{};
  final _names = <int, TextEditingController>{};
  final _openings = <int, TextEditingController>{};
  CategorySet _categories = CategorySet.starter;
  ModuleSelection _modules = const ModuleSelection({});
  String _query = '';
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final region = widget.regionCode ?? PlatformDispatcher.instance.locale.countryCode;
    final store = LedgerScope.read(context);
    final ledger = store.state;
    _progress = widget.progress ?? SetupProgress.start();
    _writer = SetupWriter(store, _progress);
    _step = _progress.step;
    final suggested = _step.index <= SetupStep.currency.index ? currencyForRegion(region) : null;
    _currency =
        currencyChoice(suggested ?? ledger.mainCurrency) ??
        currencyChoice(ledger.mainCurrency) ??
        currencyChoices.first;
    _grouping = _step.index <= SetupStep.numbers.index
        ? suggestedGrouping(_currency.code)
        : ledger.settings.digitGrouping;
    _categories = _progress.categories;
    _modules = ModuleSelection.decode(ledger.settings.modules);
    for (final (i, preset) in accountPresets.indexed) {
      final account = ledger.accounts.where((a) => a.id == _progress.accountId(preset.kind) && !a.deleted).firstOrNull;
      final opening = ledger.txs
          .where((row) => row.id == _progress.openingId(preset.kind) && row.isOpeningBalance)
          .firstOrNull;
      if (account != null || (_step.index <= SetupStep.accounts.index && preset.byDefault)) _chosen.add(i);
      _names[i] = TextEditingController(text: account?.name ?? preset.name);
      _openings[i] = TextEditingController(
        text: opening == null ? '' : _openingText(opening.amount, isExpense: opening.type == TxType.expense),
      );
    }
  }

  static String _openingText(int magnitude, {required bool isExpense}) =>
      '${isExpense ? '-' : ''}${magnitude ~/ 100}.${(magnitude % 100).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    for (final c in [..._names.values, ..._openings.values]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Runs [work] for the current step, then moves to [next] unless it was refused.
  Future<void> _advance(SetupStep next, [Future<String?> Function()? work]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await work?.call();
      if (error == null) {
        final progress = _progress.advance(next, categories: _categories);
        await _writer.saveProgress(progress);
        _progress = progress;
      }
    } catch (_) {
      error = 'Could not save this step. Try again.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (error == null) _step = next;
    });
  }

  /// Skip: whatever is needed for Add account to work is written (currency, groups), then Home.
  Future<void> _skip() async {
    if (_busy) return;
    setState(() => _busy = true);
    final w = _writer;
    try {
      if (_step.index <= SetupStep.currency.index) await w.currency(_currency);
      if (_progress.step.index <= SetupStep.numbers.index) await w.grouping(_grouping);
      await w.presetGroups();
      await w.finish();
    } catch (_) {
      // Skipping must never trap the person in setup; the parts that failed can be done in Settings.
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _finish({required bool addExpense}) async {
    await _writer.finish();
    if (!mounted) return;
    final nav = OrbitShell.of(context).nav;
    Navigator.of(context).pop();
    if (addExpense) unawaited(nav.newTx(type: 'expense'));
  }

  void _back() {
    if (_busy) return;
    if (_step == SetupStep.welcome) {
      unawaited(_skip());
      return;
    }
    setState(() {
      _error = null;
      _step = SetupStep.values[_step.index - 1];
    });
  }

  List<ChosenAccount> get _accounts => [
    for (final i in _chosen.toList()..sort())
      (
        preset: accountPresets[i],
        name: _names[i]!.text,
        openingMinor: _parseOpening(_openings[i]!.text) ?? 0,
      ),
  ];

  static int? _parseOpening(String input) {
    final clean = input.replaceAll(',', '').trim();
    if (clean.isEmpty) return 0;
    try {
      return ExactDecimal.parse(clean).movePointRight(2).setScale(0, Rounding.halfUp).toIntExact();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    route: SetupScreen.route,
    onBack: _back,
    child: OrbitScaffold(
      title: _title,
      leading: _step == SetupStep.welcome || _step == SetupStep.done ? OrbitLeading.none : OrbitLeading.back,
      onLeading: _back,
      showPrivacyToggle: false,
      actions: [
        if (_step != SetupStep.done)
          OrbitHeaderAction(icon: Icons.skip_next_outlined, label: 'Skip setup', onPressed: _busy ? null : _skip),
      ],
      body: _body(context),
      bottomBar: _bottom(),
      resizeForKeyboard: true,
    ),
  );

  String get _title => switch (_step) {
    SetupStep.welcome => 'Welcome',
    SetupStep.currency => 'Your currency',
    SetupStep.numbers => 'Number format',
    SetupStep.accounts => 'Your accounts',
    SetupStep.categories => 'Categories',
    SetupStep.features => 'Features',
    SetupStep.done => "You're ready",
  };

  Widget? _bottom() {
    final (label, action) = switch (_step) {
      SetupStep.welcome => ('Set up Orbit', () => _advance(SetupStep.currency)),
      SetupStep.currency => ('Continue', () => _advance(SetupStep.numbers, () => _writer.currency(_currency))),
      SetupStep.numbers => (
        'Continue',
        () => _advance(SetupStep.accounts, () async {
          await _writer.grouping(_grouping);
          return null;
        }),
      ),
      SetupStep.accounts => (
        'Continue',
        () => _advance(SetupStep.categories, () async {
          if (_accounts.any((a) => a.name.trim().isEmpty)) return 'Give each chosen account a name.';
          if (_chosen.any((i) => _parseOpening(_openings[i]!.text) == null)) {
            return "A balance isn't a number. Leave it empty for zero.";
          }
          return _writer.accounts(_accounts);
        }),
      ),
      SetupStep.categories => (
        'Continue',
        () => _advance(SetupStep.features, () => _writer.categories(_categories)),
      ),
      SetupStep.features => (
        'Continue',
        () => _advance(SetupStep.done, () async {
          await _writer.modules(_modulesWithAccounts.encode());
          return null;
        }),
      ),
      SetupStep.done => ('Add your first expense', () => _finish(addExpense: true)),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.s, OrbitSpacing.gutter, OrbitSpacing.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
          OrbitButton.primary(label: label, onPressed: _busy ? null : () => unawaited(action())),
          if (_step == SetupStep.done)
            TextButton(
              onPressed: _busy ? null : () => unawaited(_finish(addExpense: false)),
              style: TextButton.styleFrom(minimumSize: const Size(64, OrbitDimensions.touchTarget)),
              child: const Text('Go to Home'),
            ),
        ],
      ),
    );
  }

  /// D3: optional modules start off, except Investments when setup created an investment account.
  ModuleSelection get _modulesWithAccounts {
    final investmentChosen = _chosen.any((i) => accountPresets[i].kind == 'investment');
    final base = {for (final m in OrbitModule.values) m: false, if (investmentChosen) OrbitModule.investments: true};
    return ModuleSelection({...base, ..._modules.choices});
  }

  Widget _intro(String sentence) => Padding(
    padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.l, OrbitSpacing.gutter, OrbitSpacing.s),
    child: Text(
      sentence,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  Widget _body(BuildContext context) => switch (_step) {
    SetupStep.welcome => ListView(
      children: [
        const SizedBox(height: OrbitSpacing.xxl),
        Icon(Icons.public, size: 56, color: Theme.of(context).colorScheme.primary),
        _intro('Orbit keeps your money on this phone. Setup takes about a minute.'),
        OrbitSection(
          children: [
            OrbitListRow(
              leading: const Icon(Icons.restore_outlined),
              headline: 'Restore a backup',
              supporting: 'Already use Orbit? Bring your data back.',
              chevron: true,
              onTap: _busy ? null : _restore,
            ),
            if (SampleDataEntry.maybeOf(context) case final sample?)
              OrbitListRow(
                leading: const Icon(Icons.science_outlined),
                headline: 'Try sample data',
                chevron: true,
                onTap: _busy
                    ? null
                    : () => unawaited(
                        sample.enter(SampleProfile(currency: _currency, grouping: _grouping, today: LocalDate.today())),
                      ),
              ),
          ],
        ),
      ],
    ),
    SetupStep.currency => _currencyStep(),
    SetupStep.numbers => _numbersStep(),
    SetupStep.accounts => _accountsStep(),
    SetupStep.categories => _categoriesStep(),
    SetupStep.features => ListView(
      children: [
        _intro('Turn on what you use. Off hides it; you can change this later.'),
        FeatureToggles(
          state: ModuleState(selection: _modulesWithAccounts),
          onChanged: (m, on) => setState(() => _modules = _modules.withChoice(m, on)),
        ),
      ],
    ),
    SetupStep.done => ListView(
      children: [
        const SizedBox(height: OrbitSpacing.xxl),
        Icon(Icons.check_circle_outline, size: 56, color: Theme.of(context).colorScheme.primary),
        _intro('Add your first expense now, or look around first. Help is under More.'),
      ],
    ),
  };

  /// Restore leaves setup: a restored ledger has data, so setup is marked done on the next check.
  Future<void> _restore() async {
    final nav = OrbitShell.of(context).nav;
    Navigator.of(context).pop();
    unawaited(nav.push<void>('backup'));
  }

  Widget _currencyStep() {
    final q = _query.trim().toLowerCase();
    final list = currencyChoices
        .where((c) => q.isEmpty || c.code.toLowerCase().contains(q) || c.name.toLowerCase().contains(q))
        .toList();
    return Column(
      children: [
        _intro('Totals and new accounts use this currency.'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search currencies'),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              OrbitSection(
                children: [
                  for (final c in list)
                    OrbitListRow(
                      key: ValueKey('currency.${c.code}'),
                      headline: c.name,
                      supporting: c.code,
                      selected: c.code == _currency.code,
                      trailing: c.code == _currency.code ? const Icon(Icons.check) : null,
                      onTap: () => setState(() {
                        _currency = c;
                        _grouping = suggestedGrouping(c.code);
                      }),
                    ),
                  if (list.isEmpty) const EmptyState(title: 'No currency matches.', compact: true),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _numbersStep() {
    final grouping = OrbitNumberFormat.resolveGrouping(_grouping, _currency.code);
    final preview = OrbitNumberFormat(grouping: grouping).formatMinor(123456700);
    return ListView(
      children: [
        _intro('How large amounts are grouped.'),
        Padding(
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          child: NumberFormatChoice(
            value: grouping == OrbitDigitGrouping.indian ? Settings.groupingIndian : Settings.groupingThousands,
            onChanged: (v) => setState(() => _grouping = v),
          ),
        ),
        Center(
          child: Text(
            '${_currency.symbol}$preview',
            key: const ValueKey('setup.preview'),
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }

  Widget _accountsStep() => ListView(
    children: [
      _intro('Pick where your money is. You can add more later.'),
      OrbitSection(
        children: [
          for (final (i, p) in accountPresets.indexed)
            Padding(
              key: ValueKey('preset.${p.kind}'),
              padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.xs),
              child: Column(
                children: [
                  CheckboxListTile(
                    value: _chosen.contains(i),
                    title: Text(p.name),
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (v) => setState(() => v == true ? _chosen.add(i) : _chosen.remove(i)),
                  ),
                  if (_chosen.contains(i))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, 0, OrbitSpacing.gutter, OrbitSpacing.s),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _names[i],
                              decoration: const InputDecoration(labelText: 'Name'),
                            ),
                          ),
                          const SizedBox(width: OrbitSpacing.m),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _openings[i],
                              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]'))],
                              decoration: InputDecoration(labelText: 'Balance today', prefixText: _currency.symbol),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    ],
  );

  Widget _categoriesStep() => ListView(
    children: [
      _intro('Categories sort your spending. You can edit them any time.'),
      OrbitSection(
        children: [
          for (final (set, title, line) in const [
            (CategorySet.starter, 'Starter set', 'About 15 common categories.'),
            (CategorySet.detailed, 'Detailed set', 'About 60, with sub-categories.'),
            (CategorySet.none, "I'll make my own", 'Start with none.'),
          ])
            OrbitListRow(
              key: ValueKey('categories.${set.name}'),
              headline: title,
              supporting: line,
              selected: _categories == set,
              trailing: _categories == set ? const Icon(Icons.check) : null,
              semanticLabel: '$title. $line${_categories == set ? '. Selected' : ''}',
              onTap: () => setState(() => _categories = set),
            ),
        ],
      ),
    ],
  );
}

/// The number-format choice (setup step 2 and the Settings sheet F6 places).
class NumberFormatChoice extends StatelessWidget {
  const NumberFormatChoice({super.key, required this.value, required this.onChanged});

  /// [Settings.groupingThousands] or [Settings.groupingIndian].
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => OrbitSegmentedControl<String>(
    segments: const [
      OrbitSegment(Settings.groupingThousands, '1,234,567.00'),
      OrbitSegment(Settings.groupingIndian, '12,34,567.00'),
    ],
    selected: value,
    onChanged: onChanged,
  );
}
