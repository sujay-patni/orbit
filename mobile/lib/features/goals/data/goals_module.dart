import 'dart:convert';

import 'package:orbit/core/database/orbit_database.dart' hide GoalOptions, Recurring, RestoreReceipt;
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Goals as one portable module holding all five tables, including historical cycles.
class GoalsModule implements RestoreModuleRegistration {
  GoalsModule(this.db);
  final OrbitDatabase db;
  static const moduleName = 'goals';

  @override
  String get name => moduleName;

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final goals = [
      for (final r in await db.select(db.goals).get())
        Goal(
          id: r.id,
          name: r.name,
          kind: r.kind,
          currency: r.currency,
          targetMinor: r.targetMinor,
          dueDate: r.dueDate,
          nextContributionDate: r.nextContributionDate,
          archived: r.archived != 0,
          cycle: r.cycle,
          revision: r.revision,
          createdAt: r.createdAt,
          updatedAt: r.updatedAt,
        ),
    ];
    final allocations = [
      for (final r in await db.select(db.goalAllocations).get())
        GoalAllocation(
          goalId: r.goalId,
          accountId: r.accountId,
          amountMinor: r.amountMinor,
        ),
    ];
    final events = [
      for (final r in await db.select(db.goalEvents).get())
        GoalEvent(
          id: r.id,
          goalId: r.goalId,
          accountId: r.accountId,
          cycle: r.cycle,
          kind: r.kind,
          deltaMinor: r.deltaMinor,
          timestamp: r.timestamp,
          snapshotJson: r.snapshotJson,
        ),
    ];
    final links = [
      for (final r in await db.select(db.goalLinks).get()) linkFromRow(r),
    ];
    final options = {
      for (final r in await db.select(db.goalOptions).get()) r.goalId: optionsFrom(parseObject(r.json)),
    };
    final s = snapshot(
      goals,
      allocations,
      events,
      links: links,
      options: options,
    );
    if (s.findings.isNotEmpty) {
      throw StateError('Goal records need integrity review before backup.');
    }
    return s;
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    final d = decode(rows);
    await db.delete(db.goalLinks).go();
    await db.delete(db.goalOptions).go();
    await db.delete(db.goalAllocations).go();
    await db.delete(db.goalEvents).go();
    await db.delete(db.goals).go();
    await db.batch((b) {
      b.insertAll(db.goals, [
        for (final g in d.goals)
          GoalRow(
            id: g.id,
            name: g.name,
            kind: g.kind,
            currency: g.currency,
            targetMinor: g.targetMinor,
            dueDate: g.dueDate,
            nextContributionDate: g.nextContributionDate,
            archived: g.archived ? 1 : 0,
            cycle: g.cycle,
            revision: g.revision,
            createdAt: g.createdAt,
            updatedAt: g.updatedAt,
          ),
      ]);
      b.insertAll(db.goalAllocations, [
        for (final a in d.allocations)
          GoalAllocationRow(
            goalId: a.goalId,
            accountId: a.accountId,
            amountMinor: a.amountMinor,
          ),
      ]);
      b.insertAll(db.goalEvents, [
        for (final e in d.events)
          GoalEventRow(
            id: e.id,
            goalId: e.goalId,
            accountId: e.accountId,
            cycle: e.cycle,
            kind: e.kind,
            deltaMinor: e.deltaMinor,
            timestamp: e.timestamp,
            snapshotJson: e.snapshotJson,
          ),
      ]);
      b.insertAll(db.goalLinks, [for (final l in d.links) linkRow(l)]);
      b.insertAll(db.goalOptions, [
        for (final MapEntry(key: goalId, value: o) in d.options.entries)
          GoalOptionsRow(goalId: goalId, json: jsonEncode(optionsJson(o))),
      ]);
    });
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    moduleName: [
      for (final v in (await capture()).rows.values) jsonDecode(v) as Map<String, dynamic>,
    ],
  };

  // ---- Codec ----

  static Never _fail(String m) => throw FormatException(m);
  static Object? _get(Map<String, dynamic> o, String key) =>
      o.containsKey(key) ? o[key] : _fail('JSONObject["$key"] not found.');
  static String _string(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    return v is String ? v : _fail('Invalid $key');
  }

  static int _number(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    return v is int ? v : _fail('Invalid integer $key');
  }

  static int _int32(Map<String, dynamic> o, String key) {
    final v = _number(o, key);
    return v >= -0x80000000 && v <= 0x7fffffff ? v : _fail('integer overflow');
  }

  static String? _optionalString(Map<String, dynamic> o, String key) {
    if (!o.containsKey(key)) _fail('Missing $key');
    return o[key] == null ? null : _string(o, key);
  }

  static Map<String, dynamic> _parse(String raw) {
    final v = jsonDecode(raw);
    return v is Map<String, dynamic> ? v : _fail('A JSONObject text must begin with {');
  }

  static Map<String, dynamic> parseObject(String raw) => _parse(raw);

  // ---- 0.5 (F6): format number, links and options ----

  /// Format of the module's rows. 1 = Orbit 0.4.x (no format row). 2 = 0.5: links, options, new goal kinds
  /// and history kinds. The format row is written only when 0.5 data is present, so a backup without it is
  /// byte-for-byte what 0.4.2 writes and still restores on 0.4.2 (R1 ruling 8).
  static const format = 2;
  static const _formatKey = 'f:format';

  static const _v1Kinds = {
    'create',
    'edit',
    'reserve',
    'release',
    'archive',
    'reopen',
    'renew',
  };
  static const historyKinds = {
    ..._v1Kinds,
    'link',
    'use',
    'hold',
    'holdRelease',
    'refund',
    'rereserve',
    'unlink',
    'carry',
    'complete',
  };

  static Map<String, Object?> linkJson(GoalLink l) => {
    'type': 'link',
    'id': l.id,
    'goalId': l.goalId,
    'cycle': l.cycle,
    'txId': l.txId,
    'amountMinor': l.amountMinor,
    'role': l.role,
    'sources': {
      for (final k in (l.sources.keys.toList()..sort())) k: l.sources[k],
    },
    'holdAccountId': l.holdAccountId,
    'holdMinor': l.holdMinor,
    'rereservedMinor': l.rereservedMinor,
    'createdAt': l.createdAt,
    'updatedAt': l.updatedAt,
    'revision': l.revision,
  };

  static Map<String, int> _sources(Object? v) {
    if (v is! Map<String, dynamic>) _fail('Invalid sources');
    return {
      for (final e in v.entries) e.key: e.value is int ? e.value as int : _fail('Invalid integer sources'),
    };
  }

  static GoalLink linkFrom(Map<String, dynamic> o) {
    if (_string(o, 'type') != 'link') _fail('Failed requirement.');
    return GoalLink(
      id: _string(o, 'id'),
      goalId: _string(o, 'goalId'),
      cycle: _int32(o, 'cycle'),
      txId: _string(o, 'txId'),
      amountMinor: _number(o, 'amountMinor'),
      role: _string(o, 'role'),
      sources: _sources(_get(o, 'sources')),
      holdAccountId: _optionalString(o, 'holdAccountId'),
      holdMinor: _number(o, 'holdMinor'),
      rereservedMinor: _number(o, 'rereservedMinor'),
      createdAt: _number(o, 'createdAt'),
      updatedAt: _number(o, 'updatedAt'),
      revision: _number(o, 'revision'),
    );
  }

  static GoalLink linkFromRow(GoalLinkRow r) => GoalLink(
    id: r.id,
    goalId: r.goalId,
    cycle: r.cycle,
    txId: r.txId,
    amountMinor: r.amountMinor,
    role: r.role,
    sources: _sources(_parse(r.sourcesJson)),
    holdAccountId: r.holdAccountId,
    holdMinor: r.holdMinor,
    rereservedMinor: r.rereservedMinor,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
    revision: r.revision,
  );

  static GoalLinkRow linkRow(GoalLink l) => GoalLinkRow(
    id: l.id,
    goalId: l.goalId,
    cycle: l.cycle,
    txId: l.txId,
    amountMinor: l.amountMinor,
    role: l.role,
    sourcesJson: jsonEncode(linkJson(l)['sources']),
    holdAccountId: l.holdAccountId,
    holdMinor: l.holdMinor,
    rereservedMinor: l.rereservedMinor,
    createdAt: l.createdAt,
    updatedAt: l.updatedAt,
    revision: l.revision,
  );

  static Map<String, Object?> optionsJson(GoalOptions o) => {
    'note': o.note,
    'categoryIds': o.categoryIds,
    'tagIds': o.tagIds,
    'from': o.from,
    'to': o.to,
    'refillBy': o.refillBy,
  };

  static List<String> _strings(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    if (v is! List || v.any((x) => x is! String)) _fail('Invalid $key');
    return List<String>.unmodifiable(v.cast<String>());
  }

  static GoalOptions optionsFrom(Map<String, dynamic> o) {
    final options = GoalOptions(
      note: _string(o, 'note'),
      categoryIds: _strings(o, 'categoryIds'),
      tagIds: _strings(o, 'tagIds'),
      from: _optionalString(o, 'from'),
      to: _optionalString(o, 'to'),
      refillBy: _optionalString(o, 'refillBy'),
    );
    validateOptions(options);
    return options;
  }

  static void validateOptions(GoalOptions o) {
    require(o.note.length <= 500, 'Use a note of at most 500 characters.');
    require(
      o.categoryIds.every((x) => !isBlank(x)) && o.tagIds.every((x) => !isBlank(x)),
      'Invalid suggestion filter.',
    );
    final from = o.from == null ? null : LocalDate.parse(o.from!);
    final to = o.to == null ? null : LocalDate.parse(o.to!);
    if (o.refillBy != null) LocalDate.parse(o.refillBy!);
    require(
      from == null || to == null || !to.isBefore(from),
      'The suggestion window ends before it starts.',
    );
  }

  static Map<String, Object?> goalJson(Goal g) => {
    'type': 'goal',
    'id': g.id,
    'name': g.name,
    'kind': g.kind,
    'currency': g.currency,
    'targetMinor': g.targetMinor,
    'dueDate': g.dueDate,
    'nextContributionDate': g.nextContributionDate,
    'archived': g.archived,
    'cycle': g.cycle,
    'revision': g.revision,
    'createdAt': g.createdAt,
    'updatedAt': g.updatedAt,
  };

  static Goal goalFrom(Map<String, dynamic> o) {
    if (_string(o, 'type') != 'goal') _fail('Failed requirement.');
    final archived = _get(o, 'archived');
    final g = Goal(
      id: _string(o, 'id'),
      name: _string(o, 'name'),
      kind: _string(o, 'kind'),
      currency: _string(o, 'currency'),
      targetMinor: _number(o, 'targetMinor'),
      dueDate: _optionalString(o, 'dueDate'),
      nextContributionDate: _string(o, 'nextContributionDate'),
      archived: archived is bool ? archived : _fail('Invalid archive state'),
      cycle: _int32(o, 'cycle'),
      revision: _number(o, 'revision'),
      createdAt: _number(o, 'createdAt'),
      updatedAt: _number(o, 'updatedAt'),
    );
    GoalEngine.validate(g);
    return g;
  }

  static RestoreModuleSnapshot snapshot(
    List<Goal> goals,
    List<GoalAllocation> allocations,
    List<GoalEvent> events, {
    List<GoalLink> links = const [],
    Map<String, GoalOptions> options = const {},
  }) => fromBackup([
    if (links.isNotEmpty ||
        options.isNotEmpty ||
        goals.any((g) => g.kind != Goal.saving && g.kind != Goal.sinking) ||
        events.any((e) => !_v1Kinds.contains(e.kind)))
      {'type': 'format', 'version': format},
    for (final g in goals) goalJson(g),
    for (final a in allocations)
      {
        'type': 'allocation',
        'goalId': a.goalId,
        'accountId': a.accountId,
        'amountMinor': a.amountMinor,
      },
    for (final e in events)
      {
        'type': 'event',
        'id': e.id,
        'goalId': e.goalId,
        'accountId': e.accountId,
        'cycle': e.cycle,
        'kind': e.kind,
        'deltaMinor': e.deltaMinor,
        'timestamp': e.timestamp,
        'snapshotJson': e.snapshotJson,
      },
    for (final l in links) linkJson(l),
    for (final MapEntry(key: goalId, value: o) in options.entries)
      {'type': 'options', 'goalId': goalId, ...optionsJson(o)},
  ]);

  /// Row key: `g:<id>`, `e:<id>`, or `a:["goalId","accountId"]`; from 0.5 also
  /// `l:<link id>`, `o:<goal id>` and `f:format`.
  static String _key(Map<String, dynamic> o) => switch (_string(o, 'type')) {
    'goal' => 'g:${_string(o, 'id')}',
    'event' => 'e:${_string(o, 'id')}',
    'link' => 'l:${_string(o, 'id')}',
    'options' => 'o:${_string(o, 'goalId')}',
    'format' => _formatKey,
    'allocation' => 'a:${jsonEncode([_string(o, 'goalId'), _string(o, 'accountId')])}',
    _ => _fail('Unknown goals record'),
  };

  /// Same key, compared by meaning: Android's org.json may escape characters (such as '/') that Dart's
  /// encoder leaves alone, and either app may have written the key.
  static bool _sameKey(String expected, String actual) {
    if (expected == actual) return true;
    if (!expected.startsWith('a:') || !actual.startsWith('a:')) return false;
    try {
      final a = jsonDecode(expected.substring(2)), b = jsonDecode(actual.substring(2));
      return a is List && b is List && a.length == 2 && b.length == 2 && a[0] == b[0] && a[1] == b[1];
    } catch (_) {
      return false;
    }
  }

  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> objects) {
    try {
      final rows = <String, String>{
        for (final o in objects) _key(o): jsonEncode(o),
      };
      if (rows.length != objects.length) _fail('Duplicate goals records');
      decode(rows);
      return RestoreModuleSnapshot(moduleName, rows);
    } catch (e) {
      return RestoreModuleSnapshot(
        moduleName,
        const {},
        findings: [
          _finding(
            "The backup's Goals section is damaged: ${_message(e)}",
            true,
          ),
        ],
      );
    }
  }

  static GoalsSnapshot decode(Map<String, String> rows) {
    final goals = <Goal>[], allocations = <GoalAllocation>[], events = <GoalEvent>[], links = <GoalLink>[];
    final options = <String, GoalOptions>{};
    var version = 1;
    rows.forEach((rowKey, row) {
      final o = _parse(row);
      if (!_sameKey(_key(o), rowKey)) _fail('Goals record ID mismatch');
      switch (_string(o, 'type')) {
        case 'goal':
          goals.add(goalFrom(o));
        case 'allocation':
          allocations.add(
            GoalAllocation(
              goalId: _string(o, 'goalId'),
              accountId: _string(o, 'accountId'),
              amountMinor: _number(o, 'amountMinor'),
            ),
          );
        case 'event':
          events.add(
            GoalEvent(
              id: _string(o, 'id'),
              goalId: _string(o, 'goalId'),
              accountId: _optionalString(o, 'accountId'),
              cycle: _int32(o, 'cycle'),
              kind: _string(o, 'kind'),
              deltaMinor: _number(o, 'deltaMinor'),
              timestamp: _number(o, 'timestamp'),
              snapshotJson: _string(o, 'snapshotJson'),
            ),
          );
        case 'link':
          links.add(linkFrom(o));
        case 'options':
          options[_string(o, 'goalId')] = optionsFrom(o);
        case 'format':
          version = _number(o, 'version');
          if (version > format) {
            _fail('Made by a newer version of Orbit (format $version)');
          }
          if (version < 2) _fail('Invalid format');
      }
    });
    if (version < 2 &&
        (links.isNotEmpty ||
            options.isNotEmpty ||
            goals.any((g) => g.kind != Goal.saving && g.kind != Goal.sinking) ||
            events.any((e) => !_v1Kinds.contains(e.kind)))) {
      _fail('0.5 goal records without a format number');
    }
    final byId = {for (final g in goals) g.id: g};
    for (final a in allocations) {
      final g = byId[a.goalId] ?? _fail('Reservation has no goal');
      if (g.archived || isBlank(a.accountId) || a.amountMinor <= 0) {
        _fail('Invalid reservation');
      }
    }
    for (final g in goals) {
      GoalEngine.sum(
        allocations.where((a) => a.goalId == g.id).map((a) => a.amountMinor),
      );
    }
    for (final group in groupByOrdered(
      allocations,
      (GoalAllocation a) => a.accountId,
    ).values) {
      GoalEngine.sum(group.map((a) => a.amountMinor));
    }
    final totals = <(String, String), BigInt>{};
    for (final e in events) {
      final g = byId[e.goalId] ?? _fail('History has no goal');
      final historical = goalFrom(_parse(e.snapshotJson));
      if (isBlank(e.id) ||
          e.cycle < 1 ||
          e.cycle > g.cycle ||
          e.timestamp < 0 ||
          historical.id != g.id ||
          historical.cycle != e.cycle ||
          historical.currency != g.currency ||
          historical.kind != g.kind) {
        _fail('Invalid goal history');
      }
      if (!(version < 2 ? _v1Kinds : historyKinds).contains(e.kind)) {
        _fail('Unknown history action');
      }
      const adds = {'reserve', 'rereserve'}, removes = {'release', 'use', 'holdRelease'};
      if (e.accountId != null) {
        if (isBlank(e.accountId!) ||
            !((adds.contains(e.kind) && e.deltaMinor > 0) ||
                (removes.contains(e.kind) && e.deltaMinor < 0) ||
                (e.kind == 'hold' && e.deltaMinor == 0))) {
          _fail('Invalid reservation history');
        }
        final k = (e.goalId, e.accountId!);
        totals[k] = (totals[k] ?? BigInt.zero) + BigInt.from(e.deltaMinor);
      } else if (e.deltaMinor != 0 || adds.contains(e.kind) || removes.contains(e.kind) || e.kind == 'hold') {
        _fail('Invalid history amount');
      }
    }
    for (final g in goals) {
      if (!events.any((e) => e.goalId == g.id && e.kind == 'create')) {
        _fail('Missing goal history');
      }
    }
    final current = {
      for (final a in allocations) (a.goalId, a.accountId): BigInt.from(a.amountMinor),
    };
    if (!{
      ...totals.keys,
      ...current.keys,
    }.every((k) => (totals[k] ?? BigInt.zero) == (current[k] ?? BigInt.zero))) {
      _fail('Reservation history does not match current amounts');
    }
    final holds = <(String, String), BigInt>{};
    final netSpent = <(String, int), BigInt>{};
    for (final l in links) {
      final g = byId[l.goalId] ?? _fail('Link has no goal');
      final spends = l.role == GoalLink.purchase || l.role == GoalLink.withdrawal;
      if (isBlank(l.id) ||
          isBlank(l.txId) ||
          !GoalLink.roles.contains(l.role) ||
          l.cycle < 1 ||
          l.cycle > g.cycle ||
          l.amountMinor <= 0 ||
          l.holdMinor < 0 ||
          l.rereservedMinor < 0 ||
          l.createdAt < 0 ||
          l.updatedAt < l.createdAt ||
          l.revision < 0 ||
          (l.spends && l.role != (g.kind == Goal.emergency ? GoalLink.withdrawal : GoalLink.purchase)) ||
          l.sources.entries.any((e) => isBlank(e.key) || e.value <= 0) ||
          (l.holdMinor > 0) != (l.holdAccountId != null) ||
          (l.holdAccountId != null && isBlank(l.holdAccountId!)) ||
          (!spends && (l.sources.isNotEmpty || l.holdMinor > 0)) ||
          (spends && l.rereservedMinor > 0) ||
          l.rereservedMinor > l.amountMinor ||
          BigInt.from(GoalEngine.sum(l.sources.values)) + BigInt.from(l.holdMinor) > BigInt.from(l.amountMinor)) {
        _fail('Invalid goal link');
      }
      final cycleKey = (l.goalId, l.cycle);
      netSpent[cycleKey] = (netSpent[cycleKey] ?? BigInt.zero) + BigInt.from(l.spends ? l.amountMinor : -l.amountMinor);
      if (l.holdMinor > 0) {
        final k = (l.goalId, l.holdAccountId!);
        holds[k] = (holds[k] ?? BigInt.zero) + BigInt.from(l.holdMinor);
      }
    }
    if (netSpent.values.any(
      (v) => v < BigInt.zero || v > BigInt.from(9223372036854775807),
    )) {
      _fail('Invalid spent total for a goal cycle');
    }
    if (holds.entries.any((e) => e.value > (current[e.key] ?? BigInt.zero))) {
      _fail('A card hold is larger than its reservation');
    }
    for (final goalId in options.keys) {
      if (!byId.containsKey(goalId)) _fail('Goal options have no goal');
    }
    return GoalsSnapshot(
      goals: goals,
      allocations: allocations,
      events: events,
      links: links,
      options: options,
    );
  }

  /// Validate against the incoming ledger, including soft-deleted accounts, never the live dataset.
  static List<Finding> staticFindings(
    RestoreModuleSnapshot module,
    OrbitData data, {
    LocalDate? today,
  }) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      final s = decode(module.rows);
      final accounts = {for (final a in data.accounts) a.id: a};
      final goals = {for (final g in s.goals) g.id: g};
      if (!s.allocations.every(
        (a) => accounts[a.accountId] != null && accounts[a.accountId]!.currency == goals[a.goalId]?.currency,
      )) {
        _fail(
          'A reservation references a missing account or a different currency',
        );
      }
      if (!s.events.every(
        (e) => e.accountId == null || accounts.containsKey(e.accountId),
      )) {
        _fail('Goal history references a missing account');
      }
      final warning = s.allocations.any((a) {
        final account = accounts[a.accountId]!;
        return !GoalEngine.eligible(account, data.groups, account.currency);
      });
      final balances = balancesThrough(data.txs, today ?? LocalDate.today());
      final short =
          groupByOrdered(
            s.allocations,
            (GoalAllocation a) => a.accountId,
          ).entries.any(
            (e) =>
                GoalEngine.funding(
                  balances[e.key] ?? 0,
                  GoalEngine.sum(e.value.map((a) => a.amountMinor)),
                ).shortfall >
                0,
          );
      final txs = {for (final t in data.txs) t.id: t};
      final linked = <String, BigInt>{};
      for (final l in s.links) {
        linked[l.txId] = (linked[l.txId] ?? BigInt.zero) + BigInt.from(l.amountMinor);
        final g = goals[l.goalId]!;
        for (final accountId in {
          ...l.sources.keys,
          if (l.holdAccountId != null) l.holdAccountId!,
        }) {
          if (accounts[accountId]?.currency != g.currency) {
            _fail(
              'A link references a missing account or a different currency',
            );
          }
        }
        final tx = txs[l.txId];
        if (tx != null &&
            (tx.type != TxType.expense && tx.type != TxType.income ||
                tx.amount == 0 ||
                tx.type == TxType.income && tx.amount < 0 ||
                accounts[tx.accountId]?.currency != g.currency ||
                tx.currency != null && tx.currency != g.currency ||
                GoalLinkEngine.roleFor(g, tx) != l.role)) {
          _fail('A goal link does not match its entry');
        }
      }
      final linkIssue = linked.entries.any(
        (e) => txs[e.key] == null || BigInt.from(txs[e.key]!.amount).abs() < e.value,
      );
      return [
        if (warning || short)
          _finding(
            'Some goal reservations need backing or account review after restore.',
            false,
          ),
        if (linkIssue)
          _finding(
            'Some goal purchases are linked to entries that are missing or smaller after restore.',
            false,
          ),
      ];
    } catch (e) {
      return [_finding('Goals cannot be restored: ${_message(e)}', true)];
    }
  }

  static String _message(Object e) => e is FormatException ? e.message : '$e';

  static Finding _finding(String message, bool blocking) => Finding(
    'goals_integrity',
    blocking ? Severity.blocking : Severity.warning,
    moduleName,
    message,
    1,
    const [],
  );
}
