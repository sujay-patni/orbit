part of 'entry_controller.dart';

/// Setting the draft up: route presets, route-state restore and a feature's prefill.
extension _EntryLaunch on EntryController {
  void _fromPresets() {
    final kind = _presetKind, arg = _presetArg;
    d.generation = _store.runtime.datasetGeneration.value;
    d.detached = false;
    final existing = this.existing;
    final template =
        existing ?? (kind == 'copy' || kind == 'copyd' ? s.txs.where((t) => t.id == arg).firstOrNull : null);
    final bm = kind == 'bm' ? s.bookmarks.where((b) => b.id == arg).firstOrNull : null;
    final payCard = kind == 'pay' ? s.accountById[arg] : null;
    final rec = recurring;
    d.editing = existing == null;
    d.type =
        template?.type ??
        rec?.type ??
        bm?.type ??
        (payCard != null ? TxType.transfer : (initialType ?? TxType.expense));
    int? payable() {
      if (payCard == null) return null;
      final st = s.cardStatus(payCard);
      return st.payable > 0 ? st.payable : st.owed;
    }

    final presetAmount = template != null
        ? (template.originalAmount != null ? (template.originalAmount! * 100).round() : template.amount)
        : rec?.amount ?? bm?.amount ?? payable();
    d.expr = presetAmount == null ? '' : minorToInput(presetAmount);
    d.currency = template?.currency ?? rec?.currency;
    d.accountId =
        template?.accountId ??
        rec?.accountId ??
        bm?.accountId ??
        payCard?.payFromAccountId ??
        (kind == 'acct' ? arg : null);
    d.toAccountId = template?.toAccountId ?? rec?.toAccountId ?? bm?.toAccountId ?? payCard?.id;
    d.categoryId = template?.categoryId ?? rec?.categoryId ?? bm?.categoryId;
    d.note = template?.note ?? rec?.note ?? bm?.note ?? (payCard != null ? 'Payment' : '');
    d.description = template?.description ?? rec?.description ?? bm?.description ?? '';
    d.tags = template?.tags ?? rec?.tags ?? '';
    if (existing != null) {
      d.whenMs = existing.date;
    } else if (rec != null) {
      d.whenMs = rec.nextDate;
    } else if (kind == 'copyd' && template != null) {
      d.whenMs = template.date;
    } else if (kind == 'day' && int.tryParse(arg ?? '') != null) {
      final day = LocalDate.ofEpochDay(int.parse(arg!)), now = DateTime.now();
      d.whenMs = DateTime(day.year, day.month, day.day, now.hour, now.minute, now.second).millisecondsSinceEpoch;
    } else {
      d.whenMs = DateTime.now().millisecondsSinceEpoch;
    }
    d.repeat = rec?.frequency ?? (kind == 'repeat' ? Frequency.monthly : null);
    d.installments = null;
    d.txId = const Uuid().v4();
    d.recurringId = const Uuid().v4();
    final fee = existing == null ? null : s.feeOf(existing);
    d.feeExpr = fee == null ? null : minorToInput(fee.amount);
    d.feeCurrency = fee == null ? null : s.accountById[fee.accountId]?.currency;
    panel = existing == null && template == null && rec == null
        ? firstEmptyPanel(d, amountFirst: s.settings.inputFromAmount)
        : EntryPanel.none;
    EntryChoiceOrigin origin(bool preset) => bm != null
        ? EntryChoiceOrigin.bookmark
        : preset
        ? EntryChoiceOrigin.preset
        : EntryChoiceOrigin.defaultValue;
    _setOrigins({
      'type': origin(template != null || rec != null || payCard != null || initialType != null),
      'account': origin(d.accountId != null),
      'destination': origin(d.toAccountId != null),
      'category': origin(d.categoryId != null),
      'amount': origin(d.expr.isNotEmpty),
      'tags': origin(d.tags.isNotEmpty),
    });
    _baseline = d.fields;
  }

  void _restore() {
    T? r<T>(String k) => _ui.read<T>('txEdit.$k');
    d = EntryDraft.fromRouteState(r);
    panel = EntryPanel.values[r<int>('panel')!];
    error = r<String>('error');
    savedNote = r<String>('savedNote');
    _showFieldErrors = r<bool>('showFieldErrors') ?? false;
    _setOrigins(r<Map<String, EntryChoiceOrigin>>('origins')!);
    rules
      ..state = r('ruleState')!
      ..base = {...r<Map<String, EntryChoiceOrigin>>('ruleBase')!};
    _baseline = r<List<String>>('baseline')!;
    _prefillDone = r<bool>('prefillDone') ?? false;
    _prefillResolved = r<bool>('prefillResolved') ?? false;
    _hintMerchant = r<String>('hintMerchant');
    _hintSource = r<String>('hintSource');
  }

  void _remember() {
    final values = <String, Object?>{
      ...d.toRouteState(),
      'panel': panel.index,
      'error': error,
      'savedNote': savedNote,
      'showFieldErrors': _showFieldErrors,
      'origins': {...origins},
      'ruleState': rules.state,
      'ruleBase': {...rules.base},
      'baseline': _baseline,
      'prefillDone': _prefillDone,
      'prefillResolved': _prefillResolved,
      'hintMerchant': _hintMerchant,
      'hintSource': _hintSource,
    };
    for (final e in values.entries) {
      _ui.write('txEdit.${e.key}', e.value);
    }
  }

  /// Saving contract item 9: fills an untouched new draft from the owning feature's provider.
  Future<void> _loadPrefill(LaunchPrefill launch) async {
    EntryPrefill? v;
    try {
      v = await _store.editorExtensions.prefill(launch.kind)?.load(launch.id);
    } catch (_) {
      v = null;
    }
    if (_disposed) return;
    if (v == null) {
      _change(() => error = 'This item is no longer available. You can still enter the entry yourself.', rules: false);
      return;
    }
    _prefillResolved = true;
    if (dirty) {
      _remember();
      return; // the user started typing first: keep what they typed
    }
    final p = v;
    _change(() {
      _hintMerchant = p.merchant;
      _hintSource = p.sourceLabel;
      if (p.type != null) d.type = p.type!;
      if (p.dateMs != null) d.whenMs = p.dateMs!;
      if (p.accountId != null) d.accountId = p.accountId;
      if (p.toAccountId != null) d.toAccountId = p.toAccountId;
      // Through the keypad's controller, so a prefilled amount is pristine (PLAN §7).
      if (p.amountMinor != null) _setExpr(minorToInput(p.amountMinor!));
      if (p.currency != null) d.currency = p.currency;
      if (p.note != null) _setNote(p.note!);
      if (p.description != null) _setDescription(p.description!);
      if (p.categoryId != null) d.categoryId = p.categoryId;
      if (p.tags != null) d.tags = p.tags!;
      d.fixed = {if (p.accountFixed && p.accountId != null) DraftField.account};
      for (final (key, set) in [
        ('type', p.type != null),
        ('account', p.accountId != null),
        ('destination', p.toAccountId != null),
        ('category', p.categoryId != null),
        ('amount', p.amountMinor != null),
        ('tags', p.tags != null),
      ]) {
        if (set) origins[key] = EntryChoiceOrigin.preset;
      }
      panel = firstEmptyPanel(d, amountFirst: true);
      _baseline = d.fields;
    });
  }
}
