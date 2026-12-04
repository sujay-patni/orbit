import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart' show reservedSystemTagIds;
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Read-only ledger tools. The provider must return one coherent, ready snapshot under Orbit's restore
/// read boundary; startup/restore failures must throw AgentRefusal. Runtime wiring is a separate slice.
/// Each call reloads the snapshot. Offset pages describe current data, not a frozen cross-call snapshot.
class LedgerReadTools {
  LedgerReadTools(this.snapshot, {LocalDate Function()? today}) : today = today ?? LocalDate.today;
  final Future<OrbitData> Function() snapshot;
  final LocalDate Function() today;
  static const maxPage = 200;

  List<McpTool> get tools => [
    McpTool(
      name: 'orbit_list_accounts',
      title: 'Accounts and balances',
      description:
          'List permitted accounts with Orbit balances through as_of (ISO date, local timezone). '
          'Amounts are integer minor units in each account currency. Currencies are never combined. '
          'Hidden-by-connection accounts are omitted; notes follow the connection privacy setting. '
          'Pages use limit (1–200) and offset (default 0) over current data.',
      inputSchema: _schema({
        'as_of': {'type': 'string', 'format': 'date'},
        ..._paging,
      }),
      handler: _accounts,
    ),
    McpTool(
      name: 'orbit_list_transactions',
      title: 'Recorded ledger entries',
      description:
          'List permitted ledger entries newest first, then ID descending. Amounts are integer minor '
          'units. from_epoch_ms is inclusive; to_epoch_ms is exclusive. Optional account_id, category_id, '
          'and text filters. Transfers involving any excluded account are omitted entirely. Text searches '
          'notes/descriptions and is unavailable when those fields are hidden. This is recorded ledger data, '
          'not personal spending or investment profit. Pages use current data and may shift after an edit.',
      inputSchema: _schema({
        ..._paging,
        'from_epoch_ms': {'type': 'integer'},
        'to_epoch_ms': {'type': 'integer'},
        'account_id': {'type': 'string'},
        'category_id': {'type': 'string'},
        'text': {'type': 'string'},
      }),
      handler: _transactions,
    ),
    McpTool(
      name: 'orbit_list_categories',
      title: 'Categories',
      description: 'List recorded category IDs, names, types and parent IDs. Includes archived categories. Pages use current data.',
      inputSchema: _schema(_paging),
      handler: _categories,
    ),
    McpTool(
      name: 'orbit_list_tags',
      title: 'Tags',
      description: 'List recorded tag IDs and names. Reserved system tags are omitted. Pages use current data.',
      inputSchema: _schema(_paging),
      handler: _tags,
    ),
    McpTool(
      name: 'orbit_list_recurring',
      title: 'Recurring entries',
      description:
          'List permitted recurring templates, including inactive ones. Dates are local epoch days, '
          'not epoch milliseconds. Notes and descriptions follow connection privacy. Templates involving '
          'an excluded account are omitted. Currency is the template currency when set, else the account currency. '
          'This tool never generates entries. Pages use current data.',
      inputSchema: _schema(_paging),
      handler: _recurring,
    ),
  ];

  static const _paging = {
    'limit': {'type': 'integer', 'minimum': 1, 'maximum': maxPage},
    'offset': {'type': 'integer', 'minimum': 0},
  };
  static Map<String, Object?> _schema(Map<String, Object?> properties) => {
    'type': 'object',
    'properties': properties,
    'additionalProperties': false,
  };

  Future<Object?> _accounts(Map<String, Object?> args, AgentCaller caller) async {
    _keys(args, {'as_of', 'limit', 'offset'});
    final (limit, offset) = _page(args);
    final rawDate = _string(args, 'as_of');
    final LocalDate date;
    try {
      date = rawDate == null ? today() : LocalDate.parse(rawDate);
    } on FormatException {
      throw const AgentRefusal('as_of must be a valid ISO date (YYYY-MM-DD).');
    }
    final data = await snapshot();
    final balances = balanceSnapshot(data.txs, data.accounts, date, LedgerReadiness.ready);
    if (balances is! SnapshotReady) {
      throw const AgentRefusal('Account balances are unavailable. Review ledger data in Orbit.');
    }
    final accounts = data.accounts.where((a) => !a.deleted && _mayReadAccount(caller, a)).toList()
      ..sort((a, b) {
        final n = a.sortOrder.compareTo(b.sortOrder);
        return n != 0 ? n : a.id.compareTo(b.id);
      });
    final page = accounts.skip(offset).take(limit).toList();
    return {
      'asOf': '$date',
      'coverage': caller.hiddenAccountIds.isEmpty && caller.allowedAccountIds == null
          ? 'all permitted accounts'
          : 'restricted accounts',
      'accounts': [
        for (final a in page)
          {
            'id': a.id,
            'name': a.name,
            'currency': a.currency,
            'balanceMinor': balances.snapshot.balancesByAccount[a.id],
            'note': caller.hideNotes ? '' : a.note ?? '',
          },
      ],
      'nextOffset': offset + page.length < accounts.length ? offset + page.length : null,
    };
  }

  Future<Object?> _transactions(Map<String, Object?> args, AgentCaller caller) async {
    _keys(args, {'limit', 'offset', 'from_epoch_ms', 'to_epoch_ms', 'account_id', 'category_id', 'text'});
    final (limit, offset) = _page(args);
    final from = _integer(args, 'from_epoch_ms'), to = _integer(args, 'to_epoch_ms');
    if (from != null && to != null && from >= to) throw const AgentRefusal('The end must be after the start.');
    final account = _string(args, 'account_id'), category = _string(args, 'category_id'), text = _string(args, 'text');
    if (text != null && caller.hideNotes) {
      throw const AgentRefusal('Text search is unavailable while notes and descriptions are hidden.');
    }
    final data = await snapshot();
    final known = {for (final a in data.accounts) a.id: a};
    bool visible(String? id) => _mayReadAccount(caller, known[id]);
    final matching =
        data.txs
            .where(
              (t) =>
                  visible(t.accountId) &&
                  (t.toAccountId == null || visible(t.toAccountId)) &&
                  (t.type != TxType.transfer || t.toAccountId != null) &&
                  (from == null || t.date >= from) &&
                  (to == null || t.date < to) &&
                  (account == null || t.accountId == account || t.toAccountId == account) &&
                  (category == null || t.categoryId == category) &&
                  (text == null ||
                      t.note.toLowerCase().contains(text.toLowerCase()) ||
                      t.description.toLowerCase().contains(text.toLowerCase())),
            )
            .toList()
          ..sort((a, b) {
            final n = b.date.compareTo(a.date);
            return n != 0 ? n : b.id.compareTo(a.id);
          });
    final page = matching.skip(offset).take(limit).toList();
    return {
      'transactions': [
        for (final t in page)
          {
            'id': t.id,
            'type': t.type,
            'dateEpochMs': t.date,
            'accountId': t.accountId,
            'currency': known[t.accountId]!.currency,
            'amountMinor': t.amount,
            'toAccountId': t.toAccountId,
            'toCurrency': known[t.toAccountId]?.currency,
            'toAmountMinor': t.toAmount,
            'categoryId': t.categoryId,
            'tags': t.tags,
            'note': caller.hideNotes ? '' : t.note,
            'description': caller.hideNotes ? '' : t.description,
            'updatedAt': t.updatedAt,
          },
      ],
      'nextOffset': offset + page.length < matching.length ? offset + page.length : null,
    };
  }

  Future<Object?> _categories(Map<String, Object?> args, AgentCaller caller) async {
    _keys(args, {'limit', 'offset'});
    final page = _page(args);
    final data = await snapshot();
    final rows = data.categories.toList()..sort((a, b) => a.id.compareTo(b.id));
    return _rows('categories', [
      for (final c in rows)
        {'id': c.id, 'name': c.name, 'type': c.type, 'parentId': c.parentId, 'archived': c.archived},
    ], page);
  }

  Future<Object?> _tags(Map<String, Object?> args, AgentCaller caller) async {
    _keys(args, {'limit', 'offset'});
    final page = _page(args);
    final data = await snapshot();
    final rows = data.tags.where((t) => !reservedSystemTagIds.contains(t.id)).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return _rows('tags', [
      for (final t in rows) {'id': t.id, 'name': t.name},
    ], page);
  }

  Future<Object?> _recurring(Map<String, Object?> args, AgentCaller caller) async {
    _keys(args, {'limit', 'offset'});
    final page = _page(args);
    final data = await snapshot();
    final accounts = {for (final a in data.accounts) a.id: a};
    bool visible(String? id) => _mayReadAccount(caller, accounts[id]);
    final rows =
        data.recurring
            .where(
              (r) =>
                  visible(r.accountId) &&
                  (r.toAccountId == null || visible(r.toAccountId)) &&
                  (r.type != TxType.transfer || r.toAccountId != null),
            )
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    return _rows('recurring', [
      for (final r in rows)
        {
          'id': r.id,
          'type': r.type,
          'accountId': r.accountId,
          'toAccountId': r.toAccountId,
          'amountMinor': r.amount,
          'currency': r.currency ?? accounts[r.accountId]!.currency,
          'categoryId': r.categoryId,
          'frequency': r.frequency,
          'nextEpochDay': r.nextDate,
          'endEpochDay': r.endDate,
          'active': r.active,
          'note': caller.hideNotes ? '' : r.note,
          'description': caller.hideNotes ? '' : r.description,
          'tags': r.tags,
        },
    ], page);
  }

  static Map<String, Object?> _rows(String key, List<Map<String, Object?>> rows, (int, int) page) {
    final (limit, offset) = page;
    final selected = rows.skip(offset).take(limit).toList();
    return {key: selected, 'nextOffset': offset + selected.length < rows.length ? offset + selected.length : null};
  }

  static bool _mayReadAccount(AgentCaller caller, Account? account) {
    if (account == null || caller.hiddenAccountIds.contains(account.id)) return false;
    final selected = caller.allowedAccountIds;
    return selected == null || (!account.hidden && !account.deleted && selected.contains(account.id));
  }

  static void _keys(Map<String, Object?> args, Set<String> allowed) {
    if (args.keys.any((k) => !allowed.contains(k))) throw const AgentRefusal('Unsupported argument.');
  }

  static int? _integer(Map<String, Object?> args, String key) {
    if (!args.containsKey(key)) return null;
    final value = args[key];
    if (value is! int || value.abs() > 9007199254740991) throw AgentRefusal('$key must be a safe integer.');
    return value;
  }

  static String? _string(Map<String, Object?> args, String key) {
    if (!args.containsKey(key)) return null;
    final value = args[key];
    if (value is! String || value.isEmpty || value.length > 2000) {
      throw AgentRefusal('$key must be nonempty text (at most 2000 characters).');
    }
    return value;
  }

  static (int, int) _page(Map<String, Object?> args) {
    final limit = _integer(args, 'limit') ?? 50, offset = _integer(args, 'offset') ?? 0;
    if (limit < 1 || limit > maxPage || offset < 0) {
      throw const AgentRefusal('Use limit 1–200 and a nonnegative offset.');
    }
    return (limit, offset);
  }
}
