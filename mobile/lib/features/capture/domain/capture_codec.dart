/// Capture settings as `capture_records` rows (backup module `capture`, PLAN 7.1 / 7.2).
///
/// Only settings, account mappings, trusted-rule switches, hashed dismissed fingerprints, custom sources and
/// taught formats. Never message text, amounts or merchants. Strict: unknown kinds, fields or versions are
/// rejected, never half-read. Custom sources and taught formats first appear in portable backup v9.
library;

import 'dart:convert';

import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/taught_pattern.dart';

class CaptureSettings {
  const CaptureSettings({
    this.enabled = false,
    this.sources = const {},
    this.smsEnabled = false,
    this.reminderEnabled = false,
    this.retentionDays = 30,
    this.autoSaveCap = 200000,
  });

  /// Capture is off until the person sets it up; an old backup without the module restores it off.
  final bool enabled;

  /// Provider ids whose notifications the listener stores (package names are derived from these).
  final Set<String> sources;
  final bool smsEnabled;

  /// D7 (c): optional "Payments waiting to review" reminder, off by default.
  final bool reminderEnabled;

  /// D1: message text kept this many days after its item is resolved.
  final int retentionDays;

  /// D3: trusted rules auto-save only up to this amount (minor units, INR). Default ₹2,000.
  final int autoSaveCap;

  CaptureSettings copyWith({
    bool? enabled,
    Set<String>? sources,
    bool? smsEnabled,
    bool? reminderEnabled,
    int? retentionDays,
    int? autoSaveCap,
  }) => CaptureSettings(
    enabled: enabled ?? this.enabled,
    sources: sources ?? this.sources,
    smsEnabled: smsEnabled ?? this.smsEnabled,
    reminderEnabled: reminderEnabled ?? this.reminderEnabled,
    retentionDays: retentionDays ?? this.retentionDays,
    autoSaveCap: autoSaveCap ?? this.autoSaveCap,
  );

  @override
  bool operator ==(Object other) =>
      other is CaptureSettings &&
      other.enabled == enabled &&
      other.sources.length == sources.length &&
      other.sources.containsAll(sources) &&
      other.smsEnabled == smsEnabled &&
      other.reminderEnabled == reminderEnabled &&
      other.retentionDays == retentionDays &&
      other.autoSaveCap == autoSaveCap;
  @override
  int get hashCode =>
      Object.hash(enabled, Object.hashAllUnordered(sources), smsEnabled, reminderEnabled, retentionDays, autoSaveCap);
}

/// "HDFC card ending 4321" → this Orbit account.
class AccountMapping {
  const AccountMapping(this.hint, this.accountId);
  final AccountHint hint;
  final String accountId;
  @override
  bool operator ==(Object other) => other is AccountMapping && other.hint == hint && other.accountId == accountId;
  @override
  int get hashCode => Object.hash(hint, accountId);
}

/// Trust belongs to one revision of a rule; editing the rule switches trust off (PLAN 8.6).
class TrustedRule {
  const TrustedRule(this.ruleId, this.ruleRevision, this.cap);
  final String ruleId;
  final int ruleRevision;
  final int cap;
  @override
  bool operator ==(Object other) =>
      other is TrustedRule && other.ruleId == ruleId && other.ruleRevision == ruleRevision && other.cap == cap;
  @override
  int get hashCode => Object.hash(ruleId, ruleRevision, cap);
}

/// A sender code or app the person added beside the built-in providers (PLAN 4.1). Account hints from it use
/// the issuer `custom.<id>`.
class CaptureSource {
  const CaptureSource({
    required this.id,
    required this.kind,
    required this.code,
    required this.label,
    required this.createdAt,
  });
  final String id;
  final CaptureSourceKind kind;

  /// SMS sender code (`XYZBNK`) or Android package name.
  final String code;
  final String label;
  final int createdAt;

  String get issuer => 'custom.$id';

  @override
  bool operator ==(Object other) =>
      other is CaptureSource &&
      other.id == id &&
      other.kind == kind &&
      other.code == code &&
      other.label == label &&
      other.createdAt == createdAt;
  @override
  int get hashCode => Object.hash(id, kind, code, label, createdAt);
}

/// A taught format for one custom source (PLAN 4.3). [tokens] are [TaughtPattern.tokenCodes]: no digits and
/// no slot values.
class CapturePattern {
  const CapturePattern({
    required this.id,
    required this.sourceId,
    required this.tokens,
    required this.direction,
    required this.accountKind,
    required this.createdAt,
    this.hits = 0,
  });
  final String id;
  final String sourceId;
  final List<String> tokens;
  final PaymentDirection direction;
  final AccountKind accountKind;
  final int createdAt;
  final int hits;

  TaughtPattern? compile() => TaughtPattern.fromTokenCodes(tokens, direction: direction, accountKind: accountKind);

  @override
  bool operator ==(Object other) =>
      other is CapturePattern &&
      other.id == id &&
      other.sourceId == sourceId &&
      other.tokens.length == tokens.length &&
      Iterable<int>.generate(tokens.length).every((i) => other.tokens[i] == tokens[i]) &&
      other.direction == direction &&
      other.accountKind == accountKind &&
      other.createdAt == createdAt &&
      other.hits == hits;
  @override
  int get hashCode => Object.hash(id, sourceId, Object.hashAll(tokens), direction, accountKind, createdAt, hits);
}

/// Everything in `capture_records`, decoded.
class CaptureConfig {
  const CaptureConfig({
    this.settings = const CaptureSettings(),
    this.mappings = const {},
    this.trusted = const {},
    this.dismissed = const {},
    this.customSources = const {},
    this.patterns = const {},
  });
  final CaptureSettings settings;

  /// Keyed by [AccountHint.code].
  final Map<String, AccountMapping> mappings;

  /// Keyed by rule id.
  final Map<String, TrustedRule> trusted;

  /// [hashedKey]s of dismissed payments.
  final Set<String> dismissed;

  /// Keyed by source id.
  final Map<String, CaptureSource> customSources;

  /// Keyed by pattern id. May include a pattern whose source is missing; such a pattern is never used.
  final Map<String, CapturePattern> patterns;

  /// Usable taught formats for [sourceId], oldest first.
  List<CapturePattern> patternsFor(String sourceId) => customSources.containsKey(sourceId)
      ? (patterns.values.where((p) => p.sourceId == sourceId).toList()
          ..sort((a, b) => a.createdAt != b.createdAt ? a.createdAt.compareTo(b.createdAt) : a.id.compareTo(b.id)))
      : const [];

  /// Patterns whose source is not in this configuration.
  List<CapturePattern> get orphanPatterns => [
    for (final p in patterns.values)
      if (!customSources.containsKey(p.sourceId)) p,
  ];

  static const empty = CaptureConfig();
}

abstract final class CaptureCodec {
  static const name = 'capture';
  static const version = 1;

  static const settingsKey = 'settings';
  static String mappingKey(AccountHint hint) => 'map:${hint.code}';
  static String trustKey(String ruleId) => 'trust:$ruleId';
  static String dismissedKey(String hash) => 'dismissed:$hash';
  static String sourceKey(String id) => 'source:$id';
  static String patternKey(String id) => 'pattern:$id';

  /// PLAN 4.3: at most this many taught formats per source.
  static const maxPatternsPerSource = 20;

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _smsCode = RegExp(r'^[A-Z0-9+]{2,20}$');
  static final _package = RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$');

  static Map<String, Object?> encodeSettings(CaptureSettings s) => {
    'kind': 'settings',
    'version': version,
    'enabled': s.enabled,
    'sources': s.sources.toList()..sort(),
    'smsEnabled': s.smsEnabled,
    'reminderEnabled': s.reminderEnabled,
    'retentionDays': s.retentionDays,
    'autoSaveCap': s.autoSaveCap,
  };
  static Map<String, Object?> encodeMapping(AccountMapping m) => {
    'kind': 'mapping',
    'version': version,
    'hint': m.hint.code,
    'accountId': m.accountId,
  };
  static Map<String, Object?> encodeTrust(TrustedRule t) => {
    'kind': 'trust',
    'version': version,
    'ruleId': t.ruleId,
    'ruleRevision': t.ruleRevision,
    'cap': t.cap,
  };
  static Map<String, Object?> encodeDismissed(String hash) => {'kind': 'dismissed', 'version': version, 'hash': hash};
  static Map<String, Object?> encodeSource(CaptureSource s) => {
    'kind': 'source',
    'version': version,
    'id': s.id,
    'sourceKind': s.kind.code,
    'code': s.code,
    'label': s.label,
    'createdAt': s.createdAt,
  };
  static Map<String, Object?> encodePattern(CapturePattern p) => {
    'kind': 'pattern',
    'version': version,
    'id': p.id,
    'sourceId': p.sourceId,
    'tokens': p.tokens,
    'direction': p.direction.code,
    'accountKind': p.accountKind.code,
    'createdAt': p.createdAt,
    'hits': p.hits,
  };

  /// The row key a record belongs under; also used to rebuild keys from a backup file.
  static String key(Map<String, dynamic> o) => switch (o['kind']) {
    'settings' => settingsKey,
    'mapping' => 'map:${_string(o, 'hint')}',
    'trust' => trustKey(_string(o, 'ruleId')),
    'dismissed' => dismissedKey(_string(o, 'hash')),
    'source' => sourceKey(_string(o, 'id')),
    'pattern' => patternKey(_string(o, 'id')),
    _ => throw const FormatException('Unknown capture record.'),
  };

  static Map<String, String> encode(CaptureConfig c) => {
    settingsKey: jsonEncode(encodeSettings(c.settings)),
    for (final m in c.mappings.values) mappingKey(m.hint): jsonEncode(encodeMapping(m)),
    for (final t in c.trusted.values) trustKey(t.ruleId): jsonEncode(encodeTrust(t)),
    for (final d in c.dismissed) dismissedKey(d): jsonEncode(encodeDismissed(d)),
    for (final s in c.customSources.values) sourceKey(s.id): jsonEncode(encodeSource(s)),
    for (final p in c.patterns.values) patternKey(p.id): jsonEncode(encodePattern(p)),
  };

  static CaptureConfig decode(Map<String, String> rows) {
    var settings = const CaptureSettings();
    final mappings = <String, AccountMapping>{};
    final trusted = <String, TrustedRule>{};
    final dismissed = <String>{};
    final sources = <String, CaptureSource>{};
    final patterns = <String, CapturePattern>{};
    for (final e in rows.entries) {
      final o = jsonDecode(e.value);
      if (o is! Map<String, dynamic>) throw const FormatException('Invalid capture record.');
      _check(key(o) == e.key, 'Capture record key mismatch.');
      _check(o['version'] == version, 'Unsupported capture format.');
      switch (o['kind']) {
        case 'settings':
          _keys(o, const {
            'kind',
            'version',
            'enabled',
            'sources',
            'smsEnabled',
            'reminderEnabled',
            'retentionDays',
            'autoSaveCap',
          });
          final sources = o['sources'];
          _check(sources is List && sources.every((s) => s is String), 'Invalid capture sources.');
          final retention = _int(o, 'retentionDays'), cap = _int(o, 'autoSaveCap');
          _check(retention >= 1 && retention <= 3650 && cap >= 0, 'Invalid capture limits.');
          settings = CaptureSettings(
            enabled: _bool(o, 'enabled'),
            sources: {...(sources as List).cast<String>()},
            smsEnabled: _bool(o, 'smsEnabled'),
            reminderEnabled: _bool(o, 'reminderEnabled'),
            retentionDays: retention,
            autoSaveCap: cap,
          );
        case 'mapping':
          _keys(o, const {'kind', 'version', 'hint', 'accountId'});
          final hint = AccountHint.tryParse(_string(o, 'hint'));
          _check(hint != null, 'Invalid account hint.');
          mappings[hint!.code] = AccountMapping(hint, _string(o, 'accountId'));
        case 'trust':
          _keys(o, const {'kind', 'version', 'ruleId', 'ruleRevision', 'cap'});
          final t = TrustedRule(_string(o, 'ruleId'), _int(o, 'ruleRevision'), _int(o, 'cap'));
          _check(t.ruleRevision >= 1 && t.cap >= 0, 'Invalid trusted rule.');
          trusted[t.ruleId] = t;
        case 'dismissed':
          _keys(o, const {'kind', 'version', 'hash'});
          final h = _string(o, 'hash');
          _check(RegExp(r'^[0-9a-f]{64}$').hasMatch(h), 'Invalid dismissed fingerprint.');
          dismissed.add(h);
        case 'source':
          _keys(o, const {'kind', 'version', 'id', 'sourceKind', 'code', 'label', 'createdAt'});
          final id = _string(o, 'id'), code = _string(o, 'code'), label = _string(o, 'label');
          final kind = switch (o['sourceKind']) {
            'sms' => CaptureSourceKind.sms,
            'notification' => CaptureSourceKind.notification,
            _ => throw const FormatException('Invalid capture source kind.'),
          };
          _check(_id.hasMatch(id), 'Invalid capture source id.');
          _check(
            kind == CaptureSourceKind.sms ? _smsCode.hasMatch(code) : _package.hasMatch(code) && code.length <= 255,
            'Invalid capture source code.',
          );
          _check(label.trim().isNotEmpty && label.length <= 80, 'Invalid capture source label.');
          final createdAt = _int(o, 'createdAt');
          _check(createdAt >= 0, 'Invalid capture source time.');
          sources[id] = CaptureSource(id: id, kind: kind, code: code, label: label, createdAt: createdAt);
        case 'pattern':
          _keys(o, const {
            'kind',
            'version',
            'id',
            'sourceId',
            'tokens',
            'direction',
            'accountKind',
            'createdAt',
            'hits',
          });
          final id = _string(o, 'id'), sourceId = _string(o, 'sourceId');
          _check(_id.hasMatch(id) && _id.hasMatch(sourceId), 'Invalid taught format id.');
          final tokens = o['tokens'];
          _check(tokens is List && tokens.every((t) => t is String), 'Invalid taught format.');
          final direction = PaymentDirection.fromCode(_string(o, 'direction'));
          final accountKind = AccountKind.fromCode(_string(o, 'accountKind'));
          final createdAt = _int(o, 'createdAt'), hits = _int(o, 'hits');
          _check(createdAt >= 0 && hits >= 0, 'Invalid taught format counters.');
          final pattern = CapturePattern(
            id: id,
            sourceId: sourceId,
            tokens: List.unmodifiable((tokens as List).cast<String>()),
            direction: direction,
            accountKind: accountKind,
            createdAt: createdAt,
            hits: hits,
          );
          _check(pattern.compile() != null, 'Invalid taught format.');
          patterns[id] = pattern;
      }
    }
    final perSource = <String, int>{};
    for (final p in patterns.values) {
      perSource[p.sourceId] = (perSource[p.sourceId] ?? 0) + 1;
    }
    _check(perSource.values.every((n) => n <= maxPatternsPerSource), 'Too many taught formats for one source.');
    final codes = <(CaptureSourceKind, String)>{};
    _check(sources.values.every((s) => codes.add((s.kind, s.code))), 'Duplicate capture source.');
    return CaptureConfig(
      settings: settings,
      mappings: mappings,
      trusted: trusted,
      dismissed: dismissed,
      customSources: sources,
      patterns: patterns,
    );
  }

  static void _check(bool ok, String message) {
    if (!ok) throw FormatException(message);
  }

  static void _keys(Map<String, dynamic> o, Set<String> expected) => _check(
    o.keys.toSet().length == expected.length && o.keys.every(expected.contains),
    'Missing or unknown capture fields.',
  );
  static String _string(Map<String, dynamic> o, String k) =>
      o[k] is String && (o[k] as String).isNotEmpty ? o[k] as String : throw FormatException('Invalid $k.');
  static int _int(Map<String, dynamic> o, String k) => o[k] is int ? o[k] as int : throw FormatException('Invalid $k.');
  static bool _bool(Map<String, dynamic> o, String k) =>
      o[k] is bool ? o[k] as bool : throw FormatException('Invalid $k.');
}
