// F3: the entry form's state and behaviour without widgets (PLAN §6). The screen renders it and shows dialogs;
// every write goes through `LedgerStore.submitEntry` (or `store.atomic` for a prefill's first save).
import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter/widgets.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';
import 'package:orbit/core/routing/navigation.dart' show OrbitRouteUiState;
import 'package:orbit/core/utils/amount_expression.dart' show evaluateAmount, minorToInput;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/rules/rules.dart' show RuleCodec;
import 'package:orbit/features/transactions/presentation/entry/entry_rules.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_sequence.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_validation.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_draft.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:uuid/uuid.dart';

export 'package:orbit/features/transactions/presentation/entry/entry_rules.dart' show EntryChoiceOrigin;
export 'package:orbit/features/transactions/presentation/entry/entry_sequence.dart' show EntryPanel;
export 'package:orbit/features/transactions/presentation/entry/entry_validation.dart' show EntryField;

part 'entry_controller_launch.dart';
part 'entry_controller_save.dart';

/// What a Save did.
sealed class EntrySaveOutcome {
  const EntrySaveOutcome();
}

/// Nothing saved; the draft and its messages stay.
class EntryNotSaved extends EntrySaveOutcome {
  const EntryNotSaved();
}

/// Saved and the form reset for the next entry (Continue).
class EntryContinued extends EntrySaveOutcome {
  const EntryContinued();
}

/// Saved; the form closes. [saved] is the entry as written, [isNew] when it did not exist before.
class EntryClosed extends EntrySaveOutcome {
  const EntryClosed(this.saved, {required this.isNew});
  final Tx saved;
  final bool isNew;
}

/// Add or edit one entry. [preset]: `pay:<cardId>`, `acct:<accountId>`, `bm:<bookmarkId>`, `copy:<txId>` (today's
/// date), `copyd:<txId>` (the entry's date), `day:<epochDay>`, `rec:<recurringId>`, `repeat`, `prefill:<kind>:<id>`.
/// The draft lives in route state so it survives tab returns; Back discards it.
class EntryController extends ChangeNotifier {
  EntryController(
    this._store,
    this._ui, {
    this.id,
    this.preset,
    this.initialType,
    this.feedbackHidden = false,
  }) {
    if (_ui.contains('txEdit.type')) {
      _restore();
    } else {
      _fromPresets();
      if (launch case final LaunchPrefill p) unawaited(_loadPrefill(p));
    }
    noteText.text = d.note;
    descriptionText.text = d.description;
    amount.setExpression(d.expr);
    fee.setExpression(_feeShown);
    noteText.addListener(_noteChanged);
    descriptionText.addListener(_descriptionChanged);
    amount.addListener(_amountKeyed);
    fee.addListener(_feeKeyed);
    _store.addListener(_ledgerChanged);
    _store.runtime.datasetGeneration.addListener(_generationChanged);
    _store.chosenBookmark.addListener(_bookmarkChosen);
    _listenRules();
    _remember();
    // A restore that happened while this page was away still detaches the draft.
    _generationChanged();
    _bookmarkChosen();
    _ledgerChanged();
  }

  final LedgerStore _store;
  final OrbitRouteUiState _ui;
  final String? id, preset, initialType;

  /// Save feedback follows the read-only (parent) privacy, not the editor's reveal.
  final bool feedbackHidden;

  final noteText = TextEditingController(), descriptionText = TextEditingController();

  /// The keypads edit these; the draft's `expr` / `feeExpr` stay the source of truth (F1 D11, PLAN §2).
  final amount = AmountController(), fee = AmountController();
  StreamSubscription<Set<TableUpdate>>? _rulesSub;
  bool _disposed = false, _syncing = false;

  EntryDraft d = EntryDraft(generation: 0, type: TxType.expense, whenMs: 0, txId: '', recurringId: '');
  final Map<String, EntryChoiceOrigin> origins = {};
  late final rules = EntryRuleBinding(origins);
  late List<String> _baseline;

  EntryPanel panel = EntryPanel.none;
  bool busy = false;

  /// A message that belongs to no single field (store refusals, replaced data, vanished items).
  String? error;

  /// "Saved ₹500.00" after Continue, or "Added to bookmarks".
  String? savedNote;

  /// Inline field messages show after the first Save that found one, then update live (PLAN §5 Errors).
  bool _showFieldErrors = false;

  /// A prefill launch saves through its provider once; later saves (Continue) are plain entries.
  bool _prefillDone = false;

  /// An initially unavailable prefill may become a manual draft. Once resolved, it must stay linked to its
  /// feature until the first successful save (including after restoring this route).
  bool _prefillResolved = false;

  /// The prefill's rule hints (merchant, source label); used only until the prefill is saved.
  String? _hintMerchant, _hintSource;

  // ---- Inputs resolved from route + ledger ----

  EntryLaunch get launch => EntryLaunch.parse(preset);
  String? get _presetKind => preset?.split(':').first;
  String? get _presetArg {
    final p = preset;
    if (p == null) return null;
    final i = p.indexOf(':');
    return i < 0 ? p : p.substring(i + 1);
  }

  LedgerView get s => _store.state;
  Tx? get existing => id == null || d.detached ? null : s.txs.where((t) => t.id == id).firstOrNull;
  Recurring? get recurring =>
      _presetKind == 'rec' && !d.detached ? s.recurring.where((r) => r.id == _presetArg).firstOrNull : null;
  bool get rulesActive => existing == null && recurring == null;
  bool get isTransfer => d.isTransfer;
  Account? get account => s.accountById[d.accountId];
  String get accountCurrency => account?.currency ?? s.mainCurrency;

  /// "From: <label>" under the type switch for a prefill (F7 supplies the text; PLAN §7).
  String? get sourceLabel => _prefillDone ? null : _hintSource;

  /// Fees can be added to a new, non-repeating transfer.
  bool get feesAllowed => isTransfer && d.repeat == null && recurring == null;

  /// The fee was typed in another currency than the account's (the account changed since).
  bool get staleFee => (d.feeExpr ?? '').isNotEmpty && d.feeCurrency != null && d.feeCurrency != accountCurrency;

  /// The system category of a saved entry is shown read-only (F2).
  bool get categoryLocked => SystemCategories.contains(existing?.categoryId);

  int? get amountMinor {
    final v = evaluateAmount(d.expr);
    return v == 0 ? null : v;
  }

  int? get feeMinor => d.feeExpr == null ? null : evaluateAmount(d.feeExpr!);

  /// The live inline messages, empty until a Save found a problem.
  Map<EntryField, String> get fieldErrors => _showFieldErrors ? _validate() : const {};

  Map<EntryField, String> _validate({bool requireCategory = true}) => validateEntry(
    type: d.type,
    accountId: d.accountId,
    toAccountId: d.toAccountId,
    categoryId: d.categoryId,
    amountMinor: amountMinor,
    feeExpr: d.feeExpr,
    feeCurrency: d.feeCurrency,
    accountCurrency: accountCurrency,
    categories: s.categories,
    existing: existing,
    requireCategory: requireCategory,
  );

  /// Recent categories of this type, newest first, for the picker's chips.
  List<String> get recentCategoryIds {
    final seen = <String>{};
    final rows = [
      for (final t in s.txs)
        if (t.type == d.type && t.categoryId != null) t,
    ]..sort((a, b) => b.date.compareTo(a.date));
    for (final t in rows) {
      seen.add(t.categoryId!);
      if (seen.length == 6) break;
    }
    return seen.toList();
  }

  /// Note autocomplete: up to six earlier notes that start with what was typed (0.5, PLAN §14).
  List<String> get noteSuggestions {
    final note = d.note.toLowerCase();
    if (!s.settings.autocomplete || note.isEmpty) return const [];
    return s.noteHistory.where((n) => n.toLowerCase().startsWith(note) && n.toLowerCase() != note).take(6).toList();
  }

  // ---- Setup ----

  void _setOrigins(Map<String, EntryChoiceOrigin> values) => origins
    ..clear()
    ..addAll(values);

  bool get dirty {
    final now = d.fields;
    for (var i = 0; i < now.length; i++) {
      if (now[i] != _baseline[i]) return true;
    }
    return false;
  }

  void _change(VoidCallback action, {bool rules = true}) {
    if (_disposed) return;
    action();
    if (rules) _runRules();
    _remember();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _rulesSub?.cancel();
    _store.removeListener(_ledgerChanged);
    _store.runtime.datasetGeneration.removeListener(_generationChanged);
    _store.chosenBookmark.removeListener(_bookmarkChosen);
    noteText.dispose();
    descriptionText.dispose();
    amount.dispose();
    fee.dispose();
    super.dispose();
  }

  // ---- Keypads ----

  /// The fee pad starts empty when the fee was typed in another currency.
  String get _feeShown => d.feeCurrency == accountCurrency ? (d.feeExpr ?? '') : '';

  /// Programmatic changes keep the keypad's text in step without counting as a key.
  void _sync(AmountController c, String text) {
    if (c.text == text) return;
    _syncing = true;
    try {
      c.setExpression(text);
    } finally {
      _syncing = false;
    }
  }

  void _setExpr(String v) {
    d.expr = v;
    _sync(amount, v);
  }

  void _amountKeyed() {
    if (_syncing || amount.text == d.expr) return;
    _change(() {
      origins['amount'] = EntryChoiceOrigin.explicit;
      d.expr = amount.text;
      error = null;
    });
  }

  void _feeKeyed() {
    if (_syncing || (fee.text == d.feeExpr && d.feeCurrency == accountCurrency)) return;
    _change(() {
      d.feeExpr = fee.text;
      d.feeCurrency = accountCurrency;
      error = null;
    }, rules: false);
  }

  // ---- Listeners ----

  void _noteChanged() {
    if (noteText.text == d.note) return;
    _change(() {
      d.note = noteText.text;
      d.editing = true;
      panel = EntryPanel.none;
    });
  }

  void _descriptionChanged() {
    if (descriptionText.text == d.description) return;
    _change(() {
      d.description = descriptionText.text;
      d.editing = true;
      panel = EntryPanel.none;
    });
  }

  /// A text field gained focus: the entry is being edited and no picker stays open.
  void textFocused() {
    if (d.editing && panel == EntryPanel.none) return;
    _change(() {
      d.editing = true;
      panel = EntryPanel.none;
    }, rules: false);
  }

  /// Rules feed the draft as they change. A table-update listener plus a one-shot read avoids the query-stream
  /// cleanup timer that would outlive this page.
  void _listenRules() {
    _rulesSub?.cancel();
    final db = _store.runtime.db;
    Future<void> read() async {
      try {
        final rows = await db.select(db.categorisationRules).get();
        final decoded = RuleCodec.decodeRows({for (final r in rows) r.id: r.ruleJson});
        if (_disposed) return;
        rules.rules = decoded;
        _change(() {});
      } catch (_) {
        // Unreadable rules simply suggest nothing; the Rules screen reports the damage.
      }
    }

    _rulesSub = db.tableUpdates(TableUpdateQuery.onTable(db.categorisationRules)).listen((_) => read());
    unawaited(read());
  }

  void _runRules() {
    if (!rulesActive || !s.loaded) return;
    rules.run(
      d,
      s,
      amountMinor,
      merchant: _prefillDone ? null : _hintMerchant,
      source: _prefillDone ? null : _hintSource,
    );
  }

  void _generationChanged() {
    final generation = _store.runtime.datasetGeneration.value;
    if (d.generation == generation) return;
    // Restored fields stay safe text/amount choices. Old edits become new drafts, never upserts of a potentially
    // unrelated row with the same ID in the replacement dataset.
    _change(() {
      d.generation = generation;
      d.detached = true;
      _store.chosenBookmark.value = null;
      d.txId = const Uuid().v4();
      d.recurringId = const Uuid().v4();
      error = 'Your data was replaced. Review this entry and choose its accounts and category again.';
      d.accountId = null;
      d.toAccountId = null;
      d.categoryId = null;
      rules.reset(d);
      d.feeExpr = null;
      d.feeCurrency = null;
      _sync(fee, '');
      d.repeat = null;
      d.installments = null;
      panel = EntryPanel.account;
    }, rules: false);
    _listenRules();
  }

  /// Recheck live selections after deletions as well as on Save. Never pick a substitute silently.
  void _ledgerChanged() {
    if (!s.loaded || _disposed) return;
    bool available(String? id) => id != null && s.accounts.any((a) => a.id == id && !a.deleted);
    final category = d.categoryId == null ? null : s.categoryById[d.categoryId];
    final account = d.accountId != null && !available(d.accountId);
    final destination = isTransfer && d.toAccountId != null && !available(d.toAccountId);
    final cat =
        !isTransfer &&
        d.categoryId != null &&
        (category == null || category.type != d.type || (category.archived && category.id != existing?.categoryId));
    if (account || destination || cat) {
      _change(() {
        if (account) d.accountId = null;
        if (destination) d.toAccountId = null;
        if (cat) d.categoryId = null;
        rules.reset(d);
        error = 'A selected account or category is no longer available. Choose it again before saving.';
      }, rules: false);
    } else {
      _change(() {});
    }
  }

  void _bookmarkChosen() {
    if (!s.loaded) return;
    final pending = _store.chosenBookmark.value;
    if (pending == null) return;
    _store.chosenBookmark.value = null;
    // Selection hands off an ID, not authority to replay an object resolved before replacement.
    final bookmark = s.bookmarks.where((b) => b.id == pending.id).firstOrNull;
    if (bookmark == null) {
      _change(() => error = 'This bookmark is no longer available. Your entry has not changed.', rules: false);
      return;
    }
    _change(() {
      // Undo rule fills first: a bookmark has no tags (and may have no account).
      rules.reset(d, undoFills: true);
      for (final key in ['type', 'tags', 'destination', 'category', 'amount']) {
        origins[key] = EntryChoiceOrigin.bookmark;
      }
      if (bookmark.accountId != null) origins['account'] = EntryChoiceOrigin.bookmark;
      d.type = bookmark.type;
      if (bookmark.amount != null) _setExpr(minorToInput(bookmark.amount!));
      d.accountId = bookmark.accountId ?? d.accountId;
      d.toAccountId = bookmark.toAccountId;
      d.categoryId = bookmark.categoryId;
      _setNote(bookmark.note);
      _setDescription(bookmark.description);
      panel = bookmark.amount == null ? EntryPanel.amount : EntryPanel.none;
    });
  }

  void _setNote(String v) {
    d.note = v;
    if (noteText.text != v) noteText.text = v;
  }

  void _setDescription(String v) {
    d.description = v;
    if (descriptionText.text != v) descriptionText.text = v;
  }

  // ---- Choices from the form ----

  void openPanel(EntryPanel p) => _change(() {
    d.editing = true;
    if (p == EntryPanel.fee && d.feeExpr == null) d.feeExpr = '';
    if (p == EntryPanel.fee) _sync(fee, _feeShown);
    panel = p;
  }, rules: false);

  /// Closes [p] if it is still the open panel (Close, Back, or a tap outside the sequence).
  void closePanel([EntryPanel? p]) {
    if (panel == EntryPanel.none || (p != null && panel != p)) return;
    _change(() => panel = EntryPanel.none, rules: false);
  }

  void setCurrency(String code) => _change(() => d.currency = code == accountCurrency ? null : code);

  void amountDone() => _change(() {
    _setExpr(amount.text);
    panel = afterAmount(d);
  });

  void feeDone() => _change(() {
    final f = d.feeExpr;
    if (f != null) {
      final v = evaluateAmount(f);
      d.feeExpr = v == null ? f : minorToInput(v);
      _sync(fee, d.feeExpr!);
    }
    panel = EntryPanel.none;
  }, rules: false);

  void removeFee() => _change(() {
    d.editing = true;
    d.feeExpr = null;
    d.feeCurrency = null;
    _sync(fee, '');
    if (panel == EntryPanel.fee) panel = EntryPanel.none;
  }, rules: false);

  void pickCategory(String categoryId) => _change(() {
    origins['category'] = EntryChoiceOrigin.explicit;
    d.categoryId = categoryId;
    error = null;
    panel = afterCategory(d, fresh: existing == null && !s.settings.inputFromAmount);
  });

  void pickAccount(String accountId, {required bool from}) => _change(() {
    final fresh = existing == null && !s.settings.inputFromAmount;
    error = null;
    if (from) {
      origins['account'] = EntryChoiceOrigin.explicit;
      d.accountId = accountId;
    } else {
      origins['destination'] = EntryChoiceOrigin.explicit;
      d.toAccountId = accountId;
    }
    panel = afterAccount(d, from: from, fresh: fresh);
  });

  /// The account picker's layout: groups and accounts in two columns, or a grid of accounts (0.5 toggle).
  void setAccountPickerGrouped(bool grouped) =>
      unawaited(_store.updateSettings(s.settings.copyWith(accountPickerGrouped: grouped)));

  void swapAccounts() => _change(() {
    d.editing = true;
    final from = d.accountId;
    d.accountId = d.toAccountId;
    d.toAccountId = from;
  });

  void chooseType(String type) => _change(() {
    origins['type'] = EntryChoiceOrigin.explicit;
    d.editing = true;
    if (d.type != type && !categoryLocked) {
      rules.reset(d, undoFills: true);
      d.type = type;
      origins['category'] = EntryChoiceOrigin.explicit;
      d.categoryId = null;
      if (type != TxType.transfer) {
        origins['destination'] = EntryChoiceOrigin.explicit;
        d.toAccountId = null;
      }
      if (panel == EntryPanel.category || panel == EntryPanel.toAccount || panel == EntryPanel.fee) {
        panel = EntryPanel.none;
      }
    }
  });

  void startEditing() => _change(() {
    d.editing = true;
    panel = EntryPanel.none;
  }, rules: false);

  void setDate(DateTime when) => _change(() => d.whenMs = when.millisecondsSinceEpoch);

  void setRepeat(String? frequency) => _change(() {
    d.repeat = frequency;
    if (frequency != null) d.installments = null;
  });

  void setInstallments(int? months) => _change(() {
    d.installments = months;
    if (months != null) d.repeat = null;
  });

  void setTags(Iterable<String> ids) => _change(() {
    origins['tags'] = EntryChoiceOrigin.explicit;
    d.tags = ids.join(',');
  });

  void removeTag(String tagId) => _change(() {
    d.editing = true;
    origins['tags'] = EntryChoiceOrigin.explicit;
    d.tags = d.tags.split(',').where((id) => id != tagId && id.isNotEmpty).join(',');
  });

  void dismissRule() => _change(() {
    d.editing = true;
    rules.dismiss(d);
  });

  /// Smart entry: a new entry takes this note's usual details, filling only what isn't chosen yet.
  void pickSuggestion(String note) {
    _setNote(note);
    _change(() {
      final u = existing == null && recurring == null ? s.usualFor(note) : null;
      if (u == null) return;
      if (origins['type']!.acceptsSuggestion &&
          origins['category']!.acceptsSuggestion &&
          origins['destination']!.acceptsSuggestion &&
          d.categoryId == null &&
          d.toAccountId == null) {
        d.type = u.type;
        origins['type'] = EntryChoiceOrigin.history;
      }
      if (d.type != u.type) return;
      if (d.categoryId == null && origins['category']!.acceptsSuggestion) {
        d.categoryId = u.categoryId;
        origins['category'] = EntryChoiceOrigin.history;
      }
      if (d.toAccountId == null && origins['destination']!.acceptsSuggestion) {
        d.toAccountId = u.toAccountId;
        origins['destination'] = EntryChoiceOrigin.history;
      }
      if (d.accountId == null &&
          origins['account']!.acceptsSuggestion &&
          s.accountById[u.accountId]?.deleted == false) {
        d.accountId = u.accountId;
        origins['account'] = EntryChoiceOrigin.history;
      }
      if (d.expr.isEmpty && d.currency == null && origins['amount']!.acceptsSuggestion) {
        _setExpr(minorToInput(u.amount));
        origins['amount'] = EntryChoiceOrigin.history;
      }
    });
  }

  /// Puts a saved entry back as it is stored.
  void cancelChanges() => _change(() {
    final original = existing;
    if (original != null) {
      d.type = original.type;
      _setExpr(
        minorToInput(original.originalAmount != null ? (original.originalAmount! * 100).round() : original.amount),
      );
      d.currency = original.currency;
      d.accountId = original.accountId;
      d.toAccountId = original.toAccountId;
      d.categoryId = original.categoryId;
      _setNote(original.note);
      _setDescription(original.description);
      d.tags = original.tags;
      d.whenMs = original.date;
      final fee = s.feeOf(original);
      d.feeExpr = fee == null ? null : minorToInput(fee.amount);
      d.feeCurrency = fee == null ? null : s.accountById[fee.accountId]?.currency;
      _sync(this.fee, _feeShown);
    }
    _baseline = d.fields;
    d.editing = false;
    panel = EntryPanel.none;
    error = null;
    _showFieldErrors = false;
  }, rules: false);
}
