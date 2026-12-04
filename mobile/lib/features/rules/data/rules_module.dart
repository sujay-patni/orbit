import 'dart:convert';

import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Strict format: unknown fields/versions are rejected, never read as a broad rule.
abstract final class RuleCodec {
  static const version = 1;

  static Map<String, Object?> encode(CategorisationRule rule) {
    RuleValidation.validate(rule);
    final c = rule.conditions, a = rule.actions;
    return {
      'version': version,
      'id': rule.id,
      'name': rule.name,
      'enabled': rule.enabled,
      'position': rule.position,
      'revision': rule.revision,
      'conditions': {
        'type': c.type,
        'text': c.text,
        'textField': c.textField.code,
        'accountId': c.accountId,
        'source': c.source,
        'amount': c.amount == null
            ? null
            : {'currency': c.amount!.currency, 'minimum': c.amount!.minimum, 'maximum': c.amount!.maximum},
      },
      'actions': {'categoryId': a.categoryId, 'accountId': a.accountId, 'tagIds': a.tagIds.toList()..sort()},
    };
  }

  static CategorisationRule decode(Map<String, dynamic> o) {
    _keys(o, const {'version', 'id', 'name', 'enabled', 'position', 'revision', 'conditions', 'actions'});
    _check(_integer(o, 'version') == version, 'Unsupported rules format.');
    final c = _object(o, 'conditions');
    _keys(c, const {'type', 'text', 'textField', 'accountId', 'source', 'amount'});
    final a = _object(o, 'actions');
    _keys(a, const {'categoryId', 'accountId', 'tagIds'});
    RuleAmountRange? range;
    final amount = _get(c, 'amount');
    if (amount != null) {
      _check(amount is Map<String, dynamic>, 'Invalid amount range.');
      final m = amount as Map<String, dynamic>;
      _keys(m, const {'currency', 'minimum', 'maximum'});
      range = RuleAmountRange(
        currency: _string(m, 'currency'),
        minimum: _optionalInteger(m, 'minimum'),
        maximum: _optionalInteger(m, 'maximum'),
      );
    }
    final enabled = _get(o, 'enabled');
    _check(enabled is bool, 'Invalid rule enabled state.');
    final position = _integer(o, 'position');
    _check(position >= 0 && position <= 0x7fffffff, 'Failed requirement.');
    final tagArray = _get(a, 'tagIds');
    if (tagArray is! List) throw const FormatException('JSONObject["tagIds"] is not a JSONArray.');
    final tags = [for (final t in tagArray) t is String ? t : throw const FormatException('Invalid tag ID.')];
    _check(tags.toSet().length == tags.length, 'Duplicate tag IDs.');
    final rule = CategorisationRule(
      id: _string(o, 'id'),
      name: _string(o, 'name'),
      enabled: enabled as bool,
      position: position,
      revision: _integer(o, 'revision'),
      conditions: RuleConditions(
        type: _string(c, 'type'),
        text: _string(c, 'text'),
        textField: RuleTextField.fromCode(_string(c, 'textField')),
        accountId: _optionalString(c, 'accountId'),
        source: _optionalString(c, 'source'),
        amount: range,
      ),
      actions: RuleActions(
        categoryId: _optionalString(a, 'categoryId'),
        tagIds: tags.toSet(),
        accountId: _optionalString(a, 'accountId'),
      ),
    );
    RuleValidation.validate(rule);
    return rule;
  }

  static Map<String, String> encodeRows(List<CategorisationRule> rules) {
    _check(rules.map((r) => r.id).toSet().length == rules.length, 'Duplicate rule IDs.');
    _validateNames(rules);
    return {for (final r in rules) r.id: jsonEncode(encode(r))};
  }

  static List<CategorisationRule> decodeRows(Map<String, String> rows) {
    final rules = [
      for (final e in rows.entries)
        () {
          final r = decode(_root(jsonDecode(e.value)));
          _check(r.id == e.key, 'Rule ID mismatch.');
          return r;
        }(),
    ];
    _validateNames(rules);
    return sortedStable(rules, (x, y) {
      final p = x.position.compareTo(y.position);
      return p != 0 ? p : x.id.compareTo(y.id);
    });
  }

  static void _validateNames(List<CategorisationRule> rules) =>
      _check(rules.map((r) => r.name.toLowerCase()).toSet().length == rules.length, 'Duplicate rule names.');

  static void _check(bool ok, String message) {
    if (!ok) throw FormatException(message);
  }

  static Map<String, dynamic> _root(Object? v) =>
      v is Map<String, dynamic> ? v : throw const FormatException('A JSONObject text must begin with {');
  static void _keys(Map<String, dynamic> o, Set<String> expected) => _check(
    o.keys.toSet().length == expected.length && o.keys.every(expected.contains),
    'Missing or unknown rule fields.',
  );
  static Object? _get(Map<String, dynamic> o, String key) =>
      o.containsKey(key) ? o[key] : throw FormatException('JSONObject["$key"] not found.');
  static Map<String, dynamic> _object(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    return v is Map<String, dynamic> ? v : throw FormatException('JSONObject["$key"] is not a JSONObject.');
  }

  static String _string(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    return v is String ? v : throw FormatException('Invalid $key.');
  }

  static String? _optionalString(Map<String, dynamic> o, String key) => _get(o, key) == null ? null : _string(o, key);
  static int _integer(Map<String, dynamic> o, String key) {
    final v = _get(o, key);
    return v is int ? v : throw FormatException('Invalid integer $key.');
  }

  static int? _optionalInteger(Map<String, dynamic> o, String key) => _get(o, key) == null ? null : _integer(o, key);
}

/// Categorisation rules as a restore module, replaced inside the restore transaction.
class RulesModule implements RestoreModuleRegistration {
  RulesModule(this.db);
  final OrbitDatabase db;
  static const moduleName = 'categorisationRules';

  @override
  String get name => moduleName;

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final rows = {for (final r in await db.select(db.categorisationRules).get()) r.id: r.ruleJson};
    RuleCodec.decodeRows(rows);
    return RestoreModuleSnapshot(moduleName, rows);
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    final validated = RuleCodec.decodeRows(rows);
    await db.delete(db.categorisationRules).go();
    for (final r in validated) {
      await db
          .into(db.categorisationRules)
          .insertOnConflictUpdate(CategorisationRuleRow(id: r.id, ruleJson: jsonEncode(RuleCodec.encode(r))));
    }
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    moduleName: [for (final v in (await capture()).rows.values) jsonDecode(v) as Map<String, dynamic>],
  };

  /// No malformed module can become an empty, successful restore.
  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> records) {
    try {
      return RestoreModuleSnapshot(moduleName, RuleCodec.encodeRows(records.map(RuleCodec.decode).toList()));
    } catch (_) {
      return const RestoreModuleSnapshot(moduleName, {}, findings: [_invalid]);
    }
  }

  static const _invalid = Finding(
    'rules_invalid',
    Severity.blocking,
    moduleName,
    "The backup's categorisation rules are damaged or unsupported. Restore was blocked.",
    1,
    [],
  );

  /// Targets as the given ledger sees them. Deleted/hidden accounts and archived categories can't be suggested.
  static RuleTargets targets(OrbitData data) => RuleTargets(
    accounts: {for (final a in data.accounts) a.id: RuleAccount(a.currency, available: !a.deleted && !a.hidden)},
    categories: {for (final c in data.categories) c.id: RuleCategory(c.type, available: !c.archived && !c.isSystem)},
    tags: {for (final t in data.tags) t.id},
  );

  /// Checked against the incoming ledger. A rule whose target is gone is a warning, not a block.
  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      final t = targets(data);
      final stale = RuleCodec.decodeRows(module.rows).where((rule) {
        final currency =
            rule.conditions.amount?.currency ??
            (rule.actions.accountId == null ? null : t.accounts[rule.actions.accountId]?.currency);
        return rule.enabled &&
            RuleValidation.targetIssues(
              rule,
              RuleInput(type: rule.conditions.type, note: '', currency: currency),
              t,
            ).isNotEmpty;
      }).toList();
      if (stale.isEmpty) return const [];
      return [
        Finding(
          'rules_targets',
          Severity.warning,
          moduleName,
          '${stale.length} categorisation rule(s) point to an account, category or tag that is missing or unavailable. They will not suggest anything until edited.',
          stale.length,
          stale.map((r) => r.id).take(5).toList(),
        ),
      ];
    } catch (_) {
      return const [_invalid];
    }
  }
}
