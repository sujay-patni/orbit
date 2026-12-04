part of 'entry_controller.dart';

/// Checking, saving and the saved entry's actions.
extension EntrySaving on EntryController {
  /// The entry as it would be written, or null after showing why it cannot be.
  Tx? _build({bool forBookmark = false}) {
    if (!s.loaded || d.generation != _store.runtime.datasetGeneration.value) {
      _change(() => error = 'Your data is changing. Review the entry before saving.', rules: false);
      return null;
    }
    final existing = this.existing;
    if (entryReferenceIssues(
      d.type,
      d.accountId,
      d.toAccountId,
      d.categoryId,
      s.accounts,
      s.categories,
      historicalCategoryId: existing?.categoryId,
    )) {
      _change(
        () => error = 'A selected account or category is no longer available. Choose it again before saving.',
        rules: false,
      );
      return null;
    }
    final errors = _validate(requireCategory: !forBookmark);
    if (errors.isNotEmpty) {
      _change(() {
        _showFieldErrors = true;
        error = null;
        panel = switch (errors.keys.first) {
          EntryField.account => EntryPanel.account,
          EntryField.toAccount => EntryPanel.toAccount,
          EntryField.category => categoryLocked ? EntryPanel.none : EntryPanel.category,
          EntryField.amount => EntryPanel.amount,
          EntryField.fee => EntryPanel.fee,
        };
        if (panel == EntryPanel.fee) _sync(fee, _feeShown);
      }, rules: false);
      return null;
    }
    final amt = amountMinor!, acctCur = accountCurrency, now = DateTime.now().millisecondsSinceEpoch;
    final paidIn = d.currency != null && d.currency != acctCur ? d.currency : null;
    final inAccount = paidIn != null ? s.convert(amt, paidIn, acctCur) : amt;
    final toCur = s.accountById[d.toAccountId]?.currency;
    return Tx(
      id: existing?.id ?? d.txId,
      type: d.type,
      date: d.whenMs,
      accountId: d.accountId!,
      toAccountId: isTransfer ? d.toAccountId : null,
      amount: inAccount,
      toAmount: isTransfer && toCur != null && toCur != acctCur ? s.convert(inAccount, acctCur, toCur) : null,
      categoryId: isTransfer ? null : d.categoryId,
      note: d.note.trim(),
      description: d.description.trim(),
      currency: paidIn,
      originalAmount: paidIn != null ? amt / 100.0 : null,
      recurringId: existing?.recurringId,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      tags: d.tags,
      splitId: existing?.splitId,
      splitPart: existing?.splitPart,
      splitTotal: existing?.splitTotal,
      feeId: existing?.feeId,
    );
  }

  /// Plain saves go to `submitEntry`; the first save of a prefill goes through `store.atomic` with the item's
  /// source and the provider's "on saved" step in the same transaction.
  Future<EntrySubmitResult> _submit(EntryWriteRequest request, int generation) async {
    final launch = this.launch;
    final provider = launch is LaunchPrefill && !_prefillDone ? _store.editorExtensions.prefill(launch.kind) : null;
    final item = provider == null ? null : await provider.load((launch as LaunchPrefill).id);
    if (provider == null || item == null) {
      if (launch is LaunchPrefill && !_prefillDone && _prefillResolved) {
        return const EntryFailed('This item is no longer available. Close this screen and review it again.');
      }
      return _store.submitEntry(request, expectedDatasetGeneration: generation);
    }
    final id = (launch as LaunchPrefill).id;
    final result = await _store.atomic(generation, (w) async {
      final ids = await w.save(request);
      await provider.onSaved(w, id, ids);
    }, source: item.source);
    return switch (result) {
      Saved() => const EntrySaved(),
      AlreadySaved() => const EntryFailed('This item was already saved. Close this screen to keep that entry.'),
      Refused(:final message) => EntryFailed(
        message == LedgerStore.replacedMessage ? 'Your data was replaced. Review this entry before saving.' : message,
      ),
      Failed() => const EntryFailed('Could not save. Your entry is still here; please try again.'),
    };
  }

  Future<EntrySaveOutcome> save({required bool andContinue}) async {
    if (busy) return const EntryNotSaved();
    final t = _build();
    if (t == null) return const EntryNotSaved();
    final existing = this.existing;
    final request = d.toWriteRequest(
      t,
      schedule: recurring,
      existing: existing,
      amountMinor: amountMinor!,
      fee: d.feeExpr == null ? null : evaluateAmount(d.feeExpr!),
    );
    final generationAtSave = d.generation;
    _change(() {
      error = null;
      busy = true;
    }, rules: false);
    EntrySubmitResult result;
    try {
      result = await _submit(request, generationAtSave);
    } catch (_) {
      result = const EntryFailed('Could not save. Your entry is still here; please try again.');
    }
    if (_disposed) return const EntryNotSaved();
    busy = false;
    switch (result) {
      case EntryFailed(:final message):
        _change(() => error = message, rules: false); // draft stays as typed
        return const EntryNotSaved();
      case EntrySaved():
        if (launch is LaunchPrefill) _prefillDone = true;
        if (d.generation != generationAtSave) {
          _change(() => error = 'Your data was replaced. Review this entry before saving.', rules: false);
          return const EntryNotSaved();
        }
        if (!andContinue) {
          _change(() {}, rules: false);
          return EntryClosed(t, isNew: existing == null && recurring == null);
        }
        final saved = 'Saved ${money(t.amount, accountCurrency)}';
        _change(() {
          savedNote = feedbackHidden ? 'Saved' : saved;
          _setExpr('');
          _setNote('');
          _setDescription('');
          d.tags = '';
          d.repeat = null;
          d.installments = null;
          d.feeExpr = null;
          d.feeCurrency = null;
          _sync(fee, '');
          error = null;
          _showFieldErrors = false;
          d.txId = const Uuid().v4();
          d.recurringId = const Uuid().v4();
          origins['amount'] = EntryChoiceOrigin.defaultValue;
          rules.reset(d);
          origins['tags'] = EntryChoiceOrigin.defaultValue;
          _baseline = d.fields;
          panel = EntryPanel.amount;
        }, rules: false);
        return const EntryContinued();
    }
  }

  /// The saved-entry Bookmark action: a template of the entry as shown.
  void bookmark() {
    final t = _build(forBookmark: true);
    if (t == null) return;
    final marks = s.bookmarks;
    unawaited(
      _store.saveBookmark(
        Bookmark(
          id: const Uuid().v4(),
          type: t.type,
          accountId: t.accountId,
          toAccountId: t.toAccountId,
          amount: t.amount,
          categoryId: t.categoryId,
          note: t.note,
          description: t.description,
          sortOrder: (marks.isEmpty ? 0 : marks.map((b) => b.sortOrder).reduce(math.max)) + 1,
        ),
      ),
    );
    _change(() => savedNote = 'Added to bookmarks', rules: false);
  }

  /// Deletes the saved entry; refusals reach the shell's messages.
  void delete() {
    final e = existing;
    if (e != null) unawaited(_store.deleteTx(e.id));
  }

  /// The saved-entry actions other features registered (F4 split, F6 goals).
  List<EditorAction> get savedEntryActions {
    final e = existing;
    return e == null ? const [] : _store.editorExtensions.actionsFor(e);
  }

  /// The first action offered after saving a new entry (D-F3-5), if any applies to [saved].
  EditorAction? offerAfterSave(Tx saved) =>
      _store.editorExtensions.actions.where((a) => a.offerAfterSave && (a.appliesTo?.call(saved) ?? true)).firstOrNull;

  /// The saved entry as the ledger now holds it (for actions run after the form closed).
  Tx? stored(String txId) => s.txs.where((t) => t.id == txId).firstOrNull;
}
