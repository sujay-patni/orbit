import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/routing/navigation.dart';

class _Page extends StatefulWidget {
  const _Page(this.name);
  final String name;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late OrbitRouteUiState saved;
  final draft = TextEditingController(), scroll = ScrollController();
  int tab = 0, year = 2026;
  String? category = 'default-category';
  bool initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (initialized) return;
    initialized = true;
    saved = OrbitRouteUiState.of(context);
    tab = saved.read<int>('tab') ?? 0;
    year = saved.read<int>('year') ?? 2026;
    draft.text = saved.read<String>('draft') ?? '';
    category = saved.contains('category') ? saved.read<String>('category') : 'default-category';
  }

  void choose(int view, int date) => setState(() {
    tab = view;
    year = date;
    saved.write('tab', tab);
    saved.write('year', year);
  });
  void chooseCategory(String? value) => setState(() {
    category = value;
    saved.write('category', value);
  });
  @override
  void dispose() {
    draft.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text('${widget.name}: $tab/$year'),
        TextField(controller: draft, onChanged: (v) => saved.write('draft', v)),
        Expanded(
          child: ListView.builder(
            key: const PageStorageKey('items'),
            controller: scroll,
            itemCount: 60,
            itemExtent: 48,
            itemBuilder: (_, i) => Text('Item $i'),
          ),
        ),
      ],
    ),
  );
}

void main() {
  test('route state distinguishes absent values, explicit None and removal', () {
    final saved = OrbitRouteUiState();
    expect(saved.contains('category'), isFalse);
    expect(saved.read<String>('category'), isNull);
    saved.write('category', 'synthetic-category');
    expect(saved.read<String>('category'), 'synthetic-category');
    saved.write('category', null);
    expect(saved.contains('category'), isTrue);
    expect(saved.read<String>('category'), isNull);
    saved.write('other', 2027);
    saved.remove('category');
    expect(saved.contains('category'), isFalse);
    expect(saved.read<String>('category'), isNull);
    expect(saved.read<int>('other'), 2027);
    saved.remove('category');
    saved.write('category', 'replacement-category');
    expect(saved.contains('category'), isTrue);
    expect(saved.read<String>('category'), 'replacement-category');
  });
  late OrbitNavigator nav;
  Future<void> boot(WidgetTester t) async {
    nav = OrbitNavigator((_, settings) => _Page(settings.name!));
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav.key,
        navigatorObservers: [nav.observer],
        onGenerateInitialRoutes: (_) => [nav.route(const RouteSettings(name: 'home'), instant: true)],
        onGenerateRoute: nav.route,
      ),
    );
    await t.pumpAndSettle();
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      nav.dispose();
    });
  }

  _PageState current(WidgetTester t) => t.state<_PageState>(find.byType(_Page).last);
  Future<void> money(WidgetTester t, String page) async {
    nav.openMoney(page);
    await t.pumpAndSettle();
  }

  Future<void> tab(WidgetTester t, String page) async {
    nav.openTab(page);
    await t.pumpAndSettle();
  }

  testWidgets('explicit None survives tab recreation and Back discards its presence', (t) async {
    await boot(t);
    await tab(t, 'money');
    unawaited(nav.push<void>('detail'));
    await t.pumpAndSettle();
    final first = current(t);
    expect(first.category, 'default-category');
    first.chooseCategory(null);
    await t.pump();
    await tab(t, 'more');
    expect(first.mounted, isFalse);
    await tab(t, 'money');
    expect(identical(first, current(t)), isFalse);
    expect(current(t).category, isNull);
    expect(current(t).saved.contains('category'), isTrue);
    nav.key.currentState!.pop();
    await t.pumpAndSettle();
    unawaited(nav.push<void>('detail'));
    await t.pumpAndSettle();
    expect(current(t).saved.contains('category'), isFalse);
    expect(current(t).category, 'default-category');
  });

  testWidgets('tab switch restores subview, year, draft and keyed scroll on a fresh widget', (t) async {
    await boot(t);
    await tab(t, 'money');
    final first = current(t);
    first.choose(2, 2027);
    await t.pump();
    await t.enterText(find.byType(TextField), 'unfinished synthetic note');
    await t.drag(find.byType(ListView), const Offset(0, -420));
    await t.pumpAndSettle();
    final offset = first.scroll.offset;
    expect(offset, greaterThan(0));
    await tab(t, 'more');
    expect(first.mounted, isFalse);
    await tab(t, 'money');
    final restored = current(t);
    expect(identical(first, restored), isFalse);
    expect((restored.tab, restored.year), (2, 2027));
    expect(restored.draft.text, 'unfinished synthetic note');
    expect(restored.scroll.offset, closeTo(offset, 0.1));
    expect(nav.routeNames, ['home', 'txs']);
  });
  testWidgets('Money destinations retain independent UI state and last Money root', (t) async {
    await boot(t);
    await money(t, 'txs');
    current(t).choose(2, 2027);
    await money(t, 'accounts');
    current(t).choose(1, 2028);
    await money(t, 'stats');
    current(t).choose(3, 2029);
    await money(t, 'txs');
    expect((current(t).tab, current(t).year), (2, 2027));
    await money(t, 'accounts');
    expect((current(t).tab, current(t).year), (1, 2028));
    await money(t, 'stats');
    expect((current(t).tab, current(t).year), (3, 2029));
    await tab(t, 'more');
    await tab(t, 'money');
    expect(nav.current, 'stats');
    expect((current(t).tab, current(t).year), (3, 2029));
  });
  testWidgets('nested stack and arguments restore but ordinary Back discards page state', (t) async {
    await boot(t);
    await tab(t, 'money');
    current(t).choose(2, 2027);
    unawaited(nav.push<void>('detail', arguments: {'synthetic': true}));
    await t.pumpAndSettle();
    final settings = ModalRoute.of(current(t).context)!.settings;
    await t.enterText(find.byType(TextField), 'detail draft');
    await tab(t, 'more');
    await tab(t, 'money');
    expect(nav.routeNames, ['home', 'txs', 'detail']);
    expect(identical(ModalRoute.of(current(t).context)!.settings, settings), isTrue);
    expect(ModalRoute.of(current(t).context)!.settings.arguments, {'synthetic': true});
    expect(current(t).draft.text, 'detail draft');
    nav.key.currentState!.pop();
    await t.pumpAndSettle();
    expect((current(t).tab, current(t).year), (2, 2027));
    unawaited(nav.push<void>('detail'));
    await t.pumpAndSettle();
    expect(current(t).draft.text, isEmpty);
  });
  testWidgets('retapping active tab discards subpage state without losing its root state', (t) async {
    await boot(t);
    await tab(t, 'investments');
    current(t).choose(4, 2028);
    unawaited(nav.push<void>('detail'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'draft');
    await tab(t, 'investments');
    expect(nav.current, 'investments');
    expect((current(t).tab, current(t).year), (4, 2028));
    unawaited(nav.push<void>('detail'));
    await t.pumpAndSettle();
    expect(current(t).draft.text, isEmpty);
  });
  testWidgets('same-name route instances have independent buckets', (t) async {
    await boot(t);
    await tab(t, 'money');
    unawaited(nav.push<void>('detail'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'first');
    unawaited(nav.push<void>('detail'));
    await t.pumpAndSettle();
    expect(current(t).draft.text, isEmpty);
    await t.enterText(find.byType(TextField), 'second');
    await tab(t, 'more');
    await tab(t, 'money');
    expect(current(t).draft.text, 'second');
    nav.key.currentState!.pop();
    await t.pumpAndSettle();
    expect(current(t).draft.text, 'first');
  });
  testWidgets('Home-owned subpages restore and active Home retap returns to Home', (t) async {
    await boot(t);
    current(t).choose(1, 2027);
    unawaited(nav.push<void>('report'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'report UI');
    await tab(t, 'more');
    await tab(t, 'home');
    expect(nav.routeNames, ['home', 'report']);
    expect(current(t).draft.text, 'report UI');
    await tab(t, 'home');
    expect(nav.routeNames, ['home']);
    expect((current(t).tab, current(t).year), (1, 2027));
    unawaited(nav.push<void>('report'));
    await t.pumpAndSettle();
    expect(current(t).draft.text, isEmpty);
  });
}
