import 'dart:convert';
import 'dart:typed_data';

import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/backup.dart' show JournalCipher, KeystoreJournalCipher;
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/sources_review.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_client.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';

/// The owner's Splitwise API key and the sync cursor (PLAN §5.3, D1 = A). Device only: a settings file of its own,
/// never the database and never an Orbit backup (Android backup is off for the app). The key is stored only as
/// Keystore AES-GCM ciphertext under alias `orbit_splitwise_key`.
class SplitwiseKeyStore {
  SplitwiseKeyStore(this.prefs, this.cipher);
  static const file = 'orbit_splitwise', alias = 'orbit_splitwise_key';
  static const _key = 'key',
      _cursor = 'cursor',
      _cursorFor = 'cursor_for',
      _total = 'total',
      _totalCurrency = 'total_currency',
      _syncedAt = 'synced_at';
  final KeyValueStore prefs;
  final JournalCipher cipher;

  Future<bool> hasKey() async => (await prefs.getString(_key)) != null;

  /// Saves [apiKey] encrypted. Changing the key also drops the cursor (it may be another Splitwise user).
  Future<void> save(String apiKey) async {
    final sealed = await cipher.seal(Uint8List.fromList(utf8.encode(apiKey)));
    await prefs.write({
      _key: base64Encode(sealed),
      _cursor: null,
      _cursorFor: null,
      _total: null,
      _totalCurrency: null,
      _syncedAt: null,
    });
  }

  Future<String?> load() async {
    final text = await prefs.getString(_key);
    if (text == null) return null;
    return utf8.decode(await cipher.open(base64Decode(text)));
  }

  Future<void> clear() =>
      prefs.write({_key: null, _cursor: null, _cursorFor: null, _total: null, _totalCurrency: null, _syncedAt: null});

  /// When the last successful sync finished (epoch ms), or null. For the Home card's freshness line.
  Future<int?> syncedAt() async => int.tryParse(await prefs.getString(_syncedAt) ?? '');
  Future<void> saveSyncedAt(int epochMs) => prefs.write({_syncedAt: '$epochMs'});

  /// D4 "Splitwise says ₹Y": your overall Splitwise balance in [currency] from the last sync (positive = owed to
  /// you), or null when never synced or the currency differs.
  Future<int?> remoteBalance(String currency) async =>
      await prefs.getString(_totalCurrency) == currency ? int.tryParse(await prefs.getString(_total) ?? '') : null;

  Future<void> saveRemoteBalance(String currency, int amount) =>
      prefs.write({_total: '$amount', _totalCurrency: currency});

  /// The cursor, only when it was saved against the same review history ([fingerprint]). After a restore the
  /// stored review items differ, so the next sync compares everything again (PLAN §5.3 / §5.5).
  Future<String?> cursor(String fingerprint) async =>
      await prefs.getString(_cursorFor) == fingerprint ? prefs.getString(_cursor) : null;

  Future<void> saveCursor(String? cursor, String fingerprint) =>
      prefs.write({_cursor: cursor, _cursorFor: cursor == null ? null : fingerprint});
}

/// Stable fingerprint of the Splitwise review history: FNV-1a 64 over the sorted review item ids. Accept / skip do
/// not change it; a sync that adds items does; a restore to older data does.
String splitwiseHistoryFingerprint(SourcesSnapshot s) {
  final ids = [for (final r in s.reviews) r.id]..sort();
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16), mask = (BigInt.one << 64) - BigInt.one;
  for (final b in utf8.encode(ids.join('\n'))) {
    h = ((h ^ BigInt.from(b)) * prime) & mask;
  }
  return '${ids.length}:${h.toRadixString(16)}';
}

/// Sum of every friend's balance in [currency] from `get_friends` (positive = they owe you), or null when a
/// balance cannot be read exactly.
int? splitwiseFriendsBalance(Map<String, dynamic> friends, String currency) {
  var total = 0;
  try {
    for (final f in (friends['friends'] as List? ?? const [])) {
      for (final b in ((f as Map)['balance'] as List? ?? const [])) {
        final m = b as Map;
        if (m['currency_code'] == currency) total += SplitwiseParser.minor(m['amount'] as String, currency);
      }
    }
  } on Object {
    return null;
  }
  return total;
}

/// What "Sync now" did. [message] is set when nothing was recorded.
class SplitwiseSyncResult {
  const SplitwiseSyncResult({this.message, this.added = 0, this.problems = 0});
  final String? message;
  final int added, problems;
  bool get ok => message == null;
}

/// "Sync now" (D2: only on the owner's tap): key → fetch → parser → review list. Nothing reaches the ledger here;
/// every change waits in the review list. The cursor moves only after the review items are stored.
class SplitwiseSync {
  SplitwiseSync({required this.keys, required this.client, int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);
  final int Function() _clock;
  final SplitwiseKeyStore keys;
  final SplitwiseClient client;

  static final _instances = Expando<SplitwiseSync>();

  /// The app's instance: Keystore cipher, own settings file and the real `dart:io` transport.
  static SplitwiseSync of(OrbitRuntime runtime) => _instances[runtime] ??= SplitwiseSync(
    keys: SplitwiseKeyStore(
      SharedPrefsFile(SplitwiseKeyStore.file),
      const KeystoreJournalCipher(SplitwiseKeyStore.alias),
    ),
    client: SplitwiseClient(IoSplitwiseTransport()),
  );

  /// Tests: a fake transport and an in-memory settings file.
  static void install(OrbitRuntime runtime, SplitwiseSync sync) => _instances[runtime] = sync;

  static Future<String?> _accountCurrency(LedgerStore store, SourcesSnapshot s) async {
    final id = s.accountOf(SourceKind.splitwise);
    final accounts = await store.runtime.boundary.read(() => OrbitDao(store.runtime.db).allAccounts());
    for (final a in accounts) {
      if (a.id == id && !a.deleted) return a.currency;
    }
    return null;
  }

  static const noKey = 'Save your Splitwise API key first.';
  static const keyUnreadable = 'The saved Splitwise key cannot be read on this phone. Save it again.';

  Future<SplitwiseSyncResult> syncNow(LedgerStore store, int expectedDatasetGeneration) async {
    final String? apiKey;
    try {
      apiKey = await keys.load();
    } on Object {
      return const SplitwiseSyncResult(message: keyUnreadable);
    }
    if (apiKey == null) return const SplitwiseSyncResult(message: noKey);
    final repo = SourcesRepository(store);
    final before = await repo.load();
    if (before.accountOf(SourceKind.splitwise) == null) {
      return const SplitwiseSyncResult(message: SourcesReview.noAccountMessage);
    }
    final cursor = await keys.cursor(splitwiseHistoryFingerprint(before));
    final SplitwiseFetch fetched;
    try {
      fetched = await client.fetch(apiKey, updatedAfter: cursor);
    } on SplitwiseFetchError catch (e) {
      return SplitwiseSyncResult(message: e.message);
    }
    final SplitwiseRead read;
    try {
      read = SplitwiseParser.read(
        currentUser: fetched.currentUser,
        groups: fetched.groups,
        friends: fetched.friends,
        expensePages: fetched.expensePages,
        knownExpenseIds: {
          for (final b in before.bills)
            if (b.source == SourceKind.splitwise) b.externalId,
        },
      );
    } on FormatException {
      return SplitwiseSyncResult(message: SplitwiseFetchError.unexpected.message);
    }
    final (refused, added) = await SourcesReview(repo).recordSync(expectedDatasetGeneration, read);
    if (refused != null) return SplitwiseSyncResult(message: refused);
    final currency = await _accountCurrency(store, before);
    final total = currency == null ? null : splitwiseFriendsBalance(fetched.friends, currency);
    if (total != null) await keys.saveRemoteBalance(currency!, total);
    // A bad expense is reported, never skipped silently: keep the cursor where it was so it is read again.
    if (read.problems.isEmpty) {
      await keys.saveCursor(fetched.newestUpdate ?? cursor, splitwiseHistoryFingerprint(await repo.load()));
    }
    await keys.saveSyncedAt(_clock());
    return SplitwiseSyncResult(added: added, problems: read.problems.length);
  }
}
