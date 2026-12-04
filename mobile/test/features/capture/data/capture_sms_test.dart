// Phase B: SMS as a capture source (off by default), one item per payment across SMS and notification, late SMS
// linked to the saved entry, and the historic scan preview. Made-up messages only; no real bank text or numbers.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/data/sms_history_scan.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';

import '../../../support/capture_category_fixture.dart';
import '../../../support/ledger_fixture.dart';

const _t = 1767225600000;
const _min = 60 * 1000;
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');

const _withRef = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';
const _noRef = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26';
const _books = 'Sent Rs.450.00 From HDFC Bank A/C *5678 To BOOK HUT On 01/01/26 Ref 612345678902';
const _otp = '482913 is the OTP for your transaction at BOOK HUT. Do not share it with anyone. -HDFC Bank';

CaptureMessage _sms(String body, String key, {int at = _t, String sender = 'VM-HDFCBK'}) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: sender,
  body: body,
  receivedAt: at,
  deliveryKey: 'sms|$sender|$key',
);

CaptureMessage _note(String body, String key, {int at = _t}) => CaptureMessage(
  sourceKind: CaptureSourceKind.notification,
  sourceApp: 'com.hdfcbank.android.now',
  title: 'HDFC Bank',
  body: body,
  receivedAt: at,
  deliveryKey: key,
);

void main() {
  group('sender codes', () {
    test('off by default; only ticked sources, only while capture and SMS are both on', () {
      expect(const CaptureSettings().smsEnabled, isFalse);
      expect(smsSenderCodes(const CaptureSettings(enabled: true, sources: {'hdfc'})), isEmpty);
      expect(smsSenderCodes(const CaptureSettings(sources: {'hdfc'}, smsEnabled: true)), isEmpty);
      expect(smsSenderCodes(const CaptureSettings(enabled: true, sources: {'hdfc'}, smsEnabled: true)), {
        'HDFCBK',
        'HDFCBN',
      });
    });
  });

  group('with a ledger', () {
    late TestLedger l;
    late CaptureRepository repo;
    late CaptureApprovals approvals;
    late int gen;
    var n = 0;

    setUp(() async {
      l = await TestLedger.open();
      await categoriseCapturedMerchants(l, ['CAFE AROMA']);
      gen = l.runtime.datasetGeneration.value;
      repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => _t);
      approvals = CaptureApprovals(l.store, repo, clock: () => _t, ids: () => 'cap${n++}');
      await repo.saveSettings(
        const CaptureSettings(enabled: true, sources: {'hdfc'}, smsEnabled: true),
        expectedGeneration: gen,
      );
      await repo.mapAccount(_bank, 'cash', expectedGeneration: gen);
    });
    tearDown(() => l.close());

    // The fixture ledger starts with one seed entry, t1.
    Future<List<String>> txIds() async => [
      for (final t in await l.storedTxs())
        if (t.id != 't1') t.id,
    ];

    test('a notification and an SMS for one payment become ONE item (same payment key)', () async {
      await repo.intake([_note(_withRef, 'n1')], expectedGeneration: gen);
      await repo.intake([_sms(_withRef, '1', at: _t + _min)], expectedGeneration: gen);
      final items = await repo.openItems();
      expect(items, hasLength(1));
      expect(items.single.sources, hasLength(2));
      expect(items.single.keys, hasLength(1));
    });

    test('Scapia FEDSCP is admitted for scan and merges with its notification', () async {
      const settings = CaptureSettings(enabled: true, smsEnabled: true, sources: {'scapia'});
      const body = 'Rs.180.00 spent on Scapia Card x4321 at BOOK HUT Ref 612345678901';
      final sms = _sms(body, 'fed', sender: 'VM-FEDSCP');
      final unrelated = _sms(body, 'other', sender: 'VM-XYZBNK');
      final allowed = smsSenderCodes(settings);
      final scanned = [
        for (final m in [sms, unrelated])
          if (allowed.contains(senderCode(m.sender!))) m,
      ];
      expect(scanned, [sms]);
      final preview = SmsScanPreview.build(scanned, {});
      expect(preview.payments.single.payment.providerId, 'scapia');

      await repo.intake([
        const CaptureMessage(
          sourceKind: CaptureSourceKind.notification,
          sourceApp: 'cards.scapia.android',
          receivedAt: _t,
          deliveryKey: 'scapia-notice',
          body: body,
        ),
        preview.payments.single.message,
      ], expectedGeneration: gen);
      final item = (await repo.openItems()).single;
      expect(item.sources, hasLength(2));
      expect(item.payment.amount, 18000);
    });

    test('near-duplicate merge and keep-both are explicit and survive reassessment', () async {
      final first = _sms(_withRef, 'first');
      final near = _note(_withRef.replaceFirst('320.00', '321.00'), 'near', at: _t + _min);
      await repo.intake([first, near], expectedGeneration: gen);
      final open = await repo.openItems();
      expect(open, hasLength(2));
      final duplicate = open.singleWhere((item) => item.match.duplicateOf != null);
      expect(duplicate.match.warnings, contains(MatchWarning.possibleDuplicate));
      expect(await approvals.approve(duplicate, generation: gen), isA<NotApproved>());
      await repo.resolveDuplicate(duplicate, merge: true, expectedGeneration: gen);
      final merged = (await repo.openItems()).single;
      expect(merged.payment.amount, 32000);
      expect(merged.evidence, hasLength(2));

      final different = _note(_books, 'another');
      final almost = _sms(_books.replaceFirst('450.00', '451.50'), 'keep', at: _t + _min);
      await repo.intake([different, almost], expectedGeneration: gen);
      final pending = (await repo.openItems()).singleWhere((item) => item.match.duplicateOf != null);
      await repo.resolveDuplicate(pending, merge: false, expectedGeneration: gen);
      await repo.reassess(expectedGeneration: gen);
      expect(await repo.openItems(), hasLength(3));
      expect((await repo.item(pending.id))!.match.duplicateOf, isNull);
    });
    test('a late SMS for a saved payment links its own key to the same entry; a re-scan saves nothing new', () async {
      await repo.intake([_note(_withRef, 'n1')], expectedGeneration: gen);
      final item = (await repo.openItems()).single;
      final saved = (await approvals.approve(item, generation: gen)) as Approved;
      // The SMS has no reference, so it carries a second (fingerprint) key and merges into the saved item.
      await repo.intake([_sms(_noRef, '2', at: _t + 2 * _min)], expectedGeneration: gen);
      final merged = (await repo.item(item.id))!;
      expect(merged.state, ItemState.saved);
      expect(merged.keys, hasLength(2));
      final late = merged.keys.firstWhere((k) => k != item.paymentKey);
      expect(await l.store.sourceEntries('capture', late), isNull);

      expect(await approvals.linkLateKeys(generation: gen), 1);
      expect((await l.store.sourceEntries('capture', late))!.$2, [(saved.entryIds.single, SourceEntryState.active)]);
      expect(await approvals.linkLateKeys(generation: gen), 0, reason: 'already linked');

      // Inbox lost (restore / new phone) and only the SMS is scanned again: it finds the entry, nothing doubles.
      await l.db.delete(l.db.captureItems).go();
      await l.db.delete(l.db.captureEvents).go();
      await repo.intake([_sms(_noRef, '2', at: _t + 2 * _min)], expectedGeneration: gen);
      final again = (await repo.openItems()).single;
      expect(again.paymentKey, late);
      expect(await approvals.approve(again, generation: gen), isA<ApprovedEarlier>());
      expect(await txIds(), saved.entryIds);
    });

    test('autoSave (the background hook) links late keys even with no trusted rule', () async {
      await repo.intake([_note(_withRef, 'n1')], expectedGeneration: gen);
      final item = (await repo.openItems()).single;
      await approvals.approve(item, generation: gen);
      await repo.intake([_sms(_noRef, '2', at: _t + 2 * _min)], expectedGeneration: gen);
      await approvals.autoSave(generation: gen);
      final late = (await repo.item(item.id))!.keys.firstWhere((k) => k != item.paymentKey);
      expect(await l.store.sourceEntries('capture', late), isNotNull);
    });

    test(
      'scan preview: new payments, already seen, not payments; Add stores only payments; re-scan is quiet',
      () async {
        await repo.intake([_sms(_withRef, 'a')], expectedGeneration: gen);
        final scanned = [_sms(_withRef, 'a'), _sms(_books, 'b', at: _t + _min), _sms(_otp, 'c', at: _t + 2 * _min)];
        final seen = await repo.seenIdentities(scanned);
        expect(seen, {SmsScanPreview.identity(scanned.first)});
        final preview = SmsScanPreview.build(scanned, seen);
        expect(preview.alreadySeen, 1);
        expect([for (final p in preview.payments) p.payment.counterparty], ['BOOK HUT']);
        expect(preview.notPayments + preview.unread, 1);
        expect(preview.total, 3);

        // Nothing stored by the preview itself.
        expect(await repo.seenIdentities(scanned), seen);
        await repo.intake([for (final p in preview.payments) p.message], expectedGeneration: gen);
        expect({for (final i in await repo.openItems()) i.payment.counterparty}, {'CAFE AROMA', 'BOOK HUT'});
        final rescan = SmsScanPreview.build(scanned, await repo.seenIdentities(scanned));
        expect(rescan.payments, isEmpty);
        expect(rescan.alreadySeen, 2);
        expect(await txIds(), isEmpty, reason: 'a scan never saves an entry');
      },
    );
  });
}
