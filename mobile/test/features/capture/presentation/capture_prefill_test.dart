// F1 editor prefill through the real editor (saving contract "Editor extensions"). Synthetic SMS only; temp database.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_prefill.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';

import '../../transactions/money_harness.dart';

const _t = 1767225600000;
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');
const _lunch = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';

Future<void> _save(WidgetTester t, MoneyHarness h) async {
  final button = find.widgetWithText(FilledButton, 'Save');
  await t.ensureVisible(button);
  await t.pump();
  await h.tap(t, button);
  for (var i = 0; i < 100; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await h.settle(t);
}

Future<T> _complete<T>(WidgetTester t, Future<T> work) async {
  var done = false;
  final pending = work.whenComplete(() => done = true);
  for (var i = 0; !done && i < 200; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 10));
  }
  expect(done, isTrue, reason: 'Capture database work must drain in the widget zone');
  return pending;
}

Future<void> _loadInbox(WidgetTester t) async {
  for (var i = 0; i < 100; i++) {
    await t.pump(const Duration(milliseconds: 10));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    if (find.text('Review / Save').evaluate().isNotEmpty) return;
  }
  fail('Capture inbox did not finish loading');
}

void main() {
  testWidgets(
    'a captured payment opens prefilled; merchant + capture-source rule fills the category; saving resolves the item',
    (t) async {
      final h = MoneyHarness();
      final showInbox = ValueNotifier(false);
      await h.boot(
        t,
        'preview',
        previous: 'txs',
        preview: ValueListenableBuilder<bool>(
          valueListenable: showInbox,
          builder: (_, show, _) => show ? const CaptureInboxScreen(bridge: NoCaptureBridge()) : const SizedBox(),
        ),
      );
      h.store.editorExtensions = appEditorExtensions(h.runtime); // the app's own registration
      expect(h.store.editorExtensions.prefill('capture'), isA<CapturePrefill>());
      late CaptureRepository repo;
      late String itemId;
      await t.runAsync(() async {
        final g = h.runtime.datasetGeneration;
        repo = CaptureRepository(h.db, h.runtime.boundary, g);
        await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: g.value);
        await repo.intake([
          const CaptureMessage(
            sourceKind: CaptureSourceKind.sms,
            sourceApp: 'sms',
            sender: 'VM-HDFCBK',
            body: _lunch,
            receivedAt: _t,
            deliveryKey: 's1',
          ),
        ], expectedGeneration: g.value);
        await repo.mapAccount(_bank, 'bank', expectedGeneration: g.value);
        itemId = (await repo.openItems()).single.id;
        // Matches only through the prefill's hints: the merchant field and the capture source family.
        await RuleStore(h.runtime, expectedDatasetGeneration: g.value).save(
          const CategorisationRule(
            id: 'r',
            name: 'Cafe rule',
            enabled: true,
            conditions: RuleConditions(
              type: 'expense',
              text: 'cafe aroma',
              textField: RuleTextField.merchant,
              source: 'capture',
            ),
            actions: RuleActions(categoryId: 'food'),
          ),
          null,
        );
      });
      showInbox.value = true;
      await _loadInbox(t);
      await h.tap(t, find.text('Review / Save'));
      await h.settle(t);
      expect(Uri.parse(h.nav.routeNames.last).queryParameters['preset'], CapturePrefill.preset(itemId));
      expect(find.text('₹ 320.00'), findsOneWidget);
      expect(find.text('From rule: Cafe rule'), findsOneWidget);
      await _save(t, h);

      final saved = h.store.state.txs.single;
      expect((saved.accountId, saved.amount, saved.note, saved.categoryId), ('bank', 32000, 'CAFE AROMA', 'food'));
      await t.runAsync(() async {
        expect((await repo.item(itemId))!.state, ItemState.saved);
        expect(await repo.openItems(), isEmpty);
        expect(
          await CapturePrefill.withRepository(repo).load(itemId),
          isNull,
          reason: 'a handled item does not prefill again',
        );
        final source = (await h.db.select(h.db.entrySources).get()).single;
        expect((source.kind, source.externalId), ('capture', (await repo.item(itemId))!.paymentKey));
        expect(jsonDecode(source.txIds), [saved.id]);
      });
      expect(find.text('Review / Save'), findsNothing);
      expect(find.textContaining('Nothing to review'), findsOneWidget);
      await h.close(t);
    },
  );

  testWidgets('closing an item after opening its editor refuses save without writing an entry or source', (t) async {
    final h = MoneyHarness();
    final showInbox = ValueNotifier(false);
    await h.boot(
      t,
      'preview',
      previous: 'txs',
      preview: ValueListenableBuilder<bool>(
        valueListenable: showInbox,
        builder: (_, show, _) => show ? const CaptureInboxScreen(bridge: NoCaptureBridge()) : const SizedBox(),
      ),
    );
    h.store.editorExtensions = appEditorExtensions(h.runtime);
    late CaptureRepository repo;
    late String id;
    await t.runAsync(() async {
      repo = CaptureRepository(h.db, h.runtime.boundary, h.runtime.datasetGeneration);
      await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: 0);
      await repo.intake([
        const CaptureMessage(
          sourceKind: CaptureSourceKind.sms,
          sourceApp: 'sms',
          sender: 'VM-HDFCBK',
          body: _lunch,
          receivedAt: _t,
          deliveryKey: 's1',
        ),
      ], expectedGeneration: 0);
      await repo.mapAccount(_bank, 'bank', expectedGeneration: 0);
      id = (await repo.openItems()).single.id;
      await RuleStore(h.runtime, expectedDatasetGeneration: 0).save(
        const CategorisationRule(
          id: 'r',
          name: 'Cafe rule',
          enabled: true,
          conditions: RuleConditions(type: 'expense', text: 'cafe aroma', textField: RuleTextField.merchant),
          actions: RuleActions(categoryId: 'food'),
        ),
        null,
      );
    });
    showInbox.value = true;
    await _loadInbox(t);
    await h.tap(t, find.text('Review / Save'));
    await h.settle(t);
    await _complete(t, () async {
      final item = (await repo.item(id))!;
      await repo.dismiss(id, expectedRevision: item.revision, expectedGeneration: 0);
    }());
    await _save(t, h);
    expect(h.store.state.txs, isEmpty);
    expect(find.textContaining('no longer available'), findsOneWidget);
    await t.runAsync(() async {
      expect(await h.db.select(h.db.entrySources).get(), isEmpty);
      expect((await repo.item(id))!.state, ItemState.dismissed);
    });
    await h.close(t);
  });
}
