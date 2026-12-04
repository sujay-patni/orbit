// Synthetic sources and messages only (fictional "XYZ Bank", sender XYZBNK). In-memory database, fake bridge.
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_reads.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/data/sms_history_scan.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/taught_pattern.dart' show TaughtField;
import 'package:orbit/features/capture/domain/parse/teach_selection.dart';
import 'package:orbit/features/capture/presentation/capture_find_sources_screen.dart' show rankCaptureApps;
import 'package:orbit/shared/ledger/domain/models.dart';

/// Recent, so the 30-day retention window used by the unread list keeps these messages.
final _t = DateTime.now().millisecondsSinceEpoch - 60 * 60000;
const _min = 60000;

const _sms = CaptureSource(id: 'xyz', kind: CaptureSourceKind.sms, code: 'XYZBNK', label: 'XYZ Bank', createdAt: 1);
const _app = CaptureSource(
  id: 'wallet',
  kind: CaptureSourceKind.notification,
  code: 'com.example.wallet',
  label: 'Example Wallet',
  createdAt: 2,
);

const _readable = 'Rs.250.00 debited from A/c XX1234 to VPA shop@ybl on 02-01-26. UPI Ref 612345678901';
const _odd = 'XYZ Bank: INR 250.00 moved out of acct ending 1234 towards shop@ybl. Code ABC12345';
const _oddVariant = 'XYZ Bank: INR 99.50 moved out of acct ending 9876 towards cafe@okaxis. Code ZZZ98765';

CaptureMessage sms(String body, {String sender = 'VM-XYZBNK-S', int? at, String key = 's1'}) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: sender,
  body: body,
  receivedAt: at ?? _t,
  deliveryKey: key,
);

class _Bridge extends NoCaptureBridge {
  Set<String>? packages, senders;
  @override
  Future<void> setSources(Set<String> packages) async => this.packages = packages;
  @override
  Future<void> setSmsSenders(Set<String> codes) async => senders = codes;
}

/// The person's taps on [_odd]: amount, account, merchant and reference.
TeachSelection _taught() {
  var s = const TeachSelection(_odd);
  TeachToken at(String text) => s.tokens.firstWhere((t) => t.text == text);
  s = s.tap(at('250.00'), TeachMode.amount);
  s = s.tap(at('1234'), TeachMode.account);
  s = s.tap(at('shop@ybl.'), TeachMode.merchant);
  return s.tap(at('ABC12345'), TeachMode.reference);
}

void main() {
  late OrbitDatabase db;
  late CaptureRepository repo;
  var n = 0;

  setUp(() async {
    db = OrbitDatabase(NativeDatabase.memory());
    n = 0;
    repo = CaptureRepository(db, RestoreMutationBoundary(), ValueNotifier(0), clock: () => _t, ids: () => 'id${n++}');
    final dao = OrbitDao(db);
    await dao.upsertCurrency(const Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true));
    await dao.upsertGroup(const AccountGroup(id: 'g', name: 'Synthetic', kind: GroupKind.bank, sortOrder: 0));
    await dao.upsertAccount(
      const Account(id: 'bank', name: 'XYZ savings', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0),
    );
    await repo.saveSettings(
      const CaptureSettings(enabled: true, smsEnabled: true, sources: {'hdfc'}),
      expectedGeneration: 0,
    );
  });
  tearDown(() => db.close());

  group('native allowlists', () {
    test('custom SMS senders and apps join the providers, only while capture (and SMS) is on', () async {
      await repo.saveSource(_sms, expectedGeneration: 0);
      await repo.saveSource(_app, expectedGeneration: 0);
      final bridge = _Bridge();
      await repo.syncNativeSources(bridge);
      expect(bridge.senders, containsAll(['XYZBNK', 'HDFCBK']));
      expect(bridge.packages, containsAll(['com.example.wallet', 'com.hdfcbank.android.now']));
      await repo.saveSettings(const CaptureSettings(enabled: true, sources: {'hdfc'}), expectedGeneration: 0);
      await repo.syncNativeSources(bridge);
      expect(bridge.senders, isEmpty);
      expect(bridge.packages, contains('com.example.wallet'));
      await repo.saveSettings(const CaptureSettings(), expectedGeneration: 0);
      await repo.syncNativeSources(bridge);
      expect(bridge.senders, isEmpty);
      expect(bridge.packages, isEmpty);
    });

    test('the same sender cannot be added twice; removing a source removes its formats', () async {
      await repo.saveSource(_sms, expectedGeneration: 0);
      await expectLater(
        repo.saveSource(
          const CaptureSource(id: 'again', kind: CaptureSourceKind.sms, code: 'XYZBNK', label: 'Again', createdAt: 3),
          expectedGeneration: 0,
        ),
        throwsStateError,
      );
      final p = _taught().compile(direction: PaymentDirection.debit, baseCurrency: 'INR')!;
      await repo.savePattern(
        CapturePattern(
          id: 'p1',
          sourceId: 'xyz',
          tokens: p.tokenCodes,
          direction: p.direction,
          accountKind: p.accountKind,
          createdAt: 5,
        ),
        expectedGeneration: 0,
      );
      await repo.removeSource('xyz', expectedGeneration: 0);
      final c = await repo.config();
      expect(c.customSources, isEmpty);
      expect(c.patterns, isEmpty);
    });
  });

  group('intake from a custom source', () {
    test('the general reader makes a readable message an item with a custom account hint', () async {
      await repo.saveSource(_sms, expectedGeneration: 0);
      await repo.intake([sms(_readable)], expectedGeneration: 0);
      final item = (await repo.openItems()).single;
      expect(item.payment.amount, 25000);
      expect(item.payment.account?.issuer, 'custom.xyz');
      expect(item.payment.providerId, 'generic');
      const hint = AccountHint(issuer: 'custom.xyz', kind: AccountKind.bank, last4: '1234');
      await repo.mapAccount(hint, 'bank', expectedGeneration: 0);
      expect((await repo.openItems()).single.match.accountId, 'bank');
    });

    test('a built-in provider still reads its own sender first', () async {
      await repo.saveSource(
        const CaptureSource(id: 'h', kind: CaptureSourceKind.sms, code: 'HDFCBK', label: 'Mine', createdAt: 1),
        expectedGeneration: 0,
      );
      await repo.intake([
        sms('Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901', sender: 'VM-HDFCBK'),
      ], expectedGeneration: 0);
      expect((await repo.openItems()).single.payment.providerId, 'hdfc');
    });

    test('teaching one unread message reads it and every later message of that format', () async {
      await repo.saveSource(_sms, expectedGeneration: 0);
      await repo.intake([sms(_odd), sms(_oddVariant, at: _t + _min, key: 's2')], expectedGeneration: 0);
      expect(await repo.openItems(), isEmpty);
      expect(await CaptureReads(db).unreadMessages(), hasLength(2));

      final compiled = _taught().compile(direction: PaymentDirection.debit, baseCurrency: 'INR')!;
      expect(compiled.tokenCodes.join(), isNot(contains(RegExp('[0-9]'))));
      await repo.savePattern(
        CapturePattern(
          id: 'p1',
          sourceId: 'xyz',
          tokens: compiled.tokenCodes,
          direction: compiled.direction,
          accountKind: compiled.accountKind,
          createdAt: 5,
        ),
        expectedGeneration: 0,
      );
      final reread = await repo.rereadUnread('xyz', expectedGeneration: 0);
      expect(reread.newItems, 2);
      expect(await CaptureReads(db).unreadMessages(), isEmpty);
      final items = await repo.openItems();
      expect({for (final i in items) i.payment.amount}, {25000, 9950});
      expect(items.every((i) => i.payment.providerId == 'taught' && !i.payment.reviewOnly), isTrue);
      expect({for (final i in items) i.payment.counterparty}, {'shop@ybl', 'cafe@okaxis'});

      await repo.intake([
        sms(_oddVariant.replaceFirst('99.50', '42.00'), at: _t + 2 * _min, key: 's3'),
      ], expectedGeneration: 0);
      expect((await repo.openItems()).map((i) => i.payment.amount), contains(4200));
    });

    test('a taught format is skipped for a promotion and never rescues an OTP', () async {
      await repo.saveSource(_sms, expectedGeneration: 0);
      final compiled = _taught().compile(direction: PaymentDirection.debit, baseCurrency: 'INR')!;
      await repo.savePattern(
        CapturePattern(
          id: 'p1',
          sourceId: 'xyz',
          tokens: compiled.tokenCodes,
          direction: compiled.direction,
          accountKind: compiled.accountKind,
          createdAt: 5,
        ),
        expectedGeneration: 0,
      );
      await repo.intake([
        sms('Your OTP is 123456 for INR 250.00 at shop@ybl. Do not share.', key: 'otp'),
      ], expectedGeneration: 0);
      expect(await repo.openItems(), isEmpty);
    });

    test('"Not a payment" removes an unread message from the list', () async {
      await repo.saveSource(_sms, expectedGeneration: 0);
      await repo.intake([sms(_odd)], expectedGeneration: 0);
      final event = (await CaptureReads(db).unreadMessages()).single;
      expect((await repo.unreadMessage(event.id))?.text, _odd);
      await repo.markNotPayment(event.id, expectedGeneration: 0);
      expect(await CaptureReads(db).unreadMessages(), isEmpty);
      expect(await repo.unreadMessage(event.id), isNull);
      expect((await repo.health()).notPayments, 1);
    });

    test('a format cap of 20 per source', () async {
      await repo.saveSource(_sms, expectedGeneration: 0);
      final compiled = _taught().compile(direction: PaymentDirection.debit, baseCurrency: 'INR')!;
      CapturePattern p(int i) => CapturePattern(
        id: 'p$i',
        sourceId: 'xyz',
        tokens: compiled.tokenCodes,
        direction: compiled.direction,
        accountKind: compiled.accountKind,
        createdAt: i,
      );
      for (var i = 0; i < CaptureCodec.maxPatternsPerSource; i++) {
        await repo.savePattern(p(i), expectedGeneration: 0);
      }
      await expectLater(repo.savePattern(p(99), expectedGeneration: 0), throwsStateError);
    });
  });

  group('teach selection', () {
    test('account taps keep only the last digits; merchant taps extend over neighbours; tapping again clears', () {
      var s = const TeachSelection('Paid INR 180.00 on card XX4321 at BOOK HUT now');
      TeachToken at(String text) => s.tokens.firstWhere((t) => t.text == text);
      s = s.tap(at('XX4321'), TeachMode.account);
      expect(s.text.substring(s.fields[TaughtField.account]!.start, s.fields[TaughtField.account]!.end), '4321');
      s = s.tap(at('BOOK'), TeachMode.merchant).tap(at('HUT'), TeachMode.merchant);
      final merchant = s.fields[TaughtField.merchant]!;
      expect(s.text.substring(merchant.start, merchant.end), 'BOOK HUT');
      expect(
        s.compile(direction: PaymentDirection.debit, baseCurrency: 'INR'),
        isNull,
        reason: 'no amount yet',
      );
      s = s.tap(at('180.00'), TeachMode.amount);
      expect(s.compile(direction: PaymentDirection.debit, baseCurrency: 'INR'), isNotNull);
      s = s.tap(at('180.00'), TeachMode.amount);
      expect(s.fields.containsKey(TaughtField.amount), isFalse);
    });

    test('a hidden word becomes a wildcard and is not stored', () {
      var s = const TeachSelection('Dear Asha, INR 180.00 paid to Cedar Shop. Ref ABC55123');
      TeachToken at(String text) => s.tokens.firstWhere((t) => t.text == text);
      s = s.tap(at('180.00'), TeachMode.amount).tap(at('Asha'), TeachMode.hide);
      final p = s.compile(direction: PaymentDirection.debit, baseCurrency: 'INR')!;
      expect(p.tokenCodes, isNot(contains('lit:Asha')));
      expect(p.tokenCodes, contains('word'));
    });
  });

  group('discovery', () {
    test('senders are grouped and counted; built-in and added senders are left out', () {
      final found = discoverSenders(
        [
          sms(_readable),
          sms(_readable.replaceFirst('250.00', '80.00'), key: 'b'),
          sms(
            'Rs.500.00 credited to A/c XX1234 from VPA boss@ybl. UPI Ref 612345678909',
            sender: 'AD-PQRBNK',
            key: 'c',
          ),
          sms('Your OTP is 445566 for login', sender: 'AD-OTPSVC', key: 'd'),
          sms(
            'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901',
            sender: 'VM-HDFCBK',
          ),
          sms('Rs.99.00 debited from A/c XX4444 to VPA shop@ybl. UPI Ref 612345678000', sender: 'VM-MINEBK', key: 'e'),
        ],
        custom: const [
          CaptureSource(id: 'm', kind: CaptureSourceKind.sms, code: 'MINEBK', label: 'Mine', createdAt: 1),
        ],
        baseCurrency: 'INR',
        configuredCurrencies: const {'INR'},
      );
      expect(
        [for (final c in found) (c.code, c.payments, c.paid, c.received)],
        [
          ('XYZBNK', 2, 2, 0),
          ('PQRBNK', 1, 0, 1),
        ],
      );
    });

    test('Add an app lists payment-looking apps first and leaves out built-in and added apps', () {
      final ranked = rankCaptureApps(
        const [
          (package: 'com.example.notes', label: 'Notes'),
          (package: 'com.example.wallet', label: 'Example Wallet'),
          (package: 'com.example.zbank', label: 'Zed Bank'),
          (package: 'com.example.camera', label: 'Camera'),
          (package: 'com.hdfcbank.android.now', label: 'HDFC Bank'),
        ],
        providers: CaptureProviders.active,
        custom: const [_app],
      );
      expect([for (final a in ranked) a.label], ['Zed Bank', 'Camera', 'Notes']);
    });
  });
}
