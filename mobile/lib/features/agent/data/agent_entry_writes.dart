import 'dart:convert';

import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_history.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/backup/backup.dart' show Backup;
import 'package:orbit/features/budgets/budgets.dart' show BudgetPeriodKind, BudgetStore;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart' show money;
import 'package:orbit/shared/ledger/domain/periods.dart' show monthOf;
import 'package:uuid/uuid.dart';

/// F11 P2: an agent adds one plain expense or income entry or one same-currency transfer, or changes an existing
/// entry's category, tags or note (PLAN rev 4, D9).
///
/// [preview] runs the block through `store.check` (same checks, always rolled back) and keeps the draft in
/// memory for [previewLifetime]. [commit] runs the same block through `store.atomic` with source
/// `agent/<connection id>:<request key>`, so a retried commit is saved once, and writes the `agent_history`
/// row in the same transaction. The connection's write permission and policy are re-checked inside the block.
/// With the Trash permission it also moves entries to Trash and undoes its own changes. Exposed as
/// `orbit_preview_entry` / `orbit_preview_edit` / `orbit_preview_trash` / `orbit_preview_undo` / `orbit_commit`.
class AgentEntryWrites {
  AgentEntryWrites(this.store, this.connections, {int Function()? clock, String Function()? newId})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
      _newId = newId ?? (() => const Uuid().v4()) {
    if (!identical(connections.db, store.runtime.db)) throw ArgumentError('Connection store must share the database.');
  }

  final LedgerStore store;
  final AgentConnectionStore connections;
  final int Function() _clock;
  final String Function() _newId;

  static const sourceKind = 'agent';
  static const tool = 'orbit_add_entry', editTool = 'orbit_edit_entry';
  static const trashTool = 'orbit_move_to_trash', undoTool = 'orbit_undo', budgetTool = 'orbit_set_budget';
  static const unknownBudget = 'Unknown budget.';
  static const maxTrash = 100;
  static const noTrash = 'This connection may not move entries to Trash or undo changes.';
  static const changedSince = 'This entry changed since. Nothing was undone.';
  static const linkedMessage =
      'This entry belongs to a shared expense, trade, goal or captured bill. Change it in Orbit on the phone.';
  static const unknownEntry = 'Unknown entry.';
  static const previewLifetime = Duration(minutes: 10);
  static const maxPreviews = 100;
  static const _types = {TxType.expense, TxType.income, TxType.transfer};
  static const writeLimitMessage = 'Write limit reached for this connection (30 changes an hour). Try again later.';

  OrbitRuntime get runtime => store.runtime;
  final _previews = <String, _Draft>{};

  /// Validates [args] and dry-runs the save. Returns what would be saved plus a `previewId`; saves nothing.
  ///
  /// Arguments: `type` (expense | income | transfer), `account_id` (the source for a transfer), `to_account_id`
  /// (transfers only, a different account in the same currency), `amount` (positive integer, minor units),
  /// `date` (ISO yyyy-MM-dd), optional `category_id` (not for transfers), optional `note` (at most 500 characters).
  Future<Map<String, Object?>> preview(
    AgentConnection connection,
    Map<String, Object?> args, {
    required int expectedGeneration,
  }) async {
    _need(connection);
    final input = _Input.parse(args);
    if (input.hiddenFrom(connection)) throw const AgentRefusal('Unknown account.');
    final generation = expectedGeneration;
    late String summary;
    final result = await store.check(generation, (w) async {
      if (await connections.currentInBlock(connection) case final c? when c.may) {
        try {
          summary = await _summary(OrbitDao(w.db), input);
        } on AgentRefusal catch (e) {
          w.refuse(e.message); // A throw inside the block would surface as the generic failure.
        }
        await w.save(input.request('preview', _clock()));
      } else {
        w.refuse(_noWrite);
      }
    });
    _throwUnlessSaved(result);
    return _keep(connection, input, generation, summary);
  }

  /// Validates an edit of one existing entry and dry-runs it with the store's edit checks; saves nothing.
  ///
  /// Arguments: `entry_id`, and at least one of `category_id` (not for transfers), `tags` (list of tag ids; replaces
  /// the entry's tags, `[]` clears them) and `note` (at most 500 characters; refused when the connection hides notes).
  /// Entries on a hidden account are unknown; entries another feature owns (shared expense, trade, goal, captured
  /// bill) are refused. The commit is refused if the entry changed after this preview.
  Future<Map<String, Object?>> previewEdit(
    AgentConnection connection,
    Map<String, Object?> args, {
    required int expectedGeneration,
  }) async {
    _need(connection);
    final edit = _Edit.parse(args);
    if (edit.note != null && connection.hideNotes) {
      throw const AgentRefusal('This connection cannot see notes, so it cannot change them.');
    }
    late _Edited edited;
    final result = await store.check(expectedGeneration, (w) async {
      final current = await connections.currentInBlock(connection);
      if (current == null || !current.may) w.refuse(_noWrite);
      try {
        edited = await edit.apply(w, store, current, now: _clock());
      } on AgentRefusal catch (e) {
        w.refuse(e.message);
      }
    });
    _throwUnlessSaved(result);
    edit.baseline = edited;
    return _keep(connection, edit, expectedGeneration, edited.summary);
  }

  /// Dry-runs moving `entry_ids` (1–100 entries) to Trash; needs the Trash permission. Hidden or missing entries are
  /// unknown, entries another feature owns are refused; the commit refuses if any entry changed since.
  Future<Map<String, Object?>> previewTrash(
    AgentConnection connection,
    Map<String, Object?> args, {
    required int expectedGeneration,
  }) async {
    _need(connection, AgentScope.trash);
    final trash = _Trash.parse(args);
    return _previewChecked(connection, trash, expectedGeneration, (w, current) => trash.apply(w, store, current));
  }

  /// Dry-runs undoing one of this connection's changes (`history_id` from a commit); needs the Trash permission.
  /// An added entry goes to Trash, an edit gets its previous values back, trashed entries are restored. Refused when
  /// the entries changed since, the change was already undone, or it is itself an undo.
  Future<Map<String, Object?>> previewUndo(
    AgentConnection connection,
    Map<String, Object?> args, {
    required int expectedGeneration,
  }) async {
    _need(connection, AgentScope.trash);
    final undo = _Undo.parse(args);
    return _previewChecked(connection, undo, expectedGeneration, (w, current) => undo.apply(w, store, current));
  }

  /// Dry-runs changing an existing monthly budget's amount (F3's budgets, through the shared `w.saveBudget`).
  ///
  /// Arguments: optional `category_id` (absent = the overall "All" budget), `amount` (positive integer, minor
  /// units), optional `month` (yyyy-MM: that month only; absent = the default amount from next month on, like
  /// "Default Budget" on the phone). Weekly budgets are refused. The commit refuses if the budget changed since.
  Future<Map<String, Object?>> previewBudget(
    AgentConnection connection,
    Map<String, Object?> args, {
    required int expectedGeneration,
  }) async {
    _need(connection);
    final budget = _BudgetAmount.parse(args);
    return _previewChecked(
      connection,
      budget,
      expectedGeneration,
      (w, current) => budget.apply(w, store, now: _clock()),
    );
  }

  Future<Map<String, Object?>> _previewChecked(
    AgentConnection connection,
    _Change change,
    int generation,
    Future<_Edited> Function(LedgerWriter w, AgentConnection current) apply,
  ) async {
    late _Edited checked;
    final result = await store.check(generation, (w) async {
      final current = await connections.currentInBlock(connection);
      if (current == null || !current.may || !current.scopes.contains(change.scope)) {
        w.refuse(change.scope == AgentScope.trash && current != null && current.may ? noTrash : _noWrite);
      }
      try {
        checked = await apply(w, current);
      } on AgentRefusal catch (e) {
        w.refuse(e.message);
      }
    });
    _throwUnlessSaved(result);
    change.baseline = checked;
    return _keep(connection, change, generation, checked.summary);
  }

  Map<String, Object?> _keep(AgentConnection connection, _Change change, int generation, String summary) {
    _prune();
    if (_previews.length >= maxPreviews) throw const AgentRefusal('Too many open previews. Commit or wait.');
    final id = _newId();
    _previews[id] = _Draft(connection.id, change, generation, _clock() + previewLifetime.inMilliseconds, summary);
    return {
      'previewId': id,
      'summary': summary,
      'entry': change.toJson(),
      'expiresInSeconds': previewLifetime.inSeconds,
    };
  }

  /// Saves the previewed entry once. [requestKey] identifies this commit; a retry with the same key returns the
  /// first result and writes nothing, also when [previewId] was already used up by that first commit. Refuses if
  /// the preview expired, belongs to another connection, Orbit's data was replaced since the preview, or the
  /// connection lost write permission. A preview is single-use: while one commit of it runs, another is refused;
  /// a commit that saves nothing frees it for a retry.
  ///
  /// [admission], when given, is asked for a write slot inside the save block only after every check passed, and
  /// the slot is released when nothing was saved (refusal, failure, already saved), so only real writes count.
  Future<Map<String, Object?>> commit(
    AgentConnection connection, {
    required String previewId,
    required String requestKey,
    AgentWriteAdmission? admission,
  }) async {
    _need(connection);
    if (requestKey.trim().isEmpty || requestKey.length > 200 || requestKey.contains(RegExp(r'[\x00-\x1f]'))) {
      throw const AgentRefusal('request_key must be 1–200 printable characters.');
    }
    _prune();
    final draft = _previews[previewId];
    final externalId = '${connection.id}:$requestKey';
    if (draft == null || draft.connectionId != connection.id) {
      // A literal resend after the first commit landed (lost response, timeout): answer from the saved source.
      if (await store.sourceEntries(sourceKind, externalId) case (final record, _)?) {
        return {'status': 'already_saved', 'entryIds': record.txIds};
      }
      throw const AgentRefusal('Preview not found or expired. Preview again.');
    }
    // Single use: claimed synchronously (no await since the lookup), so a concurrent second commit of this preview
    // is refused instead of saving a duplicate. Released below unless the entry was saved (or already was).
    if (draft.inFlight) throw const AgentRefusal('This preview is already being saved.');
    draft.inFlight = true;
    var done = false;
    try {
      final out = await _commitDraft(draft, connection, requestKey, externalId, admission);
      done = true;
      _previews.remove(previewId);
      return out;
    } finally {
      if (!done) draft.inFlight = false;
    }
  }

  Future<Map<String, Object?>> _commitDraft(
    _Draft draft,
    AgentConnection connection,
    String requestKey,
    String externalId,
    AgentWriteAdmission? admission,
  ) async {
    final source = EntrySource(sourceKind, externalId, 1);
    final now = _clock();
    final historyId = _newId();
    var reserved = false;
    final AtomicResult result;
    try {
      result = await store.atomic(draft.generation, (w) async {
        final current = await connections.currentInBlock(connection);
        if (current == null || !current.may) w.refuse(_noWrite);
        if (!current.scopes.contains(draft.change.scope)) w.refuse(noTrash);
        void admit() {
          if (admission != null && !reserved) {
            if (!admission.reserve()) w.refuse(writeLimitMessage);
            reserved = true;
          }
        }

        await _write(w, current, draft, requestKey, historyId, now, admit);
      }, source: source);
    } catch (_) {
      if (reserved) admission!.release();
      rethrow;
    }
    if (reserved && result is! Saved) admission!.release();
    switch (result) {
      case Saved(:final ids):
        final entryIds = ids.isEmpty ? draft.change.entryIds : ids;
        return {
          'status': 'saved',
          'entryIds': entryIds,
          'historyId': historyId,
          'summary': '${draft.change.verb} ${draft.summary}',
        };
      case AlreadySaved(:final record):
        return {'status': 'already_saved', 'entryIds': record.txIds};
      default:
        _throwUnlessSaved(result);
        throw StateError('unreachable');
    }
  }

  Future<void> _write(
    LedgerWriter w,
    AgentConnection current,
    _Draft draft,
    String requestKey,
    String historyId,
    int now,
    void Function() admit,
  ) async {
    final List<String> ids;
    Map<String, Object?>? before;
    Map<String, Object?> after;
    switch (draft.change) {
      case final _Input input:
        if (input.hiddenFrom(current)) w.refuse('Unknown account.');
        admit();
        ids = await w.save(input.request(_newId(), now));
        after = input.toJson();
      case final _Edit edit:
        try {
          final done = await edit.apply(w, store, current, now: now, admit: admit, expected: edit.baseline);
          (before, after) = (done.before, done.after);
        } on AgentRefusal catch (e) {
          w.refuse(e.message);
        }
        ids = [edit.entryId];
      case final _Trash trash:
        try {
          final done = await trash.apply(w, store, current, admit: admit, expected: trash.baseline);
          (before, after) = (done.before, done.after);
        } on AgentRefusal catch (e) {
          w.refuse(e.message);
        }
        ids = trash.entryIds;
      case final _BudgetAmount budget:
        try {
          final done = await budget.apply(w, store, now: now, admit: admit, expected: budget.baseline);
          (before, after) = (done.before, done.after);
        } on AgentRefusal catch (e) {
          w.refuse(e.message);
        }
        ids = const [];
      case final _Undo undo:
        try {
          final done = await undo.apply(w, store, current, admit: admit, now: now);
          (before, after) = (done.before, done.after);
          ids = undo.target!.entryIds;
        } on AgentRefusal catch (e) {
          w.refuse(e.message);
        }
    }
    final undoOf = switch (draft.change) {
      _Undo(:final historyId) => historyId,
      _ => null,
    };
    await AgentHistoryStore(w.db).insert(
      AgentChange(
        id: historyId,
        connectionId: current.id,
        connectionName: current.name,
        tool: draft.change.tool,
        requestKey: requestKey,
        summary: '${draft.change.verb} ${draft.summary}',
        entryIds: ids,
        before: before,
        after: after,
        createdAt: now,
        undoOf: undoOf,
      ),
    );
  }

  static const phoneConnectionId = 'phone', phoneName = 'You, on the phone';

  /// Undo from the Agents → History screen: the owner may undo any agent's change (no hidden-account limit, no
  /// write budget). Same checks as `orbit_preview_undo` (refused when the entries changed since, already undone or
  /// itself an undo), applied once: source `agent/phone:undo:<history id>`. Returns null when undone, else the reason.
  Future<String?> undoFromPhone(String historyId, {required int expectedGeneration}) async {
    final undo = _Undo(historyId);
    final now = _clock();
    final result = await store.atomic(expectedGeneration, (w) async {
      final _Edited done;
      try {
        done = await undo.apply(w, store, null, now: now);
      } on AgentRefusal catch (e) {
        w.refuse(e.message);
      }
      await AgentHistoryStore(w.db).insert(
        AgentChange(
          id: _newId(),
          connectionId: phoneConnectionId,
          connectionName: phoneName,
          tool: undoTool,
          requestKey: 'phone:undo:$historyId',
          summary: 'Undid: ${done.summary}',
          entryIds: undo.entryIds,
          before: done.before,
          after: done.after,
          createdAt: now,
          undoOf: historyId,
        ),
      );
    }, source: EntrySource(sourceKind, '$phoneConnectionId:undo:$historyId', 1));
    return switch (result) {
      Saved() || AlreadySaved() => null,
      Refused(:final message) => message,
      Failed() => 'Orbit could not complete this change.',
    };
  }

  /// Drops every preview (data replaced, access switched off or connection revoked).
  void clearPreviews() => _previews.clear();

  static const _noWrite = 'This connection may not change Orbit data.';

  static void _need(AgentConnection c, [AgentScope scope = AgentScope.write]) {
    if (c.revokedAt != null || !c.may) throw const AgentRefusal(_noWrite);
    if (!c.scopes.contains(scope)) throw const AgentRefusal(noTrash);
  }

  static void _throwUnlessSaved(AtomicResult r) => switch (r) {
    Saved() || AlreadySaved() => null,
    Refused(:final message) => throw AgentRefusal(message),
    Failed() => throw const AgentRefusal('Orbit could not complete this change.'),
  };

  void _prune() {
    final now = _clock(), generation = runtime.datasetGeneration.value;
    _previews.removeWhere((_, d) => d.expiresAt <= now || d.generation != generation);
  }

  static Future<String> _summary(OrbitDao dao, _Input i) async {
    final snap = await dao.snapshot();
    final account = snap.accounts.where((a) => a.id == i.accountId && !a.deleted).firstOrNull;
    if (account == null) throw const AgentRefusal('Unknown account.');
    if (i.toAccountId case final to?) {
      final target = snap.accounts.where((a) => a.id == to && !a.deleted).firstOrNull;
      if (target == null) throw const AgentRefusal('Unknown account.');
      if (target.currency != account.currency) {
        throw const AgentRefusal('Transfers between currencies are not supported yet.');
      }
      return 'transfer ${money(i.amount, account.currency)}, ${account.name} → ${target.name}, ${i.date}';
    }
    // F2 category invariant (G2 owns any redesign): refuse at preview what the commit would refuse.
    if (categoryIssue(i.type, i.categoryId, snap.categories) case final issue?) throw AgentRefusal(issue);
    final category = snap.categories.where((c) => c.id == i.categoryId).firstOrNull;
    return '${i.type} ${money(i.amount, account.currency)}'
        '${category == null ? '' : ', ${category.name}'}, ${account.name}, ${i.date}';
  }
}

extension on AgentConnection {
  bool get may => scopes.contains(AgentScope.write);
}

/// Write budget for [AgentEntryWrites.commit]: [reserve] takes one slot (false = over the limit), [release]
/// gives it back when the commit saved nothing.
abstract interface class AgentWriteAdmission {
  bool reserve();
  void release();
}

class _Draft {
  _Draft(this.connectionId, this.change, this.generation, this.expiresAt, this.summary);
  final String connectionId;
  final _Change change;
  final int generation, expiresAt;
  final String summary;

  /// A commit of this preview is running; a second one is refused until it finishes without saving.
  bool inFlight = false;
}

/// What a preview will do when committed.
sealed class _Change {
  String get tool;
  String get verb;
  List<String> get entryIds;
  Map<String, Object?> toJson();
  AgentScope get scope => AgentScope.write;

  /// What the preview saw; the commit refuses when it changed since (edit, trash).
  _Edited? baseline;
}

class _Input extends _Change {
  _Input(this.type, this.accountId, this.toAccountId, this.amount, this.date, this.categoryId, this.note);
  final String type, accountId;
  final String? toAccountId;
  final int amount;
  final LocalDate date;
  final String? categoryId;
  final String note;

  static const _keys = {'type', 'account_id', 'to_account_id', 'amount', 'date', 'category_id', 'note'};

  @override
  String get tool => AgentEntryWrites.tool;
  @override
  String get verb => 'Added';
  @override
  List<String> get entryIds => const [];

  bool hiddenFrom(AgentConnection c) =>
      c.hiddenAccountIds.contains(accountId) || (toAccountId != null && c.hiddenAccountIds.contains(toAccountId));

  static _Input parse(Map<String, Object?> a) {
    if (a.keys.any((k) => !_keys.contains(k))) throw const AgentRefusal('Unsupported argument.');
    final type = a['type'], account = a['account_id'], amount = a['amount'], date = a['date'];
    final category = a['category_id'], note = a['note'] ?? '', to = a['to_account_id'];
    if (type is! String || !AgentEntryWrites._types.contains(type)) {
      throw const AgentRefusal('type must be expense, income or transfer.');
    }
    if (account is! String || account.isEmpty || account.length > 2000) {
      throw const AgentRefusal('account_id is required.');
    }
    if (type == TxType.transfer) {
      if (to is! String || to.isEmpty || to.length > 2000) {
        throw const AgentRefusal('to_account_id is required for a transfer.');
      }
      if (to == account) throw const AgentRefusal('A transfer needs two different accounts.');
      if (category != null) throw const AgentRefusal('A transfer has no category.');
    } else if (to != null) {
      throw const AgentRefusal('to_account_id is only for transfers.');
    }
    if (amount is! int || amount <= 0 || amount > 9007199254740991) {
      throw const AgentRefusal('amount must be a positive integer in minor units.');
    }
    if (category != null && (category is! String || category.isEmpty || category.length > 2000)) {
      throw const AgentRefusal('category_id must be nonempty text.');
    }
    if (note is! String || note.length > 500) throw const AgentRefusal('note must be text of at most 500 characters.');
    final LocalDate day;
    try {
      if (date is! String || date.length != 10) throw const FormatException();
      day = LocalDate.parse(date);
    } on FormatException {
      throw const AgentRefusal('date must be an ISO date (yyyy-MM-dd).');
    }
    return _Input(type, account, to as String?, amount, day, category as String?, note);
  }

  EntryWriteRequest request(String id, int now) =>
      toAccountId == null ? SingleEntry(_tx(id, now)) : TransferEntry(_tx(id, now), null);

  Tx _tx(String id, int now) => Tx(
    id: id,
    type: type,
    date: date.startOfDayEpochMs,
    accountId: accountId,
    toAccountId: toAccountId,
    amount: amount,
    categoryId: categoryId,
    note: note,
    createdAt: now,
    updatedAt: now,
  );

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'account_id': accountId,
    if (toAccountId != null) 'to_account_id': toAccountId,
    'amount': amount,
    'date': '$date',
    if (categoryId != null) 'category_id': categoryId,
    'note': note,
  };
}

/// The result of checking an edit: the entry as stored, the text for the agent and the history before/after.
class _Edited {
  _Edited(this.updatedAt, this.summary, this.before, this.after);
  final int updatedAt;
  final String summary;
  final Map<String, Object?> before, after;
}

/// Recategorise / retag / edit the note of one existing entry.
class _Edit extends _Change {
  _Edit(this.entryId, this.categoryId, this.tags, this.note);
  final String entryId;
  final String? categoryId;
  final List<String>? tags;
  final String? note;

  static const _keys = {'entry_id', 'category_id', 'tags', 'note'};

  @override
  String get tool => AgentEntryWrites.editTool;
  @override
  String get verb => 'Edited';
  @override
  List<String> get entryIds => [entryId];

  static _Edit parse(Map<String, Object?> a) {
    if (a.keys.any((k) => !_keys.contains(k))) throw const AgentRefusal('Unsupported argument.');
    final id = a['entry_id'], category = a['category_id'], tags = a['tags'], note = a['note'];
    if (id is! String || id.isEmpty || id.length > 2000) throw const AgentRefusal('entry_id is required.');
    if (category == null && tags == null && note == null) {
      throw const AgentRefusal('Give at least one of category_id, tags or note.');
    }
    if (category != null && (category is! String || category.isEmpty || category.length > 2000)) {
      throw const AgentRefusal('category_id must be nonempty text.');
    }
    List<String>? tagIds;
    if (tags != null) {
      if (tags is! List || tags.length > 50 || tags.any((t) => t is! String || t.isEmpty || t.length > 2000)) {
        throw const AgentRefusal('tags must be a list of at most 50 tag ids.');
      }
      tagIds = [
        ...{...tags.cast<String>()},
      ];
      if (tagIds.any((t) => t.contains(',') || reservedSystemTagIds.contains(t))) {
        throw const AgentRefusal('Unknown tag.');
      }
    }
    if (note != null && (note is! String || note.length > 500)) {
      throw const AgentRefusal('note must be text of at most 500 characters.');
    }
    return _Edit(id, category as String?, tagIds, note as String?);
  }

  /// Checks the edit against the stored entry and writes it through `w.edit` (store checks, other features'
  /// guards). [expected] (commit) refuses when the entry changed since the preview; [admit] runs right before the
  /// write. Throws [AgentRefusal]; the caller turns it into a block refusal.
  Future<_Edited> apply(
    LedgerWriter w,
    LedgerStore store,
    AgentConnection current, {
    required int now,
    void Function()? admit,
    _Edited? expected,
  }) async {
    final dao = OrbitDao(w.db);
    final stored = (await dao.txsByIds([entryId])).firstOrNull;
    if (stored == null ||
        current.hiddenAccountIds.contains(stored.accountId) ||
        (stored.toAccountId != null && current.hiddenAccountIds.contains(stored.toAccountId))) {
      throw const AgentRefusal(AgentEntryWrites.unknownEntry);
    }
    if (expected != null && expected.updatedAt != stored.updatedAt) {
      throw const AgentRefusal(LedgerStore.changedMessage);
    }
    if (note != null && current.hideNotes) {
      throw const AgentRefusal('This connection cannot see notes, so it cannot change them.');
    }
    // Entries another feature owns refuse to be trashed; treat them as not editable by agents at all.
    if (await store.guards.trashIssue([entryId]) != null) throw const AgentRefusal(AgentEntryWrites.linkedMessage);
    if (categoryId != null && stored.type == TxType.transfer) throw const AgentRefusal('A transfer has no category.');
    final kept = stored.tags.split(',').where(reservedSystemTagIds.contains);
    final updated = stored.copyWith(
      categoryId: categoryId ?? stored.categoryId,
      tags: tags == null ? stored.tags : [...kept, ...tags!].join(','),
      note: note ?? stored.note,
    );
    final snap = await dao.snapshot();
    String category(String? id) => snap.categories.where((c) => c.id == id).firstOrNull?.name ?? 'none';
    String tagNames(String raw) {
      final ids = raw.split(',').where((t) => t.isNotEmpty && !reservedSystemTagIds.contains(t));
      final names = [for (final id in ids) snap.tags.where((t) => t.id == id).firstOrNull?.name ?? id];
      return names.isEmpty ? 'none' : names.join(', ');
    }

    final account = snap.accounts.where((a) => a.id == stored.accountId).firstOrNull;
    final changes = [
      if (categoryId != null) 'category ${category(stored.categoryId)} → ${category(categoryId)}',
      if (tags != null) 'tags ${tagNames(stored.tags)} → ${tagNames(updated.tags)}',
      if (note != null) 'note changed',
    ];
    final summary =
        '${stored.type} ${money(stored.amount, account?.currency ?? '')}, ${account?.name ?? ''}, '
        '${LocalDate.fromEpochMs(stored.date)}: ${changes.join('; ')}';
    Map<String, Object?> fields(Tx t) => {
      if (categoryId != null) 'category_id': t.categoryId,
      if (tags != null) 'tags': t.tags,
      if (note != null) 'note': t.note,
    };
    admit?.call();
    await w.edit([updated], expectedUpdatedAt: {entryId: stored.updatedAt});
    return _Edited(
      stored.updatedAt,
      summary,
      {'entry_id': entryId, ...fields(stored)},
      {'entry_id': entryId, ...fields(updated)},
    );
  }

  @override
  Map<String, Object?> toJson() => {
    'entry_id': entryId,
    if (categoryId != null) 'category_id': categoryId,
    if (tags != null) 'tags': tags,
    if (note != null) 'note': note,
  };
}

/// Hidden or missing entries are "unknown"; entries another feature owns are refused.
/// [current] null = the owner on the phone: no hidden-account limit.
Future<List<Tx>> _ownEntries(LedgerWriter w, LedgerStore store, AgentConnection? current, List<String> ids) async {
  final found = {for (final t in await OrbitDao(w.db).txsByIds(ids)) t.id: t};
  final list = [for (final id in ids) found[id]];
  if (list.any(
    (t) =>
        t == null ||
        current != null &&
            (current.hiddenAccountIds.contains(t.accountId) ||
                (t.toAccountId != null && current.hiddenAccountIds.contains(t.toAccountId))),
  )) {
    throw const AgentRefusal(AgentEntryWrites.unknownEntry);
  }
  if (await store.guards.trashIssue(ids) != null) throw const AgentRefusal(AgentEntryWrites.linkedMessage);
  return list.cast<Tx>();
}

String _line(Tx t, OrbitData snap) {
  final account = snap.accounts.where((a) => a.id == t.accountId).firstOrNull;
  return '${t.type} ${money(t.amount, account?.currency ?? '')}, ${account?.name ?? ''}, '
      '${LocalDate.fromEpochMs(t.date)}';
}

/// Move up to [AgentEntryWrites.maxTrash] entries to Trash (restorable).
class _Trash extends _Change {
  _Trash(this.entryIds);
  @override
  final List<String> entryIds;

  @override
  String get tool => AgentEntryWrites.trashTool;
  @override
  String get verb => 'Moved to Trash:';
  @override
  AgentScope get scope => AgentScope.trash;

  static _Trash parse(Map<String, Object?> a) {
    if (a.keys.any((k) => k != 'entry_ids')) throw const AgentRefusal('Unsupported argument.');
    final ids = a['entry_ids'];
    if (ids is! List ||
        ids.isEmpty ||
        ids.length > AgentEntryWrites.maxTrash ||
        ids.any((i) => i is! String || i.isEmpty || i.length > 2000)) {
      throw const AgentRefusal('entry_ids must be a list of 1–100 entry ids.');
    }
    return _Trash([
      ...{...ids.cast<String>()},
    ]);
  }

  Future<_Edited> apply(
    LedgerWriter w,
    LedgerStore store,
    AgentConnection current, {
    void Function()? admit,
    _Edited? expected,
  }) async {
    final list = await _ownEntries(w, store, current, entryIds);
    final stamps = {for (final t in list) t.id: t.updatedAt};
    if (expected != null) {
      final seen = (expected.before['updated_at']! as Map).cast<String, int>();
      if (stamps.entries.any((e) => seen[e.key] != e.value)) throw const AgentRefusal(LedgerStore.changedMessage);
    }
    final snap = await OrbitDao(w.db).snapshot();
    final summary = list.length == 1 ? _line(list.single, snap) : '${list.length} entries';
    admit?.call();
    await w.trash(entryIds);
    return _Edited(
      0,
      summary,
      {'entry_ids': entryIds, 'updated_at': stamps},
      {'entry_ids': entryIds, 'in_trash': true},
    );
  }

  @override
  Map<String, Object?> toJson() => {'entry_ids': entryIds};
}

/// Undo one of this connection's own changes.
class _Undo extends _Change {
  _Undo(this.historyId);
  final String historyId;

  /// The change being undone, read inside the block.
  AgentChange? target;

  @override
  String get tool => AgentEntryWrites.undoTool;
  @override
  String get verb => 'Undid:';
  @override
  AgentScope get scope => AgentScope.trash;
  @override
  List<String> get entryIds => target?.entryIds ?? const [];

  static _Undo parse(Map<String, Object?> a) {
    if (a.keys.any((k) => k != 'history_id')) throw const AgentRefusal('Unsupported argument.');
    final id = a['history_id'];
    if (id is! String || id.isEmpty || id.length > 2000) throw const AgentRefusal('history_id is required.');
    return _Undo(id);
  }

  /// [current] null = the owner on the phone, who may undo any agent's change.
  Future<_Edited> apply(
    LedgerWriter w,
    LedgerStore store,
    AgentConnection? current, {
    void Function()? admit,
    int? now,
  }) async {
    final history = AgentHistoryStore(w.db);
    final change = await history.byId(historyId);
    if (change == null || (current != null && change.connectionId != current.id)) {
      throw const AgentRefusal('Unknown change.');
    }
    if (change.undoOf != null) throw const AgentRefusal('An undo cannot be undone.');
    if (change.undone) throw const AgentRefusal('This change was already undone.');
    target = change;
    final dao = OrbitDao(w.db);
    if (change.tool != AgentEntryWrites.trashTool &&
        change.tool != AgentEntryWrites.budgetTool &&
        (await dao.txsByIds(change.entryIds)).length != change.entryIds.length) {
      throw const AgentRefusal(AgentEntryWrites.changedSince); // deleted or in Trash meanwhile
    }
    switch (change.tool) {
      case AgentEntryWrites.tool:
        // Added entries go to Trash, but only while they are exactly as the agent saved them.
        final list = await _ownEntries(w, store, current, change.entryIds);
        final added = (change.after! as Map).cast<String, Object?>();
        if (list.length != 1 || !_sameAsAdded(list.single, added)) {
          throw const AgentRefusal(AgentEntryWrites.changedSince);
        }
        admit?.call();
        await w.trash(change.entryIds);
      case AgentEntryWrites.editTool:
        final list = await _ownEntries(w, store, current, change.entryIds);
        final before = (change.before! as Map).cast<String, Object?>(),
            after = (change.after! as Map).cast<String, Object?>();
        final t = list.single;
        if (!_fieldsMatch(t, after)) throw const AgentRefusal(AgentEntryWrites.changedSince);
        admit?.call();
        await w.edit(
          [
            t.copyWith(
              categoryId: before.containsKey('category_id') ? before['category_id'] as String? : t.categoryId,
              tags: before.containsKey('tags') ? before['tags']! as String : t.tags,
              note: before.containsKey('note') ? before['note']! as String : t.note,
            ),
          ],
          expectedUpdatedAt: {t.id: t.updatedAt},
        );
      case AgentEntryWrites.trashTool:
        final inBin = await dao.trashIdsAmong(change.entryIds);
        if (inBin.length != change.entryIds.length) throw const AgentRefusal(AgentEntryWrites.changedSince);
        final trashed = [
          for (final row in await dao.allTrash())
            if (inBin.contains(row.id)) Backup.txFrom(jsonDecode(row.json) as Map<String, dynamic>),
        ];
        if (current != null &&
            trashed.any(
              (t) =>
                  current.hiddenAccountIds.contains(t.accountId) ||
                  (t.toAccountId != null && current.hiddenAccountIds.contains(t.toAccountId)),
            )) {
          throw const AgentRefusal(AgentEntryWrites.unknownEntry);
        }
        admit?.call();
        await w.restore(change.entryIds);
      case AgentEntryWrites.budgetTool:
        final before = (change.before! as Map).cast<String, Object?>(),
            after = (change.after! as Map).cast<String, Object?>();
        final stored = (await dao.snapshot()).budgets.where((b) => b.id == before['budget_id']).firstOrNull;
        if (stored == null || stored.amount != after['amount'] || stored.periods != after['periods']) {
          throw const AgentRefusal(AgentEntryWrites.changedSince);
        }
        admit?.call();
        await w.saveBudget(stored.copyWith(amount: before['amount']! as int, periods: before['periods']! as String));
      default:
        throw const AgentRefusal('This change cannot be undone here.');
    }
    if (now != null && !await history.markUndone(change.id, now)) {
      throw const AgentRefusal('This change was already undone.');
    }
    return _Edited(
      0,
      change.summary,
      {'history_id': change.id, ...?_map(change.after)},
      {'history_id': change.id, ...?_map(change.before)},
    );
  }

  static Map<String, Object?>? _map(Object? v) => v is Map ? v.cast<String, Object?>() : null;

  static bool _sameAsAdded(Tx t, Map<String, Object?> a) =>
      t.type == a['type'] &&
      t.accountId == a['account_id'] &&
      t.toAccountId == a['to_account_id'] &&
      t.amount == a['amount'] &&
      '${LocalDate.fromEpochMs(t.date)}' == a['date'] &&
      t.categoryId == a['category_id'] &&
      t.note == a['note'];

  static bool _fieldsMatch(Tx t, Map<String, Object?> a) =>
      (!a.containsKey('category_id') || t.categoryId == a['category_id']) &&
      (!a.containsKey('tags') || t.tags == a['tags']) &&
      (!a.containsKey('note') || t.note == a['note']);

  @override
  Map<String, Object?> toJson() => {'history_id': historyId};
}

/// Change the amount of one existing monthly budget (the month given, or the default from next month on).
class _BudgetAmount extends _Change {
  _BudgetAmount(this.categoryId, this.amount, this.month);
  final String? categoryId;
  final int amount;
  final YearMonth? month;

  @override
  String get tool => AgentEntryWrites.budgetTool;
  @override
  String get verb => 'Set budget:';
  @override
  List<String> get entryIds => const [];

  static const _keys = {'category_id', 'amount', 'month'};

  static _BudgetAmount parse(Map<String, Object?> a) {
    if (a.keys.any((k) => !_keys.contains(k))) throw const AgentRefusal('Unsupported argument.');
    final category = a['category_id'], amount = a['amount'], month = a['month'];
    if (category != null && (category is! String || category.isEmpty || category.length > 2000)) {
      throw const AgentRefusal('category_id must be nonempty text.');
    }
    if (amount is! int || amount <= 0 || amount > 9007199254740991) {
      throw const AgentRefusal('amount must be a positive integer in minor units.');
    }
    YearMonth? ym;
    if (month != null) {
      try {
        if (month is! String) throw const FormatException();
        ym = YearMonth.parse(month);
      } on FormatException {
        throw const AgentRefusal('month must be yyyy-MM.');
      } on ArgumentError {
        throw const AgentRefusal('month must be yyyy-MM.');
      }
    }
    return _BudgetAmount(category as String?, amount, ym);
  }

  Future<_Edited> apply(
    LedgerWriter w,
    LedgerStore store, {
    required int now,
    void Function()? admit,
    _Edited? expected,
  }) async {
    final snap = await OrbitDao(w.db).snapshot();
    final budget = snap.budgets.where((b) => b.categoryId == categoryId).firstOrNull;
    if (budget == null) throw const AgentRefusal(AgentEntryWrites.unknownBudget);
    if (expected != null &&
        (expected.before['amount'] != budget.amount || expected.before['periods'] != budget.periods)) {
      throw const AgentRefusal(LedgerStore.changedMessage);
    }
    final plan = (await BudgetStore.load(w.db)).plans[budget.id];
    if (plan != null && plan.kind == BudgetPeriodKind.weekly) {
      throw const AgentRefusal('Weekly budgets can only be changed in Orbit on the phone.');
    }
    final thisMonth = monthOf(LocalDate.fromEpochMs(now), store.runtime.settings.value);
    final updated = month == null
        ? budget.withDefaultAmount(amount, thisMonth)
        : budget.withMonthAmount(month!, amount);
    final name = categoryId == null
        ? 'All'
        : snap.categories.where((c) => c.id == categoryId).firstOrNull?.name ?? categoryId!;
    final currency = snap.currencies.where((c) => c.main).firstOrNull?.code ?? '';
    final old = month == null ? budget.defaultAmount : budget.amountFor(month!);
    final when = month == null ? 'from ${thisMonth.plusMonths(1)} on' : 'for $month';
    final summary = '$name ${money(old, currency)} → ${money(amount, currency)} $when';
    Map<String, Object?> row(Budget b) => {'budget_id': b.id, 'amount': b.amount, 'periods': b.periods};
    admit?.call();
    await w.saveBudget(updated);
    return _Edited(0, summary, row(budget), row(updated));
  }

  @override
  Map<String, Object?> toJson() => {
    if (categoryId != null) 'category_id': categoryId,
    'amount': amount,
    if (month != null) 'month': '$month',
  };
}
