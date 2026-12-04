// F3: the add/edit entry screen in the 0.5 style (PLAN §14, owner 3 Dec 2026). The 0.5 panels,
// keypad and keyboard overlay the bottom of the form (F1 `OrbitPanelHost`), so opening one never moves a field
// that is already on screen (ORB-007). All state and behaviour live in [EntryController].
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart' show showOrbitDatePicker, showOrbitTimePicker;
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_controller.dart';
import 'package:orbit/features/transactions/presentation/entry/form/entry_actions.dart';
import 'package:orbit/features/transactions/presentation/entry/form/entry_form.dart';
import 'package:orbit/features/transactions/presentation/entry/panels/entry_dialogs.dart';
import 'package:orbit/features/transactions/presentation/entry/panels/entry_panels.dart';
import 'package:orbit/features/transactions/presentation/entry/panels/repeat_page.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart' show EditorAction;
import 'package:orbit/shared/ledger/domain/models.dart' show Tx, TxType;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';

/// Add or edit an entry. See [EntryController] for the `preset` launches.
class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key, this.id, this.preset, this.initialType, this.feedbackHidden = false});

  final String? id, preset, initialType;

  /// Save feedback follows the read-only (parent) privacy, not the editor's reveal.
  final bool feedbackHidden;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  EntryController? _controller;
  EntryController get _c => _controller!;
  final _host = GlobalKey<OrbitPanelHostState>();
  final _keys = EntryRowKeys();
  final _noteFocus = FocusNode(), _descriptionFocus = FocusNode();
  final _scroll = ScrollController();
  bool _repeatChooser = false;

  /// The panel the host shows, and a counter that tells a replaced panel's result from the current one.
  EntryPanel _shown = EntryPanel.none;
  int _instance = 0;
  double _keyboard = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    _controller = EntryController(
      LedgerScope.read(context),
      OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState(),
      id: widget.id,
      preset: widget.preset,
      initialType: widget.initialType,
      feedbackHidden: widget.feedbackHidden,
    )..addListener(_changed);
    _noteFocus.addListener(_focusChanged);
    _descriptionFocus.addListener(_focusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncPanel());
  }

  @override
  void dispose() {
    _c
      ..removeListener(_changed)
      ..dispose();
    _noteFocus.dispose();
    _descriptionFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _syncPanel();
  }

  void _focusChanged() {
    if (!mounted) return;
    if (_noteFocus.hasFocus || _descriptionFocus.hasFocus) _c.textFocused();
    setState(() {});
  }

  bool _waitingForRow = false;

  /// Shows the controller's panel in the host, replacing or closing the one it shows.
  void _syncPanel() {
    final host = _host.currentState;
    if (host == null || !mounted) return;
    final want = _c.panel;
    if (want == _shown) return;
    // A row that appears with its panel (Fees) is built in the next frame; open the panel then, so the host
    // can keep that row above it (ORB-007, emulator check 4 Dec).
    if (want != EntryPanel.none && _keys.rows[want]!.currentContext == null && !_waitingForRow) {
      _waitingForRow = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _waitingForRow = false;
        _syncPanel();
      });
      return;
    }
    _shown = want;
    if (want == EntryPanel.none) {
      if (host.isOpen) host.close();
      return;
    }
    // A picker and the keyboard never show together.
    FocusManager.instance.primaryFocus?.unfocus();
    final instance = ++_instance;
    final anchor = _keys.rows[want]!.currentContext;
    final list = want == EntryPanel.category || want == EntryPanel.account || want == EntryPanel.toAccount;
    final panel = list
        ? _showList(host, want, instance, anchor)
        : host.show(entryPanelBuilder(_c, want, _panelContext(), instance), anchor: anchor);
    unawaited(
      panel.then((selection) {
        if (!mounted || instance != _instance || _c.panel != want) return;
        _shown = EntryPanel.none;
        if (want == EntryPanel.category && selection is String) {
          _c.pickCategory(selection);
        } else {
          _c.closePanel(want);
        }
      }),
    );
  }

  /// The category and account panels take the space below their row, up to the 0.5 350 dp, so the row and
  /// everything above it stay where they are (ORB-007). With too little room they open as a sheet instead.
  Future<Object?> _showList(OrbitPanelHostState host, EntryPanel panel, int instance, BuildContext? anchor) {
    final available = host.availableHeightBelow(anchor);
    final titleHeight = MediaQuery.textScalerOf(context).scale(OrbitText.row.fontSize!) * 1.5;
    final minimum = math.max(titleHeight, OrbitDimensions.touchTarget) + OrbitDimensions.touchTarget;
    if (available >= minimum) {
      final height = math.min(entryListPanelHeight, available);
      return host.show(entryPanelBuilder(_c, panel, _panelContext(), instance, listHeight: height), maxHeight: height);
    }
    if (host.isOpen) host.close();
    return showOrbitPickerSheet(context, builder: entryPanelBuilder(_c, panel, _panelContext(), instance), tall: true);
  }

  EntryPanelContext _panelContext() {
    final nav = OrbitShell.of(context).nav;
    return EntryPanelContext(
      accent: _accent,
      onEditCategories: () => unawaited(nav.push<void>('categories/${_c.d.type}')),
      onEditAccounts: () => unawaited(nav.push<void>('accountsSetting')),
      onAddAccount: _addAccount,
    );
  }

  OrbitNumberFormat get _format =>
      OrbitFormat.maybeOf(context)?.numbers ??
      OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(_c.s.mainCurrency));

  /// The active underline, picker accents and the keypad's Done key follow the entry type (F9 L2, L4).
  Color get _accent {
    final tokens = OrbitTokens.of(context);
    return switch (_c.d.type) {
      TxType.income => tokens.income,
      TxType.expense => tokens.expense,
      _ => Theme.of(context).colorScheme.primary,
    };
  }

  /// "You need an account first": create one, then come back with it chosen when it is the only new one.
  Future<void> _addAccount() async {
    final from = _c.panel != EntryPanel.toAccount;
    final before = {for (final a in _c.s.accounts) a.id};
    // F8 contract: the account creator pops with the new id; the field selects it.
    final id = await openPrereq(context, PrereqRules.forField(const Need.account()));
    if (!mounted) return;
    final added = [
      for (final a in _c.s.liveAccounts)
        if (!before.contains(a.id)) a.id,
    ];
    final pick = id ?? (added.length == 1 ? added.single : null);
    if (pick != null && _c.s.liveAccounts.any((a) => a.id == pick)) _c.pickAccount(pick, from: from);
  }

  void _closeEditor() {
    if (_c.busy) return; // hold the screen until the pending save reports back
    if (_repeatChooser) {
      setState(() => _repeatChooser = false);
    } else if (_c.panel != EntryPanel.none) {
      _c.closePanel();
    } else {
      _done(); // F9 L8: Back discards the draft.
    }
  }

  void _done() {
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _save({required bool andContinue}) async {
    final outcome = await _c.save(andContinue: andContinue);
    if (!mounted || outcome is! EntryClosed) return;
    final offer = outcome.isNew ? _c.offerAfterSave(outcome.saved) : null;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // The navigator outlives this page and sits under the shell, so the offered action can open its screens.
    final navigatorContext = Navigator.of(context).context;
    final store = LedgerScope.read(context);
    _done();
    if (offer == null || messenger == null) return;
    final id = outcome.saved.id;
    OrbitSnackBar.showWithAction(
      messenger,
      content: const Text('Saved'),
      actionLabel: offer.label,
      onAction: () {
        final saved = store.state.txs.where((t) => t.id == id).firstOrNull;
        if (saved != null && navigatorContext.mounted) unawaited(offer.run(navigatorContext, saved));
      },
    );
  }

  Future<void> _confirmDiscard() async {
    final discard = await showOrbitDialog<bool>(
      context,
      builder: (c) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('This entry has unsaved changes.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Discard')),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    _c.cancelChanges();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> _pickDate() async {
    _c.startEditing();
    final d = DateTime.fromMillisecondsSinceEpoch(_c.d.whenMs);
    final day = await showOrbitDatePicker(context, LocalDate.fromDateTime(d));
    if (day == null || !mounted) return;
    _c.setDate(DateTime(day.year, day.month, day.day, d.hour, d.minute, d.second, d.millisecond));
  }

  Future<void> _pickTime() async {
    _c.startEditing();
    final d = DateTime.fromMillisecondsSinceEpoch(_c.d.whenMs);
    final time = await showOrbitTimePicker(context, TimeOfDay.fromDateTime(d));
    if (time == null || !mounted) return;
    _c.setDate(DateTime(d.year, d.month, d.day, time.hour, time.minute));
  }

  Future<void> _repeat() async {
    _c.closePanel();
    if (_c.recurring != null) {
      setState(() => _repeatChooser = true);
      return;
    }
    final choice = await showRepeatChoice(context, installments: !_c.isTransfer);
    if (!mounted) return;
    if (choice == 'repeat') setState(() => _repeatChooser = true);
    if (choice == 'inst') {
      final result = await showInstallmentDialog(context, _c.d.installments);
      if (result != null && mounted) _c.setInstallments(result.$1);
    }
  }

  Future<void> _tags() async {
    _c.startEditing();
    final picked = await showTagPicker(
      context,
      LedgerScope.read(context),
      _c.d.tags.split(',').where((t) => t.isNotEmpty).toSet(),
    );
    if (picked != null && mounted) _c.setTags(picked);
  }

  Future<void> _delete(Tx existing) async {
    final ok = await showOrbitDialog<bool>(
      context,
      builder: (c) => AlertDialog(
        content: Text(
          existing.splitId != null ? 'Delete this instalment? The other instalments stay.' : 'Delete this entry?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _c.delete();
    _done();
  }

  Future<void> _copy(Tx existing) async {
    final keepDate = await showCopyDateDialog(context);
    if (keepDate == null || !mounted) return;
    final nav = OrbitShell.of(context).nav;
    Navigator.of(context).pop();
    unawaited(nav.newTx(preset: '${keepDate ? 'copyd' : 'copy'}:${existing.id}'));
  }

  /// The keyboard overlays the form; once it is up, scroll the focused text row above it if it is covered.
  void _revealFocusedText() {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset == _keyboard) return;
    _keyboard = inset;
    if (inset == 0) return;
    final key = _noteFocus.hasFocus ? _keys.note : (_descriptionFocus.hasFocus ? _keys.description : null);
    if (key == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = key.currentContext;
      if (mounted && field != null) _host.currentState?.ensureVisible(field);
    });
  }

  /// The 0.5 titles.
  String get _title => switch (_c.d.type) {
    TxType.income => 'Income',
    TxType.expense => 'Expense',
    _ => 'Transfer',
  };

  Widget _form() {
    final c = _c, existing = c.existing, recurring = c.recurring;
    final scheme = Theme.of(context).colorScheme;
    final saved = existing != null && !c.d.editing;
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: entryFormPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 0.5: 15 dp above and below the 32 dp type boxes, whose 48 dp targets take 8 dp of each gap.
          const SizedBox(height: 7),
          EntryTypeTabs(c: c),
          if (c.sourceLabel != null)
            Padding(
              padding: const EdgeInsets.only(top: OrbitSpacing.xs),
              child: Text(
                'From: ${c.sourceLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 7),
          EntryMainBlock(
            c: c,
            keys: _keys,
            format: _format,
            accent: _accent,
            onPickDate: _pickDate,
            onPickTime: _pickTime,
            onRepeat: _repeat,
          ),
          EntryDetailsBlock(
            c: c,
            keys: _keys,
            noteFocus: _noteFocus,
            descriptionFocus: _descriptionFocus,
            accent: _accent,
            onTags: _tags,
          ),
          if (c.error != null)
            Padding(
              padding: const EdgeInsets.only(top: OrbitSpacing.s),
              child: Semantics(
                liveRegion: true,
                child: Text(c.error!, style: OrbitText.row.copyWith(color: scheme.error)),
              ),
            ),
          if (c.savedNote != null)
            Padding(
              padding: const EdgeInsets.only(top: OrbitSpacing.s),
              child: Text(c.savedNote!, style: OrbitText.row.copyWith(color: scheme.primary)),
            ),
          const SizedBox(height: 35),
          if (saved)
            EntrySavedActions(
              onCopy: () => unawaited(_copy(existing)),
              onBookmark: c.bookmark,
              onDelete: () => unawaited(_delete(existing)),
              actions: c.savedEntryActions,
              onAction: (EditorAction a) => unawaited(a.run(context, existing)),
            )
          else
            EntryActions(
              busy: c.busy,
              onSave: () => unawaited(_save(andContinue: false)),
              onContinue: existing == null && recurring == null ? () => unawaited(_save(andContinue: true)) : null,
            ),
          if (existing?.splitPart != null)
            Padding(
              padding: const EdgeInsets.only(top: OrbitSpacing.s),
              child: Text(
                'Instalment ${existing!.splitPart} of ${existing.splitTotal}',
                style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: OrbitSpacing.xl),
          const OrbitPanelSpacer(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    LedgerScope.of(context); // rebuild with the ledger
    final c = _c, existing = c.existing, nav = OrbitShell.of(context).nav;
    _revealFocusedText();
    if (_repeatChooser) {
      return PageFrame(
        route: 'edit',
        ownsBar: true, // the repeat chooser shows the tab bar
        onBack: _closeEditor,
        child: EntryRepeatPage(
          selected: c.d.repeat,
          allowNothing: c.recurring == null,
          onBack: () => setState(() => _repeatChooser = false),
          onPick: (frequency) {
            c.setRepeat(frequency);
            setState(() => _repeatChooser = false);
          },
        ),
      );
    }
    return PageFrame(
      route: 'edit',
      onBack: _closeEditor,
      resizeForKeyboard: false,
      child: OrbitScaffold(
        title: _title,
        leading: OrbitLeading.back,
        onLeading: _closeEditor,
        showPrivacyToggle: false,
        actions: [
          if (existing == null && c.recurring == null)
            OrbitHeaderAction(
              icon: Icons.star_border,
              label: 'Bookmarks',
              onPressed: () => unawaited(nav.push<void>('bookmarks')),
            )
          else if (c.d.editing && existing != null)
            OrbitHeaderAction(
              icon: Icons.close,
              label: 'Cancel changes',
              onPressed: () => c.dirty ? unawaited(_confirmDiscard()) : c.cancelChanges(),
            ),
        ],
        body: OrbitPanelHost(key: _host, child: _form()),
      ),
    );
  }
}
