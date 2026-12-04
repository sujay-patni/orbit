import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/backup/backup.dart' show RestoreMutationBoundary;
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/data/payment_key.dart';
import 'package:orbit/features/capture/data/sms_history_scan.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/message_grammar.dart' show FoundAmount, paymentAmounts;
import 'package:orbit/features/rules/rules.dart' show CategorisationRule, RuleCodec, RuleEvaluator;
import 'package:orbit/shared/ledger/domain/models.dart' show Tx, TxType;
import 'package:orbit/shared/ledger/domain/money.dart' show newId;

typedef CapturePassGuard = bool Function();
typedef _CaptureSide = (PaymentDirection, String?);

final _feeText = RegExp(
  r'\b(?:(?:transfer|transaction|service)\s+fee|transfer charges|fee)\b\s*(?:of\s+|[:=]\s*)?'
  r'((?:Rs\.?|₹|[A-Z]{3})\s*[0-9][0-9,]*(?:\.[0-9]{1,2})?)(?![\d,]|\.\d|\s*%)',
  caseSensitive: false,
);

class _CapturePassCancelled implements Exception {
  const _CapturePassCancelled();
}

/// Result of one intake pass, for Health ("last processed", "could not read") and tests.
class IntakeResult {
  const IntakeResult({
    this.stored = 0,
    this.duplicates = 0,
    this.newItems = 0,
    this.merged = 0,
    this.notPayments = 0,
    this.unread = 0,
  });
  final int stored, duplicates, newItems, merged, notPayments, unread;
  IntakeResult operator +(IntakeResult o) => IntakeResult(
    stored: stored + o.stored,
    duplicates: duplicates + o.duplicates,
    newItems: newItems + o.newItems,
    merged: merged + o.merged,
    notPayments: notPayments + o.notPayments,
    unread: unread + o.unread,
  );
}

/// The only writer of capture's own tables (PLAN 8.3). Every write runs in the restore boundary + one
/// transaction + a dataset-generation check (R1 ruling 3). Never touches ledger rows: saving, linking and
/// undo go through F10's saving contract (PENDING: F10 slice A) and are not in this class yet.
class CaptureRepository {
  CaptureRepository(
    this.db,
    this.boundary,
    this.generation, {
    this.registry = const ProviderRegistry(),
    int Function()? clock,
    String Function()? ids,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _ids = ids ?? newId;

  final OrbitDatabase db;
  final RestoreMutationBoundary boundary;
  final ValueListenable<int> generation;
  final ProviderRegistry registry;
  final int Function() _clock;
  final String Function() _ids;

  /// Drained per pass (PLAN 8.4: up to 200 rows, then the next batch).
  static const batch = 200;

  Future<T> _mutate<T>(int expectedGeneration, Future<T> Function() action) => boundary.mutate(
    () => db.transaction(() async {
      if (generation.value != expectedGeneration) {
        throw StateError('Your data was replaced. Reopen capture before making changes.');
      }
      return action();
    }),
  );

  Future<T?> _mutateWhile<T>(int expectedGeneration, CapturePassGuard? canProcess, Future<T> Function() action) async {
    if (canProcess == null) return _mutate(expectedGeneration, action);
    if (!canProcess()) return null;
    try {
      return await _mutate(expectedGeneration, () async {
        if (!canProcess()) return null;
        final result = await action();
        if (!canProcess()) throw const _CapturePassCancelled();
        return result;
      });
    } on _CapturePassCancelled {
      return null;
    }
  }

  // ---- settings (capture_records) ----

  Future<CaptureConfig> config() async =>
      CaptureCodec.decode({for (final r in await db.select(db.captureRecords).get()) r.recordKey: r.json});

  Future<void> _putRecord(String key, Map<String, Object?> json) =>
      db.into(db.captureRecords).insertOnConflictUpdate(CaptureRecordRow(recordKey: key, json: jsonEncode(json)));

  Future<void> saveSettings(CaptureSettings settings, {required int expectedGeneration}) =>
      _mutate(expectedGeneration, () => _putRecord(CaptureCodec.settingsKey, CaptureCodec.encodeSettings(settings)));

  /// Reconcile the native receiver with current settings, provider definitions and the person's own SMS
  /// sources, including on upgrade.
  Future<void> syncSmsSenders(CaptureBridge bridge) => boundary.read(() async {
    final c = await config();
    await bridge.setSmsSenders(
      smsSenderCodes(c.settings, providers: registry.providers, custom: c.customSources.values),
    );
  });

  /// Reconcile both native allowlists (notification packages and SMS senders) with the saved configuration.
  Future<void> syncNativeSources(CaptureBridge bridge) async {
    final c = await boundary.read(config);
    await bridge.setSources(
      notificationPackages(c.settings, providers: registry.providers, custom: c.customSources.values),
    );
    await syncSmsSenders(bridge);
  }

  Future<void> mapAccount(AccountHint hint, String accountId, {required int expectedGeneration}) => _mutate(
    expectedGeneration,
    () async {
      final account = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingleOrNull();
      if (account == null || OrbitDao.accountFrom(account).deleted) throw StateError('That account no longer exists.');
      await _putRecord(CaptureCodec.mappingKey(hint), CaptureCodec.encodeMapping(AccountMapping(hint, accountId)));
      await _reassess();
    },
  );

  /// Only attach an account created from an unresolved hint while that hint is still current.
  Future<bool> mapCreatedAccount(
    CaptureItem expected,
    String accountId, {
    required String groupKind,
    required int expectedGeneration,
  }) => _mutate(expectedGeneration, () async {
    final item = await _item(expected.id);
    final hint = expected.payment.account;
    if (hint == null ||
        item == null ||
        item.state != ItemState.open ||
        item.payment.account != hint ||
        item.payment.currency != expected.payment.currency) {
      return false;
    }
    final ledger = await OrbitDao(db).snapshot();
    final resolver = AccountResolver(await config(), ledger.accounts);
    final account = resolver.account(accountId);
    if (resolver.resolve(hint).$1 != null ||
        account == null ||
        account.deleted ||
        account.currency != item.payment.currency ||
        !ledger.groups.any((g) => g.id == account.groupId && g.kind == groupKind)) {
      return false;
    }
    await _putRecord(CaptureCodec.mappingKey(hint), CaptureCodec.encodeMapping(AccountMapping(hint, accountId)));
    await _reassess();
    return true;
  });

  Future<void> unmapAccount(AccountHint hint, {required int expectedGeneration}) =>
      _mutate(expectedGeneration, () async {
        await (db.delete(db.captureRecords)..where((r) => r.recordKey.equals(CaptureCodec.mappingKey(hint)))).go();
        await _reassess();
      });

  // ---- custom sources and taught formats (PLAN 4.1, 4.3) ----

  /// Adds or relabels a custom source. A second source with the same kind and code is refused.
  Future<void> saveSource(CaptureSource source, {required int expectedGeneration}) =>
      _mutate(expectedGeneration, () async {
        final current = await config();
        final clash = current.customSources.values.any(
          (s) => s.id != source.id && s.kind == source.kind && s.code == source.code,
        );
        if (clash) throw StateError('That source is already added.');
        final next = Map.of(current.customSources)..[source.id] = source;
        CaptureCodec.decode(CaptureCodec.encode(_withSources(current, next)));
        await _putRecord(CaptureCodec.sourceKey(source.id), CaptureCodec.encodeSource(source));
      });

  /// Removes a custom source and every taught format that belongs to it.
  Future<void> removeSource(String sourceId, {required int expectedGeneration}) =>
      _mutate(expectedGeneration, () async {
        final current = await config();
        final keys = [
          CaptureCodec.sourceKey(sourceId),
          for (final p in current.patterns.values)
            if (p.sourceId == sourceId) CaptureCodec.patternKey(p.id),
        ];
        await (db.delete(db.captureRecords)..where((r) => r.recordKey.isIn(keys))).go();
      });

  /// Saves a taught format for an existing source, within [CaptureCodec.maxPatternsPerSource].
  Future<void> savePattern(CapturePattern pattern, {required int expectedGeneration}) =>
      _mutate(expectedGeneration, () async {
        final current = await config();
        if (!current.customSources.containsKey(pattern.sourceId)) throw StateError('That source was removed.');
        final others = current.patterns.values.where((p) => p.sourceId == pattern.sourceId && p.id != pattern.id);
        if (others.length >= CaptureCodec.maxPatternsPerSource) {
          throw StateError('This source already has ${CaptureCodec.maxPatternsPerSource} taught formats.');
        }
        if (pattern.compile() == null) throw StateError('That format could not be saved.');
        await _putRecord(CaptureCodec.patternKey(pattern.id), CaptureCodec.encodePattern(pattern));
      });

  Future<void> deletePattern(String patternId, {required int expectedGeneration}) => _mutate(
    expectedGeneration,
    () => (db.delete(db.captureRecords)..where((r) => r.recordKey.equals(CaptureCodec.patternKey(patternId)))).go(),
  );

  static CaptureConfig _withSources(CaptureConfig c, Map<String, CaptureSource> sources) => CaptureConfig(
    settings: c.settings,
    mappings: c.mappings,
    trusted: c.trusted,
    dismissed: c.dismissed,
    customSources: sources,
    patterns: c.patterns,
  );

  // ---- historic SMS scan (phase B) ----

  Future<SmsScanPreview> previewSms(List<CaptureMessage> messages) async {
    final currencies = (await db.select(db.currencies).get()).map(OrbitDao.currencyFrom).toList();
    return SmsScanPreview.build(
      messages,
      await seenIdentities(messages),
      registry: registry,
      baseCurrency: currencies.where((currency) => currency.main).firstOrNull?.code,
      configuredCurrencies: {for (final currency in currencies) currency.code},
    );
  }

  /// Which of [messages] Capture already stored, as `SmsScanPreview.identity` strings (kind|deliveryKey|hash).
  Future<Set<String>> seenIdentities(List<CaptureMessage> messages) async {
    final out = <String>{};
    for (final m in messages) {
      final hash = bodyHash(m);
      final row =
          await (db.select(db.captureEvents)
                ..where(
                  (e) =>
                      e.sourceKind.equals(m.sourceKind.code) &
                      e.deliveryKey.equals(m.deliveryKey) &
                      e.bodyHash.equals(hash),
                )
                ..limit(1))
              .getSingleOrNull();
      if (row != null) out.add('${m.sourceKind.code}|${m.deliveryKey}|$hash');
    }
    return out;
  }

  // ---- trusted rules (phase C, PLAN 8.6) ----

  /// Trusts one revision of a rule for automatic saving. Refused when the rule is gone or has changed since
  /// the person saw it, so trust always names the rule they confirmed.
  Future<void> trust(TrustedRule t, {required int expectedGeneration}) => _mutate(expectedGeneration, () async {
    final row = await (db.select(db.categorisationRules)..where((r) => r.id.equals(t.ruleId))).getSingleOrNull();
    final rule = row == null ? null : RuleCodec.decodeRows({row.id: row.ruleJson}).firstOrNull;
    if (rule == null || rule.revision != t.ruleRevision || !rule.enabled) {
      throw StateError('This rule changed. Reload before trusting it.');
    }
    await _putRecord(CaptureCodec.trustKey(t.ruleId), CaptureCodec.encodeTrust(t));
  });

  /// Rules that can match captured payments (a `capture` or `capture:<provider>` source), in rule order: the
  /// ones Capture settings can trust.
  Future<List<CategorisationRule>> captureRules() async => [
    for (final r in RuleCodec.decodeRows({
      for (final row in await db.select(db.categorisationRules).get()) row.id: row.ruleJson,
    }))
      if (r.conditions.source case final s? when RuleEvaluator.sourceMatches(RuleEvaluator.captureSource, s)) r,
  ]..sort((a, b) => a.position.compareTo(b.position));

  /// Drops trust records whose rule no longer exists (for example after a restore without it, PLAN 8.6). A
  /// record for an edited rule (other revision) is kept: Capture settings shows it as "edited since you trusted
  /// it". Returns how many were dropped.
  Future<int> dropStaleTrust({required int expectedGeneration, CapturePassGuard? canProcess}) async =>
      await _mutateWhile(expectedGeneration, canProcess, () async {
        final trusted = (await config()).trusted.keys.toSet();
        if (trusted.isEmpty) return 0;
        final rules = {for (final r in await db.select(db.categorisationRules).get()) r.id};
        final gone = trusted.difference(rules);
        for (final id in gone) {
          await (db.delete(db.captureRecords)..where((r) => r.recordKey.equals(CaptureCodec.trustKey(id)))).go();
        }
        return gone.length;
      }) ??
      0;

  Future<void> untrust(String ruleId, {required int expectedGeneration}) => _mutate(
    expectedGeneration,
    () => (db.delete(db.captureRecords)..where((r) => r.recordKey.equals(CaptureCodec.trustKey(ruleId)))).go(),
  );

  /// Saved items (by Review, Approve or a trusted rule) touched since [from] that carry more than one payment key:
  /// a later message for the same payment (for example the SMS after the notification) added its own key.
  Future<List<CaptureItem>> savedWithExtraKeys(int from) async => [
    for (final i in await _itemsWhere(
      (t) => t.state.isIn([ItemState.saved.code, ItemState.autoSaved.code]) & t.updatedAt.isBiggerOrEqualValue(from),
    ))
      if (i.keys.length > 1) i,
  ];

  /// Items a trusted rule saved in the last [days] days, newest first ("Saved automatically").
  Future<List<CaptureItem>> autoSavedRecently({int days = 7}) => autoSavedSince(_clock() - days * 24 * 60 * 60 * 1000);

  /// Items a trusted rule saved at or after [from], newest first.
  Future<List<CaptureItem>> autoSavedSince(int from) async => [
    ...await _itemsWhere((t) => t.state.equals(ItemState.autoSaved.code) & t.updatedAt.isBiggerOrEqualValue(from)),
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  // ---- intake ----

  /// Pulls waiting messages from the native holding area and processes them (PLAN 8.4 step 1). Rows are
  /// acknowledged only after they are committed, so a crash between the two re-reads them and the unique
  /// index drops the copies: nothing lost, nothing doubled.
  Future<IntakeResult> drainAndProcess(CaptureBridge bridge, {CapturePassGuard? canProcess}) async {
    final expectedGeneration = generation.value;
    bool active() => generation.value == expectedGeneration && (canProcess?.call() ?? true);
    var total = const IntakeResult();
    while (active()) {
      final queued = await bridge.drain(batch);
      if (queued.isEmpty) break;
      final result = await _mutateWhile(expectedGeneration, active, () => _intake([for (final q in queued) q.message]));
      if (result == null) break;
      total += result;
      await bridge.ack([for (final q in queued) q.queueId]);
      if (queued.length < batch) break;
    }
    return total;
  }

  /// A newly posted repeat can resolve an earlier capture on the next pass.
  Stream<Set<String>> watchRecurringEntries() {
    final table = db.txs;
    final query = db.selectOnly(table)
      ..addColumns([table.id])
      ..where(table.recurringId.isNotNull());
    return query.watch().map((rows) => {for (final row in rows) row.read(table.id)!}).distinct(setEquals);
  }

  /// Stores, parses and matches [messages] in one transaction.
  Future<IntakeResult> intake(List<CaptureMessage> messages, {required int expectedGeneration}) =>
      _mutate(expectedGeneration, () => _intake(messages));

  /// The person's own source a message came from, if any. A built-in provider still reads it first.
  static CaptureSource? customSourceFor(CaptureMessage m, Iterable<CaptureSource> sources) {
    for (final s in sources) {
      final hit = switch (s.kind) {
        CaptureSourceKind.sms =>
          m.sourceKind == CaptureSourceKind.sms && m.sender != null && senderCode(m.sender!) == s.code,
        CaptureSourceKind.notification => m.sourceKind == CaptureSourceKind.notification && m.sourceApp == s.code,
      };
      if (hit) return s;
    }
    return null;
  }

  Future<IntakeResult> _intake(List<CaptureMessage> messages) async {
    if (messages.isEmpty) return const IntakeResult();
    final now = _clock();
    final cfg = await config();
    final ledger = await OrbitDao(db).snapshot();
    final resolver = AccountResolver(cfg, ledger.accounts);
    final baseCurrency = ledger.currencies.where((currency) => currency.main).firstOrNull?.code;
    final configuredCurrencies = {for (final currency in ledger.currencies) currency.code};
    final chosenPackages = {
      for (final provider in registry.providers)
        if (cfg.settings.sources.contains(provider.id)) ...provider.packages,
    };
    final taught = {
      for (final source in cfg.customSources.keys)
        source: [
          for (final p in cfg.patternsFor(source)) ?p.compile(),
        ],
    };
    final captured = await capturedTxIds();
    final from = messages.map((m) => m.receivedAt).reduce((a, b) => a < b ? a : b) - 24 * 60 * 60 * 1000;
    final items = <String, CaptureItem>{
      for (final i in await _itemsWhere((t) => t.occurredAt.isBiggerOrEqualValue(from))) i.id: i,
    };
    final touched = <String>{};
    var stored = 0, dup = 0, created = 0, merged = 0, notPay = 0, unread = 0;

    for (final m in [...messages]..sort((a, b) => a.receivedAt.compareTo(b.receivedAt))) {
      final hash = bodyHash(m);
      final eventId = _ids();
      final custom = customSourceFor(m, cfg.customSources.values);
      final fees = <FoundAmount>[];
      final paymentText = m.body.replaceAllMapped(_feeText, (match) {
        final fee = paymentAmounts(match.group(1)!).singleOrNull;
        if (fee == null) return match[0]!;
        fees.add(fee);
        return ' ';
      });
      final result = registry.parse(
        fees.isEmpty
            ? m
            : CaptureMessage(
                sourceKind: m.sourceKind,
                sourceApp: m.sourceApp,
                sender: m.sender,
                title: m.title,
                body: paymentText,
                receivedAt: m.receivedAt,
                deliveryKey: m.deliveryKey,
              ),
        baseCurrency: baseCurrency,
        configuredCurrencies: configuredCurrencies,
        chosenSource:
            (m.sourceKind == CaptureSourceKind.notification && chosenPackages.contains(m.sourceApp)) ||
            custom?.kind == CaptureSourceKind.notification,
        customSourceId: custom?.id,
        taughtPatterns: custom == null ? const [] : taught[custom.id] ?? const [],
      );
      final parsed = switch (result) {
        Parsed(:final payment) => Parsed(
          payment.copyWith(
            explicitFee: {
              for (final fee in fees)
                if (fee.currency == payment.currency) fee.minor,
            }.singleOrNull,
          ),
        ),
        _ => result,
      };
      final inserted = await db
          .into(db.captureEvents)
          .insert(
            CaptureEventRow(
              id: eventId,
              sourceKind: m.sourceKind.code,
              sourceApp: m.sourceApp,
              sender: m.sender,
              deliveryKey: m.deliveryKey,
              receivedAt: m.receivedAt,
              title: m.title,
              body: m.body,
              bodyHash: hash,
              parseStatus: parsed.code,
              parseJson: switch (parsed) {
                Parsed(:final payment) => jsonEncode(payment.toJson()),
                NotAPayment(:final reason) => jsonEncode({'reason': reason.code}),
                Ambiguous(:final reason) => jsonEncode({'reason': reason}),
                NoMatch() => null,
              },
            ),
            mode: InsertMode.insertOrIgnore,
          );
      if (inserted == 0 || !await _exists(eventId)) {
        dup++;
        continue;
      }
      stored++;
      if (parsed is! Parsed) {
        if (parsed is NotAPayment) {
          notPay++;
        } else {
          unread++;
        }
        continue;
      }
      final ev = Evidence(eventId: eventId, sourceKind: m.sourceKind, paymentKey: '', payment: parsed.payment);
      final payment = parsed.payment;
      if (payment.reference != null && !items.values.any((item) => item.keys.contains(paymentKey(payment)))) {
        final known = await _itemByKey(paymentKey(payment));
        if (known != null) items[known.id] = known;
      }
      final decision = CaptureMatcher.decide(ev, items.values.toList(), resolver);
      final (itemId, key) = switch (decision) {
        SameItem(:final itemId, :final paymentKey) => (itemId, paymentKey),
        MergeInto(:final itemId, :final paymentKey) => (itemId, paymentKey),
        NewItem(:final paymentKey) => (null, paymentKey),
      };
      final withKey = Evidence(eventId: eventId, sourceKind: m.sourceKind, paymentKey: key, payment: parsed.payment);
      String target;
      if (itemId != null) {
        target = itemId;
        final i = items[itemId]!;
        items[itemId] = i.copyWith(evidence: [...i.evidence, withKey], updatedAt: now, revision: i.revision + 1);
        if (decision is MergeInto) merged++;
      } else {
        final known = await _itemByKey(key);
        if (known != null) {
          items[known.id] = known.copyWith(
            evidence: [...known.evidence, withKey],
            updatedAt: now,
            revision: known.revision + 1,
          );
          touched.add(known.id);
          await _linkEvent(eventId, known.id);
          continue;
        }
        final dismissed = cfg.dismissed.contains(hashedKey(key));
        final id = target = _ids();
        items[id] = CaptureItem(
          id: id,
          paymentKey: key,
          state: dismissed ? ItemState.dismissed : ItemState.open,
          evidence: [withKey],
          match: MatchInfo(duplicateOf: decision is NewItem ? decision.duplicateOf : null),
          createdAt: now,
          updatedAt: now,
        );
        created++;
      }
      touched.add(target);
      await _linkEvent(eventId, target);
    }

    for (final id in touched) {
      final i = items[id]!;
      final match = CaptureMatcher.assess(i, items.values.toList(), ledger.txs, resolver, capturedTxIds: captured);
      final assessed = i.copyWith(match: match);
      items[id] = assessed;
      await _writeItem(assessed);
    }
    return IntakeResult(
      stored: stored,
      duplicates: dup,
      newItems: created,
      merged: merged,
      notPayments: notPay,
      unread: unread,
    );
  }

  /// Reads retained "Couldn't read" messages from [sourceId] again (after a taught format is saved).
  /// Each is replaced by a fresh reading in one transaction; a message still unreadable stays unread.
  Future<IntakeResult> rereadUnread(String sourceId, {required int expectedGeneration}) =>
      _mutate(expectedGeneration, () async {
        final source = (await config()).customSources[sourceId];
        if (source == null) return const IntakeResult();
        final rows =
            await (db.select(db.captureEvents)..where(
                  (e) => e.parseStatus.isIn(const ['no_match', 'ambiguous']) & e.itemId.isNull() & e.body.isNotNull(),
                ))
                .get();
        final messages = <(String, CaptureMessage)>[
          for (final r in rows)
            if (_messageOf(r) case final m? when customSourceFor(m, [source]) != null) (r.id, m),
        ];
        if (messages.isEmpty) return const IntakeResult();
        await (db.delete(db.captureEvents)..where((e) => e.id.isIn([for (final m in messages) m.$1]))).go();
        return _intake([for (final m in messages) m.$2]);
      });

  static CaptureMessage? _messageOf(CaptureEventRow r) {
    final body = r.body;
    if (body == null) return null;
    return CaptureMessage(
      sourceKind: CaptureSourceKind.fromCode(r.sourceKind),
      sourceApp: r.sourceApp,
      sender: r.sender,
      title: r.title,
      body: body,
      receivedAt: r.receivedAt,
      deliveryKey: r.deliveryKey,
    );
  }

  /// The unread event as a message, for the Teach screen. Null when it is gone or its text was cleared.
  Future<CaptureMessage?> unreadMessage(String eventId) async {
    final row = await (db.select(db.captureEvents)..where((e) => e.id.equals(eventId))).getSingleOrNull();
    if (row == null || row.itemId != null || !const {'no_match', 'ambiguous'}.contains(row.parseStatus)) return null;
    return _messageOf(row);
  }

  /// "Not a payment" on a "Couldn't read" message: it leaves the unread list and Home's count.
  Future<void> markNotPayment(String eventId, {required int expectedGeneration}) => _mutate(
    expectedGeneration,
    () =>
        (db.update(db.captureEvents)..where(
              (e) => e.id.equals(eventId) & e.itemId.isNull() & e.parseStatus.isIn(const ['no_match', 'ambiguous']),
            ))
            .write(
              CaptureEventsCompanion(
                parseStatus: const Value('not_payment'),
                parseJson: Value(jsonEncode({'reason': NotPaymentReason.markedByYou.code})),
              ),
            ),
  );

  Future<bool> _exists(String eventId) async =>
      await (db.select(db.captureEvents)..where((e) => e.id.equals(eventId))).getSingleOrNull() != null;

  Future<void> _linkEvent(String eventId, String itemId) => (db.update(
    db.captureEvents,
  )..where((e) => e.id.equals(eventId))).write(CaptureEventsCompanion(itemId: Value(itemId)));

  // ---- review actions on capture's own state ----

  Future<void> resolveDuplicate(
    CaptureItem expected, {
    required bool merge,
    required int expectedGeneration,
  }) => _mutate(expectedGeneration, () async {
    final current = await _item(expected.id);
    final targetId = current?.match.duplicateOf;
    if (current == null ||
        current.state != ItemState.open ||
        current.revision != expected.revision ||
        targetId == null) {
      throw StateError('This item changed. Refresh and try again.');
    }

    if (merge) {
      final target = await _item(targetId);
      final ledger = await OrbitDao(db).snapshot();
      final resolver = AccountResolver(await config(), ledger.accounts);
      if (target == null ||
          target.sources.intersection(current.sources).isNotEmpty ||
          !CaptureMatcher.isPossibleDuplicate(current.payment, target, resolver)) {
        throw StateError('The other payment changed. Refresh or keep both payments.');
      }
      await _writeItem(
        target.copyWith(
          evidence: [...target.evidence, ...current.evidence],
          updatedAt: _clock(),
          revision: target.revision + 1,
        ),
      );
      await (db.update(
        db.captureEvents,
      )..where((event) => event.itemId.equals(current.id))).write(CaptureEventsCompanion(itemId: Value(target.id)));
      await (db.delete(db.captureItems)..where((item) => item.id.equals(current.id))).go();
    } else {
      await _writeItem(current.copyWith(match: MatchInfo.none, updatedAt: _clock(), revision: current.revision + 1));
    }
    await _reassess();
  });

  /// Dismiss: the item stays dismissed and its keys are remembered (hashed, in backups) so a re-scan of
  /// the same messages stays quiet (PLAN 8.5).
  Future<void> dismiss(String itemId, {required int expectedRevision, required int expectedGeneration}) =>
      _mutate(expectedGeneration, () async {
        final item = await _item(itemId);
        if (item == null || item.revision != expectedRevision) {
          throw StateError('This item changed. Reload before dismissing.');
        }
        await _writeItem(item.copyWith(state: ItemState.dismissed, updatedAt: _clock(), revision: item.revision + 1));
        for (final k in item.keys) {
          final h = hashedKey(k);
          await _putRecord(CaptureCodec.dismissedKey(h), CaptureCodec.encodeDismissed(h));
        }
      });

  /// Re-checks every open item: account mapping, typed-entry candidates, transfer pairing. Run when the
  /// dataset generation changes (restore), when the inbox opens and after a mapping change.
  Future<void> reassess({required int expectedGeneration, CapturePassGuard? canProcess}) async {
    await _mutateWhile(expectedGeneration, canProcess, _reassess);
  }

  Future<void> _reassess() async {
    final cfg = await config();
    final ledger = await OrbitDao(db).snapshot();
    final resolver = AccountResolver(cfg, ledger.accounts);
    final open = await _itemsWhere((t) => t.state.equals(ItemState.open.code));
    final links = await _captureSources();
    final captured = _linkedIds(links);
    final transfers = ledger.txs.where((tx) => tx.type == TxType.transfer && captured.contains(tx.id)).toList();
    final sides = transfers.isEmpty ? const <String, Set<_CaptureSide?>>{} : await _linkedSides(links);
    for (final i in open) {
      final stillClaimed = {...captured};
      for (final tx in transfers) {
        if (_onlyOppositeSide(sides[tx.id], tx, i)) stillClaimed.remove(tx.id);
      }
      final m = CaptureMatcher.assess(i, open, ledger.txs, resolver, capturedTxIds: stillClaimed);
      if (m != i.match) await _writeItem(i.copyWith(match: m, updatedAt: _clock(), revision: i.revision + 1));
    }
  }

  /// Closes an open item whose payment is already in the ledger (approve got AlreadySaved). Own boundary.
  Future<void> markSaved(
    String itemId, {
    required int expectedRevision,
    required int expectedGeneration,
    CapturePassGuard? canProcess,
  }) async {
    await _mutateWhile(expectedGeneration, canProcess, () async {
      final item = await _item(itemId);
      if (item == null || item.state != ItemState.open || item.revision != expectedRevision) {
        throw StateError('This item changed. Reload before saving.');
      }
      await _writeItem(item.copyWith(state: ItemState.saved, updatedAt: _clock(), revision: item.revision + 1));
    });
  }

  /// Marks an open item saved, inside the CALLER's transaction (the editor prefill's `onSaved` step runs within
  /// `store.atomic`, which already holds the mutation boundary, so this does not take it again). False when the
  /// item is gone or no longer open.
  /// [auto]: saved by a trusted rule, so it is listed under "Saved automatically".
  Future<bool> markSavedInTransaction(String itemId, {bool auto = false}) async {
    final item = await _item(itemId);
    if (item == null || item.state != ItemState.open || item.match.duplicateOf != null) return false;
    final state = auto ? ItemState.autoSaved : ItemState.saved;
    await _writeItem(item.copyWith(state: state, updatedAt: _clock(), revision: item.revision + 1));
    return true;
  }

  // ---- retention (D1) ----

  /// Clears message text of events whose item was resolved (saved, saved automatically, dismissed or ignored)
  /// more than [days] ago, and of events that never became an item. Hash and parsed fields are kept, so a
  /// re-delivered message is still recognised. Runs after every capture pass (`CaptureApprovals.autoSave`).
  Future<int> applyRetention({
    required int expectedGeneration,
    int? days,
    CapturePassGuard? canProcess,
  }) async =>
      await _mutateWhile(expectedGeneration, canProcess, () async {
        final keep = days ?? (await config()).settings.retentionDays;
        final cutoff = _clock() - keep * 24 * 60 * 60 * 1000;
        final resolved =
            await (db.select(db.captureItems)
                  ..where((t) => t.state.equals(ItemState.open.code).not() & t.updatedAt.isSmallerThanValue(cutoff)))
                .map((r) => r.id)
                .get();
        final q = db.update(db.captureEvents)
          ..where(
            (e) =>
                (e.body.isNotNull() | e.title.isNotNull()) &
                e.receivedAt.isSmallerThanValue(cutoff) &
                (e.itemId.isNull() | e.itemId.isIn(resolved)),
          );
        return q.write(const CaptureEventsCompanion(body: Value(null), title: Value(null)));
      }) ??
      0;

  /// "Delete all capture text now": clears every stored body and title.
  Future<int> clearAllText({required int expectedGeneration}) => _mutate(
    expectedGeneration,
    () => db.update(db.captureEvents).write(const CaptureEventsCompanion(body: Value(null), title: Value(null))),
  );

  // ---- reads ----

  Future<List<CaptureItem>> openItems() async =>
      (await _itemsWhere((t) => t.state.equals(ItemState.open.code)))
        ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

  Future<CaptureItem?> item(String id) => _item(id);

  /// A previously saved payment within the transfer review window.
  Future<List<CaptureItem>> savedNear(int first, {int? last}) => _itemsWhere(
    (t) =>
        t.state.isIn([ItemState.saved.code, ItemState.autoSaved.code]) &
        t.occurredAt.isBetweenValues(first - mergeWindowMs, (last ?? first) + mergeWindowMs),
  );

  Future<Set<String>> entriesLinkedTo(CaptureItem item) async => _linkedIds(
    await (db.select(db.entrySources)..where((t) => t.kind.equals('capture') & t.externalId.isIn(item.keys))).get(),
  );

  /// Whether prior Capture links for this transfer identify only the opposite side.
  Future<bool> hasOppositeTransferLink(Tx transfer, CaptureItem current) async {
    final links = (await _captureSources()).where((link) => _entryIds(link).contains(transfer.id)).toList();
    return _onlyOppositeSide((await _linkedSides(links))[transfer.id], transfer, current);
  }

  Future<List<EntrySourceRow>> _captureSources() =>
      (db.select(db.entrySources)..where((row) => row.kind.equals('capture'))).get();

  Set<String> _linkedIds(List<EntrySourceRow> links) => {for (final link in links) ..._entryIds(link)};

  List<String> _entryIds(EntrySourceRow link) => (jsonDecode(link.txIds) as List).cast<String>();

  Future<Map<String, Set<_CaptureSide?>>> _linkedSides(List<EntrySourceRow> links) async {
    if (links.isEmpty) return {};
    final keys = links.map((link) => link.externalId);
    final items = await _itemsWhere((t) => t.paymentKey.isIn(keys));
    final byKey = {
      for (final item in items)
        for (final key in item.keys) key: (item.payment.direction, item.match.accountId),
    };
    final sides = <String, Set<_CaptureSide?>>{};
    for (final link in links) {
      for (final txId in _entryIds(link)) {
        (sides[txId] ??= {}).add(byKey[link.externalId]);
      }
    }
    return sides;
  }

  bool _onlyOppositeSide(Set<_CaptureSide?>? sides, Tx transfer, CaptureItem item) {
    final opposite = item.payment.direction == PaymentDirection.debit
        ? (PaymentDirection.credit, transfer.toAccountId)
        : (PaymentDirection.debit, transfer.accountId);
    return sides != null && sides.length == 1 && sides.single == opposite;
  }

  /// One ledger entry (read only), for example the purchase a refund belongs to.
  Future<Tx?> tx(String id) async => (await OrbitDao(db).txsByIds([id])).firstOrNull;

  /// Entries linked to any Capture source. Read in the caller's transaction, if any.
  Future<Set<String>> capturedTxIds() async => _linkedIds(await _captureSources());

  /// Health counts. Never message text.
  /// Android 15+ hands notification listeners this text instead of sensitive content (OTPs and similar).
  /// Stored as it arrives (`no_match`); only the health count tells it apart. English system text only.
  static const androidHiddenTexts = {'Sensitive notification content hidden'};

  static bool hiddenByAndroid(CaptureEventRow e) =>
      e.parseStatus == const NoMatch().code && androidHiddenTexts.contains(e.body?.trim());

  Future<({int open, int unread, int hidden, int notPayments, int? lastReceivedAt})> health() async {
    final events = await db.select(db.captureEvents).get();
    final open = await (db.select(db.captureItems)..where((t) => t.state.equals(ItemState.open.code))).get();
    return (
      open: open.length,
      unread: events
          .where((e) => (e.parseStatus == const NoMatch().code || e.parseStatus == 'ambiguous') && !hiddenByAndroid(e))
          .length,
      hidden: events.where(hiddenByAndroid).length,
      notPayments: events.where((e) => e.parseStatus == 'not_payment').length,
      lastReceivedAt: events.isEmpty ? null : events.map((e) => e.receivedAt).reduce((a, b) => a > b ? a : b),
    );
  }

  Future<CaptureItem?> _item(String id) async {
    final r = await (db.select(db.captureItems)..where((t) => t.id.equals(id))).getSingleOrNull();
    return r == null ? null : _fromRow(r);
  }

  Future<CaptureItem?> _itemByKey(String key) async {
    final r = await (db.select(db.captureItems)..where((t) => t.paymentKey.equals(key))).getSingleOrNull();
    return r == null ? null : _fromRow(r);
  }

  Future<List<CaptureItem>> _itemsWhere(Expression<bool> Function(CaptureItems) where) async => [
    for (final r in await (db.select(db.captureItems)..where(where)).get()) _fromRow(r),
  ];

  static CaptureItem _fromRow(CaptureItemRow r) => CaptureItem(
    id: r.id,
    paymentKey: r.paymentKey,
    state: ItemState.fromCode(r.state),
    evidence: CaptureItem.evidenceFromJson(r.proposalJson),
    match: MatchInfo.fromJson((jsonDecode(r.matchJson) as Map).cast<String, Object?>()),
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
    revision: r.revision,
  );

  Future<void> _writeItem(CaptureItem i) => db
      .into(db.captureItems)
      .insertOnConflictUpdate(
        CaptureItemRow(
          id: i.id,
          paymentKey: i.paymentKey,
          state: i.state.code,
          proposalJson: i.proposalJson,
          matchJson: i.matchJson,
          occurredAt: i.occurredAt,
          createdAt: i.createdAt,
          updatedAt: i.updatedAt,
          revision: i.revision,
        ),
      );
}
