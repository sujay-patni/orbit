// DESIGN-OVERHAUL §3.7 (F7 step 3b): the Capture account mapping picker is F1's two-level picker,
// "Suggested" first, then account group → account. Synthetic accounts; in-memory database.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/design_system/pickers/orbit_two_level_picker.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_account_picker.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/design_host.dart';

const _groups = [
  AccountGroup(id: 'bank', name: 'Bank', kind: GroupKind.bank, sortOrder: 0),
  AccountGroup(id: 'cards', name: 'Cards', kind: GroupKind.card, sortOrder: 1),
  AccountGroup(id: 'cash', name: 'Cash', kind: GroupKind.cash, sortOrder: 2),
];

Account _a(
  String id,
  String name,
  String group, {
  int order = 0,
  bool hidden = false,
  bool deleted = false,
  String? note,
}) => Account(
  id: id,
  name: name,
  groupId: group,
  currency: 'INR',
  hidden: hidden,
  sortOrder: order,
  deleted: deleted,
  note: note,
);

final _accounts = [
  _a('wallet', 'Pocket cash', 'cash'),
  _a('everyday', 'Everyday account', 'bank'),
  _a('savings', 'Rainy-day savings', 'bank', order: 1, note: 'ends 4021'),
  _a('travel', 'Travel card', 'cards'),
  _a('shop', 'Shopping card', 'cards', order: 1),
  _a('old', 'Old card', 'cards', order: 2, deleted: true),
  _a('quiet', 'Quiet card', 'cards', order: 3, hidden: true),
];

const _card = AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '7788');
const _bank = AccountHint(issuer: 'hsbc', kind: AccountKind.bank, last4: '4021');

/// "Group: id,id" per group, so lists compare by value.
List<String> _shape(List<PickerGroup<String>> groups) => [
  for (final g in groups) '${g.label}: ${[for (final i in g.items) i.value].join(',')}',
];

void main() {
  test('card hint: card accounts suggested first, then groups in their order; deleted and hidden left out', () {
    expect(_shape(captureAccountPickerGroups(_card, accounts: _accounts, groups: _groups)), [
      'Suggested: travel,shop',
      'Bank: everyday,savings',
      'Cards: travel,shop',
      'Cash: wallet',
    ]);
  });

  test('bank hint: bank accounts suggested; the last digits in a note also count; current hidden kept', () {
    final groups = captureAccountPickerGroups(
      const AccountHint(issuer: 'x', kind: AccountKind.wallet, last4: '4021'),
      accounts: _accounts,
      groups: _groups,
      currentId: 'quiet',
    );
    expect(_shape(groups).first, 'Suggested: savings');
    expect(_shape(groups), contains('Cards: travel,shop,quiet'));
    expect(
      _shape(captureAccountPickerGroups(_bank, accounts: _accounts, groups: _groups)).first,
      'Suggested: everyday,savings',
    );
  });

  test('no suggestion group when nothing fits or everything fits; unknown groups go under Other', () {
    final cash = [_a('wallet', 'Pocket cash', 'cash')];
    expect(_shape(captureAccountPickerGroups(_card, accounts: cash, groups: _groups)), ['Cash: wallet']);
    final cards = [_a('travel', 'Travel card', 'cards')];
    expect(_shape(captureAccountPickerGroups(_card, accounts: cards, groups: _groups)), ['Cards: travel']);
    expect(_shape(captureAccountPickerGroups(_card, accounts: cards)), ['Other: travel']);
  });

  group('sheet', () {
    late OrbitDatabase db;
    late CaptureRepository repo;
    setUp(() async {
      db = OrbitDatabase(NativeDatabase.memory());
      repo = CaptureRepository(db, RestoreMutationBoundary(), ValueNotifier(0));
      final dao = OrbitDao(db);
      for (final g in _groups) {
        await dao.upsertGroup(g);
      }
      for (final a in _accounts) {
        await dao.upsertAccount(a);
      }
    });
    tearDown(() => db.close());

    Future<void> open(
      WidgetTester t,
      AccountHint hint, {
      AccountMapping? current,
      Brightness brightness = Brightness.dark,
    }) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        designHost(
          brightness: brightness,
          textScale: 1.3,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => editCaptureAccountMapping(
                    context,
                    hint: hint,
                    current: current,
                    accounts: _accounts,
                    repository: repo,
                    generation: 0,
                    groups: _groups,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pumpAndSettle();
    }

    Future<String?> mapped(WidgetTester t, AccountHint hint) async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
      return (await t.runAsync(repo.config))!.mappings[hint.code]?.accountId;
    }

    for (final brightness in Brightness.values) {
      testWidgets('opens on Suggested; chips switch groups; search finds across groups (${brightness.name})', (
        t,
      ) async {
        await open(t, _card, brightness: brightness);
        expect(t.takeException(), isNull);
        expect(find.byType(OrbitTwoLevelPicker<String>), findsOneWidget);
        expect(find.text('For HDFC card ending 7788'), findsOneWidget);
        expect(find.text('Search accounts'), findsOneWidget);
        expect(find.text('Travel card'), findsOneWidget);
        expect(find.text('Everyday account'), findsNothing, reason: 'only the open group is listed');
        expect(find.byTooltip('Clear mapping'), findsNothing);
        final bank = find.widgetWithText(ChoiceChip, 'Bank');
        await t.ensureVisible(bank);
        await t.tap(bank);
        await t.pumpAndSettle();
        expect(find.text('Everyday account'), findsOneWidget);
        expect(find.text('Travel card'), findsNothing);
        await t.enterText(find.byType(TextField), 'card');
        await t.pumpAndSettle();
        expect(find.textContaining('Travel'), findsOneWidget, reason: 'listed once although in two groups');
        await t.tap(find.textContaining('Shopping'));
        await t.pumpAndSettle();
        expect(await mapped(t, _card), 'shop');
      });
    }

    testWidgets('opens on the current account group and can clear the mapping', (t) async {
      await t.runAsync(() => repo.mapAccount(_bank, 'savings', expectedGeneration: 0));
      final current = (await t.runAsync(repo.config))!.mappings[_bank.code];
      await open(t, _bank, current: current);
      expect(find.text('Rainy-day savings'), findsOneWidget);
      expect(find.text('Travel card'), findsNothing);
      await t.tap(find.byTooltip('Clear mapping'));
      await t.pumpAndSettle();
      expect(await mapped(t, _bank), isNull);
    });
  });
}
