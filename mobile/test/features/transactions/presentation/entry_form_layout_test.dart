// F3 PLAN §9: the fixed form (ORB-007), spacing (ORB-005), fee alignment (ORB-006) and the ORB-008 audit items,
// on a 360 × 640 dp phone at font scale 1.0 and 1.3. Synthetic data only.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart' show orbitTheme;
import 'package:orbit/features/transactions/presentation/entry/form/entry_field_row.dart';
import 'package:orbit/features/transactions/presentation/entry/form/entry_form.dart' show entryFormPadding;
import 'package:orbit/features/transactions/presentation/entry/panels/entry_pickers.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/orbit_guidelines.dart';
import '../money_harness.dart';

const _largest = 99999999999999; // 999,999,999,999.99

Tx _tx(String id, int amount, {String type = TxType.expense, String? to}) => Tx(
  id: id,
  type: type,
  date: DateTime(2026, 11, 3, 9, 30).millisecondsSinceEpoch,
  accountId: 'cash',
  toAccountId: to,
  categoryId: type == TxType.transfer ? null : 'food',
  amount: amount,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);

OrbitData _seed(List<Tx> txs) =>
    OrbitData(groups: [], accounts: [], categories: [], currencies: [], recurring: [], txs: txs);

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(360, 640);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> _tap(WidgetTester t, MoneyHarness h, Finder f) async {
  await h.tap(t, f);
  await h.settle(t);
}

Future<void> _keys(WidgetTester t, MoneyHarness h, String sequence) async {
  for (final k in sequence.split(' ')) {
    final key = find
        .descendant(
          of: find.byType(AmountPad),
          matching: k == '⌫' ? find.byIcon(Icons.backspace_outlined) : find.text(k),
        )
        .last;
    await t.ensureVisible(key);
    await t.pump();
    await h.tap(t, key);
    await t.pump();
  }
  await h.settle(t);
}

Future<void> _close(WidgetTester t, MoneyHarness h) => _tap(t, h, find.byTooltip('Close').last);

/// The row whose label is [label].
Finder _row(String label) => label == 'Date'
    ? find.byKey(const ValueKey('entry-date'))
    : find.ancestor(of: find.text(label).first, matching: find.byType(EntryFieldRow)).first;

/// The pinned switch and the block's rows, in screen coordinates.
Map<String, Rect> _rects(WidgetTester t, List<String> labels) => {
  'type': t.getRect(find.byKey(const ValueKey('entry-type'))),
  for (final l in labels) l: t.getRect(_row(l)),
};

double get _panelTop {
  final panel = find.byType(OrbitPanelHost);
  final host = panel.evaluate().single.renderObject! as RenderBox;
  final state = (panel.evaluate().single as StatefulElement).state as OrbitPanelHostState;
  return host.localToGlobal(Offset.zero).dy + host.size.height - state.obscuredHeight.value;
}

const _categoryGroup = Category(
  id: 'group-expense',
  name: 'Category group',
  type: TxType.expense,
  parentId: null,
  sortOrder: 1,
  archived: false,
);

List<Category> _longCategories() => [
  food,
  _categoryGroup,
  for (var i = 0; i < 20; i++)
    Category(
      id: 'choice-$i',
      name: 'Category choice $i',
      type: TxType.expense,
      parentId: _categoryGroup.id,
      sortOrder: i,
      archived: false,
    ),
  for (var i = 0; i < 20; i++)
    Category(
      id: 'extra-$i',
      name: 'Extra group $i',
      type: TxType.expense,
      parentId: null,
      sortOrder: i + 2,
      archived: false,
    ),
];

Map<String, Rect> _categoryAnchors(WidgetTester t) => {
  ..._rects(t, ['Account', 'Category']),
  'date label': t.getRect(find.text('Date').first),
  'date value': t.getRect(
    find.descendant(of: _row('Date'), matching: find.textContaining(RegExp(r'^\d{2}/\d{2}/\d{4}'))),
  ),
};

void _systemInsets(WidgetTester t, {required bool still}) {
  const insets = FakeViewPadding(top: 24, bottom: 24);
  t.view.padding = insets;
  t.view.viewPadding = insets;
  t.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
  addTearDown(t.view.resetPadding);
  addTearDown(t.view.resetViewPadding);
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void main() {
  for (final scale in [1.0, 1.3]) {
    testWidgets('no field moves when a picker opens or closes (ORB-007), font scale $scale', (t) async {
      _phone(t);
      final h = MoneyHarness();
      await h.boot(t, 'edit/new', previous: 'txs', textScale: scale);
      await _close(t, h); // the Account picker opens first
      const labels = ['Date', 'Account', 'Category', 'Amount'];
      final closed = _rects(t, labels);
      for (final (label, body) in [
        ('Account', AccountPanel),
        ('Category', CategoryPanel),
        ('Amount', AmountPad),
      ]) {
        await _tap(t, h, find.text(label).first);
        expect(find.byType(body), findsOneWidget);
        final open = _rects(t, labels);
        // Either nothing moved, or the form scrolled by the minimum that lifts the active row above the panel.
        // The 0.5 type boxes scroll with the form (PLAN §14), so they move with it or not at all.
        final dy = open['Date']!.top - closed['Date']!.top;
        for (final l in ['type', ...labels]) {
          expect(open[l]!.top - closed[l]!.top, moreOrLessEquals(dy), reason: '$l moved alone ($label)');
        }
        if (dy != 0) {
          expect(
            closed[label]!.bottom + OrbitPanelHost.fieldGap,
            greaterThan(_panelTop),
            reason: 'scrolled only when covered',
          );
        }
        expect(
          open[label]!.bottom + OrbitPanelHost.fieldGap,
          lessThanOrEqualTo(_panelTop + 0.5),
          reason: '$label visible',
        );
        await _close(t, h);
        final after = _rects(t, labels);
        for (final l in ['type', ...labels]) {
          expect(after[l], open[l], reason: 'closing $label made $l jump back');
        }
        // Back to the top for the next picker, as a person would scroll.
        await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, 600));
        await h.settle(t);
      }
      expect(t.takeException(), isNull);
      await h.close(t);
    });
  }

  for (final scale in [1.0, 1.3]) {
    for (final still in [false, true]) {
      testWidgets('long Category panel keeps all anchors fixed, scale $scale, reduced motion $still', (t) async {
        _phone(t);
        _systemInsets(t, still: still);
        final h = MoneyHarness();
        await h.boot(
          t,
          'edit/new?preset=copy:coffee',
          previous: 'txs',
          textScale: scale,
          data: _seed([_tx('coffee', 450)]),
          categories: _longCategories(),
        );
        final anchors = _categoryAnchors(t);
        final picker = find.byType(CategoryPanel);
        final inline = find.descendant(of: find.byType(OrbitPanelHost), matching: picker);

        await h.tap(t, _row('Category'));
        for (final interval in [Duration.zero, const Duration(milliseconds: 100), const Duration(milliseconds: 160)]) {
          await t.pump(interval);
          expect(_categoryAnchors(t), anchors);
        }
        await h.settle(t);
        expect(inline, findsOneWidget);
        expect(anchors['Category']!.bottom + OrbitPanelHost.fieldGap, lessThanOrEqualTo(_panelTop + 0.5));

        final group = find.descendant(of: inline, matching: find.text(_categoryGroup.name));
        // The 0.5 two columns: groups on the left, their categories on the right.
        final groups = find.descendant(of: inline, matching: find.byType(Scrollable)).first;
        final scrollable = find.descendant(of: inline, matching: find.byType(Scrollable)).last;
        await t.scrollUntilVisible(group, 85, scrollable: groups);
        await t.pumpAndSettle();
        expect(
          t.getSize(find.ancestor(of: group, matching: find.byType(InkWell)).first).height,
          greaterThanOrEqualTo(48),
        );
        await _tap(t, h, group);
        expect(_categoryAnchors(t), anchors);
        final last = find.text('Category choice 19');
        await t.scrollUntilVisible(last, 120, scrollable: scrollable);
        await t.pumpAndSettle();
        expect(_categoryAnchors(t), anchors);
        await _tap(t, h, last);
        expect(picker, findsNothing);
        expect(find.text('Category group/Category choice 19'), findsOneWidget);
        expect(_categoryAnchors(t), anchors);
        expect(t.testTextInput.isVisible, isFalse);

        await _tap(t, h, _row('Category'));
        expect(inline, findsOneWidget);
        await t.binding.handlePopRoute();
        await h.settle(t);
        expect(picker, findsNothing);
        expect(_categoryAnchors(t), anchors);
        expect(t.takeException(), isNull);
        await h.close(t);
      });
    }
  }

  testWidgets('Category falls back to a modal with the same picker and preserves form offset on Back', (t) async {
    _phone(t);
    t.view.physicalSize = const Size(360, 410);
    _systemInsets(t, still: true);
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/new?preset=copy:coffee',
      previous: 'txs',
      textScale: 1.3,
      data: _seed([_tx('coffee', 450)]),
      categories: _longCategories(),
    );
    final category = _row('Category');
    final bottom = t.getBottomLeft(category).dy;
    t.view.physicalSize = Size(360, bottom + 24 + OrbitPanelHost.fieldGap + 48);
    await t.pumpAndSettle();
    expect(category.hitTestable(), findsOneWidget);
    final anchors = _categoryAnchors(t);
    final formScroll = t.widget<SingleChildScrollView>(find.byType(SingleChildScrollView).first).controller!;
    final offset = formScroll.offset;
    final picker = find.byType(CategoryPanel);

    await _tap(t, h, category);
    expect(picker, findsOneWidget);
    expect(find.descendant(of: find.byType(OrbitPanelHost), matching: picker), findsNothing);
    expect(ModalRoute.of(t.element(picker)), isA<ModalBottomSheetRoute<Object>>());
    expect(ModalRoute.of(t.element(picker))!.isCurrent, isTrue);
    expect(formScroll.offset, offset);

    await t.binding.handlePopRoute();
    await h.settle(t);
    expect(picker, findsNothing);
    expect(ModalRoute.of(t.element(category))!.isCurrent, isTrue);
    expect(formScroll.offset, offset);
    expect(_categoryAnchors(t), anchors);
    expect(t.testTextInput.isVisible, isFalse);

    await _tap(t, h, category);
    final group = find.descendant(of: picker, matching: find.text(_categoryGroup.name));
    await _tap(t, h, group);
    await _tap(t, h, find.text('Category choice 0'));
    expect(picker, findsNothing);
    expect(find.text('Category group/Category choice 0'), findsOneWidget);
    expect(formScroll.offset, offset);
    expect(_categoryAnchors(t), anchors);
    expect(t.testTextInput.isVisible, isFalse);
    expect(t.takeException(), isNull);
    await h.close(t);
  });

  testWidgets('a short picker does not scroll the form (the old reveal of Save is gone)', (t) async {
    _phone(t);
    final h = MoneyHarness();
    await h.boot(t, 'edit/new?preset=acct:cash', previous: 'txs');
    expect(find.byType(CategoryPanel), findsOneWidget);
    final scroll = t.widget<SingleChildScrollView>(find.byType(SingleChildScrollView).first);
    expect(scroll.controller!.offset, 0);
    await h.close(t);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('12-digit transfer amount and fee stay on one line with Fees pinned right, scale $scale', (t) async {
      _phone(t);
      final h = MoneyHarness();
      await h.boot(
        t,
        'edit/new?preset=copy:big',
        previous: 'txs',
        textScale: scale,
        data: _seed([_tx('big', _largest, type: TxType.transfer, to: 'bank')]),
      );
      final money = find.descendant(of: _row('Amount'), matching: find.byType(MoneyText));
      expect(money, findsOneWidget);
      final paragraph = t.renderObject<RenderParagraph>(find.descendant(of: money, matching: find.byType(RichText)));
      expect((paragraph.maxLines, paragraph.didExceedMaxLines), (1, false), reason: 'the amount never wraps');
      // The test font draws every glyph 1 em wide, so fewer digits fit than on a phone; the rule is the same:
      // shrink, then drop leading digits behind an ellipsis and keep the last ones.
      expect(paragraph.text.toPlainText(), matches(RegExp(r'^(…|₹ 9).*99$')), reason: 'the last digits stay readable');
      final fees = t.getRect(find.byKey(const ValueKey('entry-fees-button')));
      expect(fees.right, moreOrLessEquals(360 - entryFormPadding, epsilon: 1), reason: 'Fees is pinned right');
      expect(t.getRect(money).right, lessThanOrEqualTo(fees.left), reason: 'the amount yields to Fees');

      await _tap(t, h, find.byKey(const ValueKey('entry-fees-button')));
      await _keys(t, h, '9 9 9 9 9 9 9 9 9 9 9 9 Done');
      final fee = find.descendant(of: _row('Fees'), matching: find.byType(MoneyText));
      final feeText = t.renderObject<RenderParagraph>(find.descendant(of: fee, matching: find.byType(RichText)));
      expect((feeText.maxLines, feeText.didExceedMaxLines), (1, false));
      final remove = t.getRect(find.byTooltip('Remove fees'));
      // The 48 dp button's own inset may leave a few dp; it never floats toward the value.
      expect(
        remove.right,
        inInclusiveRange(360 - entryFormPadding - OrbitSpacing.s, 360 - entryFormPadding),
        reason: '× sits at the row end',
      );
      expect(t.takeException(), isNull);
      await h.close(t);
    });
  }

  for (final scale in [1.0, 1.3]) {
    testWidgets('the Fees row, added as the fee pad opens, stays above the pad on a short screen, scale $scale', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 560);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final h = MoneyHarness();
      await h.boot(
        t,
        'edit/new?preset=copy:big',
        previous: 'txs',
        textScale: scale,
        data: _seed([_tx('big', 1234567, type: TxType.transfer, to: 'bank')]),
      );
      await _tap(t, h, find.byKey(const ValueKey('entry-fees-button')));
      final pad = t.getRect(find.byType(AmountPad));
      expect(
        t.getRect(_row('Fees')).bottom,
        lessThanOrEqualTo(pad.top + 0.5),
        reason: 'the row being edited is visible',
      );
      expect(t.takeException(), isNull);
      await h.close(t);
    });
  }

  testWidgets('rows sit 48 dp apart with 0.5 text, values share one column, Note matches Account (ORB-005)', (
    t,
  ) async {
    _phone(t);
    final h = MoneyHarness();
    await h.boot(t, 'edit/new?preset=copy:coffee', previous: 'txs', data: _seed([_tx('coffee', 450)]));
    for (final row in find.byType(EntryFieldRow).evaluate()) {
      // D-F3-12: a 48 dp pitch (a 48 dp target), denser than 0.6's 56 dp rows.
      expect((row.renderObject! as RenderBox).size.height, OrbitDimensions.touchTarget);
    }
    // 0.5 sizes: 12 sp labels, 14 sp values and amount.
    expect(t.renderObject<RenderParagraph>(find.text('Account').first).text.style!.fontSize, 12);
    expect(t.renderObject<RenderParagraph>(find.text('Cash').first).text.style!.fontSize, 14);
    double left(String text) => t.getRect(find.text(text).first).left;
    expect(left('Cash'), left('Food'));
    expect(left('₹ 4.50'), left('Cash'));
    expect(t.getSize(_row('Note')).height, t.getSize(_row('Account')).height);
    expect(find.byTooltip('Attach photo'), findsNothing, reason: 'D-F3-10: no photo button');
    await h.close(t);
  });

  testWidgets('an expense needs a category; the message sits under Category and nothing is written', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new?preset=acct:cash', previous: 'txs');
    await _close(t, h);
    await _tap(t, h, find.text('Amount').first);
    await _keys(t, h, '5 Done');
    expect(find.byType(CategoryPanel), findsOneWidget, reason: 'the sequence asks for the category next');
    await _close(t, h);
    await t.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await _tap(t, h, find.widgetWithText(FilledButton, 'Save'));
    expect(
      find.descendant(of: _row('Category'), matching: find.text('Choose a category before saving.')),
      findsOneWidget,
    );
    expect(find.byType(CategoryPanel), findsOneWidget, reason: 'the first invalid field opens');
    expect(h.store.state.txs, isEmpty);
    await _tap(t, h, find.text('Food').last);
    expect(find.text('Choose a category before saving.'), findsNothing, reason: 'messages clear live');
    await h.close(t);
  });

  testWidgets('after the last picker the keyboard does not open by itself (D-F3-3)', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new', previous: 'txs');
    await _tap(t, h, find.descendant(of: find.byType(AccountPanel), matching: find.text('Cash')).last);
    await _tap(t, h, find.text('Food').last);
    await _keys(t, h, '1 2 Done');
    expect(find.byType(AmountPad), findsNothing);
    final note = find.byWidgetPredicate((w) => w is TextField && w.decoration?.semanticCounterText == 'Note');
    expect(t.widget<TextField>(note).focusNode!.hasFocus, isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    await h.close(t);
  });

  testWidgets('tapping the Note or Description label focuses its field (device finding)', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new?preset=copy:coffee', previous: 'txs', data: _seed([_tx('coffee', 450)]));
    TextField field(String name) => t.widget<TextField>(
      find.byWidgetPredicate((w) => w is TextField && w.decoration?.semanticCounterText == name),
    );
    for (final name in ['Note', 'Description']) {
      await t.ensureVisible(find.text(name).first);
      await _tap(t, h, find.text(name).first);
      expect(field(name).focusNode!.hasFocus, isTrue, reason: name);
    }
    await h.close(t);
  });

  testWidgets('with no accounts the picker explains and offers Add account', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new', previous: 'txs');
    await t.runAsync(
      () => h.store.saveAccounts([cash.copyWith(deleted: true), bank.copyWith(deleted: true)]),
    );
    await h.settle(t);
    await _tap(t, h, find.text('Account').first);
    expect(find.text('You need an account first.'), findsOneWidget);
    expect(find.text('Add account'), findsOneWidget);
    await h.close(t);
  });

  testWidgets('offerAfterSave: Save of a new expense offers the action; Continue does not (D-F3-5)', (t) async {
    final ran = <String>[];
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/new?preset=copy:coffee',
      previous: 'txs',
      data: _seed([_tx('coffee', 450)]),
      extensions: EditorExtensions(
        actions: [
          EditorAction(
            id: 'split',
            label: 'Split this bill',
            icon: Icons.call_split,
            offerAfterSave: true,
            appliesTo: (e) => e.type == TxType.expense,
            run: (_, e) async => ran.add(e.id),
          ),
        ],
      ),
    );
    Future<void> press(String label, Type type) async {
      final button = find.widgetWithText(type, label);
      await t.ensureVisible(button);
      await h.tap(t, button);
      for (var i = 0; i < 100; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await t.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
      await h.settle(t);
    }

    await press('Continue', OutlinedButton);
    expect(find.text('Split this bill'), findsNothing);
    await _keys(t, h, '7 Done');
    await press('Save', FilledButton);
    expect(h.nav.current, 'txs');
    expect(find.widgetWithText(SnackBarAction, 'Split this bill'), findsOneWidget);
    await _tap(t, h, find.text('Split this bill'));
    final saved = h.store.state.txs.where((e) => e.amount == 700).single;
    expect(ran, [saved.id]);
    await h.close(t);
  });

  testWidgets('the offered action times out after 4 s (F1 PLAN §14, D18)', (t) async {
    final ran = <String>[];
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/new?preset=copy:coffee',
      previous: 'txs',
      data: _seed([_tx('coffee', 450)]),
      extensions: EditorExtensions(
        actions: [
          EditorAction(
            id: 'split',
            label: 'Split this bill',
            icon: Icons.call_split,
            offerAfterSave: true,
            appliesTo: (e) => e.type == TxType.expense,
            run: (_, e) async => ran.add(e.id),
          ),
        ],
      ),
    );
    Future<void> press(String label, Type type) async {
      final button = find.widgetWithText(type, label);
      await t.ensureVisible(button);
      await h.tap(t, button);
      for (var i = 0; i < 100; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await t.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
      await h.settle(t);
    }

    await press('Continue', OutlinedButton);
    await _keys(t, h, '7 Done');
    await press('Save', FilledButton);
    expect(h.nav.current, 'txs');
    expect(find.widgetWithText(SnackBarAction, 'Split this bill'), findsOneWidget);
    await t.pump(OrbitSnackBar.actionDuration);
    await h.settle(t);
    expect(find.text('Split this bill'), findsNothing);
    expect(ran, isEmpty);
    await h.close(t);
  });

  testWidgets('a saved entry shows the 0.5 Delete · Copy · Bookmark buttons, then feature actions', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/coffee',
      previous: 'txs',
      data: _seed([_tx('coffee', 450)]),
      extensions: EditorExtensions(
        actions: [EditorAction(id: 'goal', label: 'Link to goal', icon: Icons.flag_outlined, run: (_, _) async {})],
      ),
    );
    final buttons = [
      for (final e in find.byType(OutlinedButton).evaluate())
        (find.descendant(of: find.byWidget(e.widget), matching: find.byType(Text)).evaluate().first.widget as Text)
            .data,
    ];
    expect(buttons, ['Delete', 'Copy', 'Bookmark', 'Link to goal']);
    expect(find.byTooltip('Delete'), findsNothing, reason: 'Delete stays out of the header');
    await h.close(t);
  });

  testWidgets('0.5 type boxes: Income · Expense · Transfer, 32 dp outlines with 48 dp targets (F-8)', (t) async {
    _phone(t);
    final h = MoneyHarness();
    await h.boot(t, 'edit/new?preset=copy:coffee', previous: 'txs', data: _seed([_tx('coffee', 450)]));
    final tabs = find.descendant(of: find.byKey(const ValueKey('entry-type')), matching: find.byType(Text));
    expect([for (final e in tabs.evaluate()) (e.widget as Text).data], ['Income', 'Expense', 'Transfer']);
    for (final type in [TxType.income, TxType.expense, TxType.transfer]) {
      final target = t.getSize(find.byKey(ValueKey('entry-type-$type')));
      expect(target.height, greaterThanOrEqualTo(OrbitDimensions.touchTarget), reason: type);
      final box = t.getSize(
        find.descendant(of: find.byKey(ValueKey('entry-type-$type')), matching: find.byType(Container)).first,
      );
      expect(box.height, 32, reason: '$type keeps the 0.5 32 dp outline');
    }
    await _tap(t, h, find.byKey(const ValueKey('entry-type-${TxType.transfer}')));
    expect(find.text('From'), findsOneWidget);
    await h.close(t);
  });

  testWidgets('the account panel toggles between groups and a grid, and remembers it', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new', previous: 'txs');
    expect(find.byType(AccountPanel), findsOneWidget);
    final grouped = h.store.state.settings.accountPickerGrouped;
    await _tap(t, h, find.byTooltip(grouped ? 'Show account blocks' : 'Group by account group'));
    expect(h.store.state.settings.accountPickerGrouped, !grouped);
    expect(find.byType(AccountPanel), findsOneWidget, reason: 'the panel stays open');
    await _tap(t, h, find.descendant(of: find.byType(AccountPanel), matching: find.text('Cash')).last);
    expect(find.descendant(of: _row('Account'), matching: find.text('Cash')), findsOneWidget);
    await h.close(t);
  });

  for (final dark in [false, true]) {
    testWidgets('the form meets the tap-target, label and contrast guidelines (${dark ? 'dark' : 'light'})', (t) async {
      final handle = t.ensureSemantics();
      final h = MoneyHarness();
      await h.boot(
        t,
        'edit/new?preset=copy:coffee',
        previous: 'txs',
        data: _seed([_tx('coffee', 450)]),
        theme: orbitTheme(brightness: dark ? Brightness.dark : Brightness.light),
      );
      await expectMeetsOrbitGuidelines(t);
      await h.close(t);
      handle.dispose();
    });
  }
}
