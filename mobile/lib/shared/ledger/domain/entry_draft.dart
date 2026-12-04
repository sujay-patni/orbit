// F10 slice C (PLAN rev 4, "Slice C"): the entry editor's draft and launch input as plain Dart, so the editor
// screen, F1 / F6 extension points and F9's restyle work against a tested model instead of widget state.
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Recurring, Tx, TxType;
import 'package:orbit/shared/ledger/domain/money.dart' show firstOccurrence;

/// What the editor was opened for. Parsed from the route's `preset` string, which keeps its 0.4.2 format:
/// `pay:<cardId>`, `acct:<accountId>`, `bm:<bookmarkId>`, `copy:<txId>`, `copyd:<txId>`, `day:<epochDay>`,
/// `rec:<recurringId>`, `repeat`, and (new) `prefill:<kind>:<opaque id>`. No amounts travel in a route.
sealed class EntryLaunch {
  const EntryLaunch();

  static EntryLaunch parse(String? preset) {
    if (preset == null || preset.isEmpty) return const LaunchNew();
    final i = preset.indexOf(':');
    final kind = i < 0 ? preset : preset.substring(0, i);
    final arg = i < 0 ? preset : preset.substring(i + 1);
    return switch (kind) {
      'pay' => LaunchPayCard(arg),
      'acct' => LaunchAccount(arg),
      'bm' => LaunchBookmark(arg),
      'copy' => LaunchCopy(arg, keepDate: false),
      'copyd' => LaunchCopy(arg, keepDate: true),
      'day' => int.tryParse(arg) == null ? const LaunchNew() : LaunchDay(int.parse(arg)),
      'rec' => LaunchRecurring(arg),
      'repeat' => const LaunchRepeat(),
      'prefill' => LaunchPrefill.parse(arg) ?? const LaunchNew(),
      _ => const LaunchNew(),
    };
  }

  /// The route string; [parse] of it gives an equal launch.
  String? get preset;
}

class LaunchNew extends EntryLaunch {
  const LaunchNew();
  @override
  String? get preset => null;
  @override
  bool operator ==(Object other) => other is LaunchNew;
  @override
  int get hashCode => 0;
}

class LaunchPayCard extends EntryLaunch {
  const LaunchPayCard(this.cardId);
  final String cardId;
  @override
  String get preset => 'pay:$cardId';
  @override
  bool operator ==(Object other) => other is LaunchPayCard && other.cardId == cardId;
  @override
  int get hashCode => cardId.hashCode;
}

class LaunchAccount extends EntryLaunch {
  const LaunchAccount(this.accountId);
  final String accountId;
  @override
  String get preset => 'acct:$accountId';
  @override
  bool operator ==(Object other) => other is LaunchAccount && other.accountId == accountId;
  @override
  int get hashCode => accountId.hashCode;
}

class LaunchBookmark extends EntryLaunch {
  const LaunchBookmark(this.bookmarkId);
  final String bookmarkId;
  @override
  String get preset => 'bm:$bookmarkId';
  @override
  bool operator ==(Object other) => other is LaunchBookmark && other.bookmarkId == bookmarkId;
  @override
  int get hashCode => bookmarkId.hashCode;
}

/// Copy of an entry: today's date, or the entry's own date when [keepDate].
class LaunchCopy extends EntryLaunch {
  const LaunchCopy(this.txId, {required this.keepDate});
  final String txId;
  final bool keepDate;
  @override
  String get preset => '${keepDate ? 'copyd' : 'copy'}:$txId';
  @override
  bool operator ==(Object other) => other is LaunchCopy && other.txId == txId && other.keepDate == keepDate;
  @override
  int get hashCode => Object.hash(txId, keepDate);
}

/// New entry on a calendar day (time of day = now).
class LaunchDay extends EntryLaunch {
  const LaunchDay(this.epochDay);
  final int epochDay;
  @override
  String get preset => 'day:$epochDay';
  @override
  bool operator ==(Object other) => other is LaunchDay && other.epochDay == epochDay;
  @override
  int get hashCode => epochDay.hashCode;
}

/// Edit a recurring schedule's template.
class LaunchRecurring extends EntryLaunch {
  const LaunchRecurring(this.recurringId);
  final String recurringId;
  @override
  String get preset => 'rec:$recurringId';
  @override
  bool operator ==(Object other) => other is LaunchRecurring && other.recurringId == recurringId;
  @override
  int get hashCode => recurringId.hashCode;
}

/// New repeating entry (monthly by default).
class LaunchRepeat extends EntryLaunch {
  const LaunchRepeat();
  @override
  String get preset => 'repeat';
  @override
  bool operator ==(Object other) => other is LaunchRepeat;
  @override
  int get hashCode => 1;
}

/// Saving contract item 9: a feature-owned prefill. [kind] names the provider (for example `capture`); [id] is
/// opaque to the editor. The provider supplies the values; nothing else travels in the route.
class LaunchPrefill extends EntryLaunch {
  const LaunchPrefill(this.kind, this.id) : assert(kind != '' && id != '');
  final String kind, id;

  static LaunchPrefill? parse(String arg) {
    final i = arg.indexOf(':');
    if (i <= 0 || i == arg.length - 1) return null;
    return LaunchPrefill(arg.substring(0, i), arg.substring(i + 1));
  }

  @override
  String get preset => 'prefill:$kind:$id';
  @override
  bool operator ==(Object other) => other is LaunchPrefill && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
}

/// The fields of an entry draft, in the order `firstEmptyField` checks them (F9 L9: open on the first empty field).
enum DraftField { amount, account, toAccount, category }

/// The entry editor's draft values. Mutable on purpose: the screen edits it in place and writes it to route state
/// after every change, so a tab return or process restore shows the same draft. Back discards it (F9 L8).
class EntryDraft {
  EntryDraft({
    required this.generation,
    required this.type,
    required this.whenMs,
    required this.txId,
    required this.recurringId,
    this.detached = false,
    this.editing = true,
    this.expr = '',
    this.currency,
    this.accountId,
    this.toAccountId,
    this.categoryId,
    this.note = '',
    this.description = '',
    this.tags = '',
    this.repeat,
    this.installments,
    this.feeExpr,
    this.feeCurrency,
    this.fixed = const {},
  });

  /// The dataset generation the draft started from; a save under another generation is refused.
  int generation;

  /// True after a restore replaced the data: the draft no longer edits the stored entry.
  bool detached;

  /// False while an existing entry is only being viewed.
  bool editing;

  String type, expr, note, description, tags, txId, recurringId;
  String? currency, accountId, toAccountId, categoryId, repeat, feeExpr, feeCurrency;
  int? installments;
  int whenMs;

  /// Fields a launch fixed (for example a prefill's `accountFixed`); they count as filled.
  Set<DraftField> fixed;

  bool get isTransfer => type == TxType.transfer;

  /// F9 L9: the first field the user still has to fill, in a fixed order; null when nothing is missing.
  /// Prefilled and launch-fixed values count as filled. Category is optional, so it is suggested only when
  /// the entry is not a transfer and nothing else is missing.
  DraftField? get firstEmptyField {
    bool filled(DraftField f) =>
        fixed.contains(f) ||
        switch (f) {
          DraftField.amount => expr.trim().isNotEmpty,
          DraftField.account => accountId != null,
          DraftField.toAccount => !isTransfer || toAccountId != null,
          DraftField.category => isTransfer || categoryId != null,
        };
    for (final f in DraftField.values) {
      if (!filled(f)) return f;
    }
    return null;
  }

  /// Restorable values only, for "has the user changed anything?" (focus and panels do not count).
  List<String> get fields => [
    type,
    expr,
    currency ?? '',
    accountId ?? '',
    toAccountId ?? '',
    categoryId ?? '',
    note,
    description,
    tags,
    '$whenMs',
    repeat ?? '',
    installments?.toString() ?? '',
    feeExpr ?? '<none>',
    feeCurrency ?? '',
  ];

  /// Route-state values under the 0.4.2 keys (`txEdit.<key>`), so drafts saved by an older build still restore.
  Map<String, Object?> toRouteState() => {
    'generation': generation,
    'detached': detached,
    'editing': editing,
    'type': type,
    'expr': expr,
    'currency': currency,
    'account': accountId,
    'to': toAccountId,
    'category': categoryId,
    'note': note,
    'description': description,
    'tags': tags,
    'when': whenMs,
    'repeat': repeat,
    'installments': installments,
    'txId': txId,
    'recId': recurringId,
    'fee': feeExpr,
    'feeCurrency': feeCurrency,
    'fixed': [for (final f in fixed) f.name],
  };

  /// Reads what [toRouteState] wrote. [read] returns the value stored under a key, or null.
  static EntryDraft fromRouteState(T? Function<T>(String key) read) => EntryDraft(
    generation: read<int>('generation')!,
    detached: read<bool>('detached')!,
    editing: read<bool>('editing')!,
    type: read<String>('type')!,
    expr: read<String>('expr')!,
    currency: read<String>('currency'),
    accountId: read<String>('account'),
    toAccountId: read<String>('to'),
    categoryId: read<String>('category'),
    note: read<String>('note')!,
    description: read<String>('description')!,
    tags: read<String>('tags')!,
    whenMs: read<int>('when')!,
    repeat: read<String>('repeat'),
    installments: read<int>('installments'),
    txId: read<String>('txId')!,
    recurringId: read<String>('recId')!,
    feeExpr: read<String>('fee'),
    feeCurrency: read<String>('feeCurrency'),
    // Absent in drafts saved before slice C.
    fixed: {for (final n in read<List<String>>('fixed') ?? const <String>[]) DraftField.values.byName(n)},
  );

  /// Which save this draft is (0.4.2 editor rules, unchanged): a schedule's template when editing [schedule];
  /// instalments or a new repeating entry for a new entry; a transfer (or an entry that was one) with its fee;
  /// else a single entry. [t] is the validated entry the screen built; [amountMinor] the typed amount in its own
  /// currency; [fee] the evaluated fee expression (null or 0 = none).
  EntryWriteRequest toWriteRequest(Tx t, {Recurring? schedule, Tx? existing, required int amountMinor, int? fee}) {
    if (schedule != null) {
      final freq = repeat ?? schedule.frequency;
      final next = firstOccurrence(t.date, freq);
      return RecurringTemplate(
        Recurring(
          id: schedule.id,
          type: t.type,
          accountId: t.accountId,
          toAccountId: t.toAccountId,
          amount: amountMinor,
          categoryId: t.categoryId,
          note: t.note,
          description: t.description,
          tags: t.tags,
          currency: t.currency,
          frequency: freq,
          nextDate: next,
          endDate: schedule.endDate,
          active: schedule.endDate == null || next <= schedule.endDate!,
        ),
      );
    }
    final inst = installments;
    if (existing == null && inst != null && inst > 1) return InstallmentEntry(t, inst);
    if (existing == null && repeat != null) {
      return RepeatingEntry(
        t,
        Recurring(
          id: recurringId,
          type: t.type,
          accountId: t.accountId,
          toAccountId: t.toAccountId,
          amount: amountMinor,
          categoryId: t.categoryId,
          note: t.note,
          frequency: repeat!,
          nextDate: t.date,
          currency: t.currency,
          description: t.description,
          tags: t.tags,
        ),
      );
    }
    if (isTransfer || existing?.type == TxType.transfer) {
      return TransferEntry(t, isTransfer && fee != null && fee > 0 ? fee : null);
    }
    return SingleEntry(t);
  }
}
