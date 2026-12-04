import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/home/presentation/home_attention.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/home/presentation/home_layout.dart';

HomeCatalogueCard card(String id, int slot, {bool hidden = false}) => HomeCatalogueCard(
  id: id,
  title: id,
  slot: slot,
  defaultHidden: hidden,
  source: HomeCardSource(
    id: id,
    title: id,
    open: PushRoute(id),
    watch: (_) => ValueNotifier<HomeCardState>(const HomeCardLoading()),
  ),
);

final budgets = card('budgets', 10), goals = card('goals', 20), people = card('people', 30);
final trading = card('trading', 50, hidden: true);
final shortcuts = HomeCatalogue.cards.firstWhere((c) => c.id == HomeCatalogue.shortcutsId);
final catalogue = [shortcuts, people, budgets, goals, trading];

List<String> ids(List<HomeCardPlacement> p) => [for (final x in p) x.shown ? x.card.id : '(${x.card.id})'];

HomeQuickActionEntry action(String id, {bool byDefault = false}) => HomeQuickActionEntry(
  HomeQuickAction(id: id, label: id, icon: Icons.add, target: PushRoute(id)),
  byDefault: byDefault,
);

HomeAttentionItem item(String id, int severity, int rank) => HomeAttentionItem(
  id.split('.').first,
  HomeAttention(id: id, text: id, severity: severity, target: PushRoute(id)),
  rank,
);

void main() {
  group('layout', () {
    test('default layout follows the slots; default-hidden cards start hidden', () {
      expect(ids(HomeLayout.empty.resolve(catalogue)), ['budgets', 'goals', 'people', '(trading)', 'shortcuts']);
      expect(HomeLayout.empty.encode(), '');
    });

    test('hide, move and restore default', () {
      final placed = HomeLayout.empty.resolve(catalogue);
      final moved = [placed[2].withShown(false), placed[0], placed[1], placed[3].withShown(true), placed[4]];
      final layout = HomeLayout.decode(HomeLayout.fromPlacements(moved, const ['a']).encode());
      expect(ids(layout.resolve(catalogue)), ['(people)', 'budgets', 'goals', 'trading', 'shortcuts']);
      expect(layout.actions, ['a']);
      expect(HomeLayout.decode('').resolve(catalogue).map((p) => p.card.id), [
        'budgets',
        'goals',
        'people',
        'trading',
        'shortcuts',
      ]);
    });

    test('unknown ids are dropped; a new card lands at its default slot without moving the saved order', () {
      // Saved before goals and trading existed, with the user's own order.
      const saved = HomeLayout(cards: ['shortcuts', 'people', 'gone', 'budgets'], hidden: {'budgets', 'gone'});
      expect(ids(saved.resolve(catalogue)), ['shortcuts', 'people', '(trading)', '(budgets)', 'goals']);
      // Goals (20) follows budgets (10); trading (50) follows people (30), the nearest lower slot placed.
      // A new card with the lowest slot goes first.
      const later = HomeLayout(cards: ['shortcuts', 'people']);
      expect(ids(later.resolve([shortcuts, people, budgets])), ['budgets', 'shortcuts', 'people']);
    });

    test('malformed or foreign text gives the default layout, never an error', () {
      for (final text in ['{', '[]', '{"v":2,"cards":["people"]}', '{"v":1,"cards":"x"}', 'null']) {
        expect(HomeLayout.decode(text).resolve(catalogue).map((p) => p.card.id).first, 'budgets', reason: text);
      }
      expect(HomeLayout.decode('{"v":1,"cards":["people","people",3]}').cards, ['people']);
    });

    test('quick actions: default row, chosen order, unknown dropped, at most 4', () {
      final acts = [
        action('income', byDefault: true),
        action('transfer', byDefault: true),
        action('a'),
        action('b'),
        action('c'),
      ];
      String names(HomeLayout l) => l.resolveActions(acts).map((a) => a.action.id).join(',');
      expect(names(HomeLayout.empty), 'income,transfer');
      expect(names(const HomeLayout(actions: ['c', 'gone', 'income'])), 'c,income');
      expect(names(const HomeLayout(actions: [])), '');
      final five = HomeLayout.fromPlacements(const [], ['a', 'b', 'c', 'income', 'transfer']);
      expect(five.actions, hasLength(4));
      expect(HomeLayout.decode('{"v":1,"actions":["a","b","c","income","transfer"]}').actions, hasLength(4));
    });

    test('offerAction adds once to a saved list with room, marks a full list, skips the default list', () {
      expect(HomeLayout.empty.offerAction('capture.review'), isNull, reason: 'the default list follows byDefault');
      final saved = const HomeLayout(actions: ['money.income']).offerAction('capture.review')!;
      expect(saved.actions, ['money.income', 'capture.review']);
      expect(saved.offered, {'capture.review'});
      expect(saved.offerAction('capture.review'), isNull);
      final removed = HomeLayout(actions: const ['money.income'], offered: saved.offered);
      expect(removed.offerAction('capture.review'), isNull, reason: 'never re-added after removal');
      final full = const HomeLayout(actions: ['a', 'b', 'c', 'd']).offerAction('capture.review')!;
      expect(full.actions, ['a', 'b', 'c', 'd']);
      expect(full.offered, {'capture.review'});
      final had = const HomeLayout(actions: ['capture.review']).offerAction('capture.review')!;
      expect(had.actions, ['capture.review']);
    });

    test('the offered marker round-trips, is optional, and Edit Home keeps it', () {
      const layout = HomeLayout(cards: ['budgets'], actions: ['money.income'], offered: {'capture.review'});
      expect(HomeLayout.decode(layout.encode()), layout);
      expect(HomeLayout.decode(layout.encode()).offered, {'capture.review'});
      // Text written before the marker existed decodes with none; v stays 1, so older builds read the new text.
      expect(HomeLayout.decode('{"v":1,"cards":[],"hidden":[],"actions":["a"]}').offered, isEmpty);
      expect(layout.encode(), contains('"v":1'));
      expect(
        HomeLayout.fromPlacements(layout.resolve(catalogue), const ['money.income'], offered: layout.offered).offered,
        {'capture.review'},
      );
      expect(const HomeLayout(offered: {'x'}).isDefault, isFalse);
    });

    test('the built-in catalogue has Shortcuts last and the Capture shortcut after Income and Transfer', () {
      expect(HomeCatalogue.cards.map((c) => c.id), contains(HomeCatalogue.shortcutsId));
      expect(HomeLayout.empty.resolveActions(HomeCatalogue.actions).map((a) => a.action.label), [
        'Income',
        'Transfer',
        'Review captures',
      ]);
      final targets = [for (final a in HomeCatalogue.actions) (a.action.target as PushRoute).route];
      // + F1 Review captures, + F6 Reserve for a goal (wave 25); neither is a default action.
      expect(targets, ['edit/new?type=income', 'edit/new?type=transfer', 'capture', 'goals']);
    });
  });

  group('attention', () {
    test('severity first, then card order, cap 3 with a total', () {
      final list = HomeAttentionMerge.merge([
        item('people.changed', 2, 2),
        item('budgets.over.food', 3, 0),
        item('capture.review', 1, 99),
        item('goals.short', 2, 1),
        item('budgets.over.fuel', 3, 0),
      ]);
      expect(list.shown.map((i) => i.item.id), ['budgets.over.food', 'budgets.over.fuel', 'goals.short']);
      expect(list.total, 5);
    });

    test('duplicates are listed once; empty means no section', () {
      expect(HomeAttentionMerge.merge([item('a.x', 1, 0), item('a.x', 3, 0)]).total, 1);
      expect(HomeAttentionMerge.merge(const []).isEmpty, isTrue);
    });
  });
}
