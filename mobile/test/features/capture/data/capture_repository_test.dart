// Synthetic messages only; in-memory database and a fake native bridge. No device.
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/data/payment_key.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const _t = 1767225600000;
const _min = 60000;
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');

CaptureMessage sms(String body, {int at = _t, String key = 's1'}) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: 'VM-HDFCBK',
  body: body,
  receivedAt: at,
  deliveryKey: key,
);
CaptureMessage gpayNote(String body, {int at = _t, String key = 'n1'}) => CaptureMessage(
  sourceKind: CaptureSourceKind.notification,
  sourceApp: 'com.google.android.apps.nbu.paisa.user',
  body: body,
  receivedAt: at,
  deliveryKey: key,
);

const lunchSms = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';

class FakeBridge implements CaptureBridge {
  final queue = <QueuedMessage>[];
  final acked = <int>[];
  bool failAck = false;
  @override
  Future<List<QueuedMessage>> drain(int max) async => queue.take(max).toList();
  @override
  Future<void> ack(List<int> ids) async {
    if (failAck) throw StateError('process died');
    acked.addAll(ids);
    queue.removeWhere((q) => ids.contains(q.queueId));
  }

  @override
  Future<CaptureStatus> status() async => const CaptureStatus();
  @override
  Future<void> openAccessSettings() async {}
  @override
  Future<void> setSources(Set<String> packages) async {}
  @override
  Future<Set<String>> installedSources(Set<String> packages) async => const {};
  @override
  Future<void> clearQueue() async => queue.clear();
  @override
  Stream<void> get arrivals => const Stream.empty();
  @override
  Future<void> requestSmsPermission() async {}
  @override
  Future<void> setSmsSenders(Set<String> codes) async {}
  @override
  Future<List<CaptureMessage>> scanSms(int from, int to, Set<String> codes) async => const [];
}

void main() {
  late OrbitDatabase db;
  late ValueNotifier<int> generation;
  late CaptureRepository repo;
  var now = _t + 5 * _min;
  var n = 0;

  setUp(() async {
    db = OrbitDatabase(NativeDatabase.memory());
    generation = ValueNotifier(0);
    now = _t + 5 * _min;
    n = 0;
    repo = CaptureRepository(db, RestoreMutationBoundary(), generation, clock: () => now, ids: () => 'id${n++}');
    final dao = OrbitDao(db);
    await dao.upsertCategory(
      const Category(
        id: 'food',
        name: 'Food',
        type: TxType.expense,
        parentId: null,
        sortOrder: 0,
        archived: false,
      ),
    );
    await dao.upsertGroup(const AccountGroup(id: 'g', name: 'Synthetic', kind: GroupKind.bank, sortOrder: 0));
    await dao.upsertAccount(
      const Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0),
    );
  });
  tearDown(() => db.close());

  test('intake stores, parses and creates one item; the same message again is a duplicate', () async {
    final r = await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    expect((r.stored, r.newItems), (1, 1));
    final again = await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    expect((again.stored, again.duplicates), (0, 1));
    final items = await repo.openItems();
    expect(items.single.payment.amount, 32000);
    expect(items.single.paymentKey, 'ref|hdfc|612345678901|debit');
    expect((await db.select(db.captureEvents).get()).single.itemId, items.single.id);
  });

  test('bank SMS and GPay with the same reference become one item with two keys', () async {
    await repo.intake([
      sms(lunchSms),
      gpayNote('You paid ₹320.00 to CAFE AROMA. UPI Ref No 612345678901', at: _t + 20000),
    ], expectedGeneration: 0);
    final item = (await repo.openItems()).single;
    expect(item.evidence, hasLength(2));
    expect(item.keys, {'ref|hdfc|612345678901|debit', 'ref|gpay|612345678901|debit'});
  });

  test('not-a-payment and unreadable messages are stored without an item', () async {
    final r = await repo.intake([
      sms('Your OTP for txn of Rs 450.00 is 123456. Do not share', key: 'a'),
      sms('Thank you for banking with us', key: 'b'),
    ], expectedGeneration: 0);
    expect((r.stored, r.notPayments, r.unread, r.newItems), (2, 1, 1, 0));
    final h = await repo.health();
    expect((h.open, h.unread, h.notPayments), (0, 1, 1));
  });

  test(
    'a notification Android redacted (Android 16 OTP) counts as hidden, not unreadable; stored as it arrived',
    () async {
      final r = await repo.intake([
        gpayNote('Sensitive notification content hidden', key: 'h'),
        sms('Thank you for banking with us', key: 'b'),
      ], expectedGeneration: 0);
      expect((r.stored, r.unread, r.newItems), (2, 2, 0));
      final h = await repo.health();
      expect((h.unread, h.hidden, h.notPayments), (1, 1, 0));
      final rows = await db.select(db.captureEvents).get();
      expect(rows.where((e) => e.body == 'Sensitive notification content hidden').single.parseStatus, 'no_match');
    },
  );

  test('drain is idempotent across a crash between insert and ack', () async {
    final bridge = FakeBridge()
      ..queue.add(QueuedMessage(1, sms(lunchSms)))
      ..failAck = true;
    await expectLater(repo.drainAndProcess(bridge), throwsStateError);
    bridge.failAck = false;
    final r = await repo.drainAndProcess(bridge);
    expect((r.stored, r.duplicates), (0, 1));
    expect(bridge.acked, [1]);
    expect(await repo.openItems(), hasLength(1));
  });

  test('a pause during the intake transaction rolls back and leaves the native row waiting', () async {
    var active = true;
    final guarded = CaptureRepository(
      db,
      RestoreMutationBoundary(),
      generation,
      clock: () => now,
      ids: () {
        active = false;
        return 'cancelled${n++}';
      },
    );
    final bridge = FakeBridge()..queue.add(QueuedMessage(1, sms(lunchSms)));
    final stopped = await guarded.drainAndProcess(bridge, canProcess: () => active);
    expect(stopped.stored, 0);
    expect(await db.select(db.captureEvents).get(), isEmpty);
    expect(await guarded.openItems(), isEmpty);
    expect(bridge.acked, isEmpty);
    expect(bridge.queue, hasLength(1));

    expect((await repo.drainAndProcess(bridge)).stored, 1);
    expect(bridge.acked, [1]);
  });

  test('mapping re-checks candidates and skips an opening balance with the same amount', () async {
    const typed = Tx(
      id: 'lunch',
      type: TxType.expense,
      date: _t - 60 * _min,
      accountId: 'bank',
      amount: 32000,
      categoryId: 'food',
      createdAt: _t,
      updatedAt: _t,
    );
    final dao = OrbitDao(db);
    await dao.upsertTx(typed);
    await dao.upsertTx(
      typed.copyWith(id: 'opening', categoryId: SystemCategories.openingExpense),
      origin: CategoryWriteOrigin.balanceAdjustment,
    );
    await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    expect((await repo.openItems()).single.match.warnings, {MatchWarning.noAccount});
    await repo.mapAccount(_bank, 'bank', expectedGeneration: 0);
    final m = (await repo.openItems()).single.match;
    expect(m.accountId, 'bank');
    expect(m.typedCandidates, ['lunch']);
  });

  test('remapping moves open items only and leaves a saved entry and its item untouched', () async {
    final dao = OrbitDao(db);
    await dao.upsertAccount(
      const Account(id: 'card', name: 'Card', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1),
    );
    const saved = Tx(
      id: 'saved',
      type: TxType.expense,
      date: _t,
      accountId: 'bank',
      amount: 32000,
      categoryId: 'food',
      createdAt: _t,
      updatedAt: _t,
    );
    await dao.upsertTx(saved);
    await repo.mapAccount(_bank, 'bank', expectedGeneration: 0);
    await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    final first = (await repo.openItems()).single;
    await repo.markSaved(first.id, expectedRevision: first.revision, expectedGeneration: 0);
    await repo.intake([
      sms(lunchSms.replaceFirst('612345678901', '612345678902'), at: _t + 5 * _min, key: 's2'),
    ], expectedGeneration: 0);
    expect((await repo.openItems()).single.match.accountId, 'bank');

    await repo.mapAccount(_bank, 'card', expectedGeneration: 0);
    expect((await repo.openItems()).single.match.accountId, 'card');
    expect((await repo.item(first.id))!.state, ItemState.saved);
    expect((await dao.snapshot()).txs.singleWhere((t) => t.id == 'saved'), saved);

    await repo.unmapAccount(_bank, expectedGeneration: 0);
    expect((await repo.openItems()).single.match.warnings, contains(MatchWarning.noAccount));
    expect((await dao.snapshot()).txs.singleWhere((t) => t.id == 'saved'), saved);
  });

  test('dismiss remembers hashed keys; a re-scan of the same message stays quiet', () async {
    await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    final item = (await repo.openItems()).single;
    await repo.dismiss(item.id, expectedRevision: item.revision, expectedGeneration: 0);
    expect(await repo.openItems(), isEmpty);
    expect((await repo.config()).dismissed, {hashedKey('ref|hdfc|612345678901|debit')});
    // Local rows are gone (new phone / restore); the settings travelled.
    await db.delete(db.captureEvents).go();
    await db.delete(db.captureItems).go();
    await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    expect(await repo.openItems(), isEmpty);
    expect((await db.select(db.captureItems).get()).single.state, ItemState.dismissed.code);
  });

  test('a stale revision or replaced dataset refuses the write', () async {
    await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    final item = (await repo.openItems()).single;
    await expectLater(
      repo.dismiss(item.id, expectedRevision: item.revision + 1, expectedGeneration: 0),
      throwsStateError,
    );
    generation.value = 1;
    await expectLater(repo.dismiss(item.id, expectedRevision: item.revision, expectedGeneration: 0), throwsStateError);
    await expectLater(repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: 0), throwsStateError);
  });

  test('retention clears text of resolved and non-payment messages only, keeping hash and parse', () async {
    await repo.intake([
      sms(lunchSms),
      sms('Your OTP for txn of Rs 450.00 is 123456', key: 'otp'),
      sms('Rs.180.00 spent on HDFC Bank Card x4321 at CAFE', key: 'c', at: _t + _min),
    ], expectedGeneration: 0);
    final lunch = (await repo.openItems()).firstWhere((i) => i.payment.amount == 32000);
    await repo.dismiss(lunch.id, expectedRevision: lunch.revision, expectedGeneration: 0);
    now = _t + 31 * 24 * 60 * _min;
    final cleared = await repo.applyRetention(expectedGeneration: 0);
    expect(cleared, 2);
    final rows = await db.select(db.captureEvents).get();
    expect(rows.where((r) => r.body != null).single.deliveryKey, 'c');
    expect(rows.every((r) => r.bodyHash.isNotEmpty && r.parseStatus.isNotEmpty), isTrue);
  });

  test('delete all capture text', () async {
    await repo.intake([sms(lunchSms)], expectedGeneration: 0);
    expect(await repo.clearAllText(expectedGeneration: 0), 1);
    expect((await db.select(db.captureEvents).get()).single.body, isNull);
  });

  test('settings round trip through the repository', () async {
    await repo.saveSettings(const CaptureSettings(enabled: true, sources: {'hdfc'}), expectedGeneration: 0);
    expect((await repo.config()).settings, const CaptureSettings(enabled: true, sources: {'hdfc'}));
  });
}
