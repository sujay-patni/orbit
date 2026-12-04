import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart' show DebtDirection;
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/apps_and_sync_screen.dart';
import 'package:orbit/features/shared_money/presentation/assign_screen.dart';
import 'package:orbit/features/shared_money/presentation/party_form_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_cutover_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_home_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_link_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_review_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_splitwise_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_unassigned_screen.dart';
import 'package:orbit/features/shared_money/presentation/person_screen.dart';
import 'package:orbit/features/shared_money/presentation/record_shared_money_screen.dart';

/// People routes (0.6 F4). `people` is the People / Groups screen; `people/record` the "What happened?" flow;
/// `people/older` the read-only 0.3 records (D4). R1 owns the shared registry; F4 never edits it.
final Map<String, OrbitPageBuilder> peopleRoutes = {
  'people?item={item}': orbitRoute(
    tab: 'more',
    (context, route) => PeopleHomeScreen(initialItemId: route.query['item']),
  ),
  'people/record': orbitRoute(
    tab: 'more',
    (context, route) => RecordSharedMoneyScreen(
      mode: route.query['mode'],
      person: route.query['person'],
      group: route.query['group'],
      tx: route.query['tx'],
      bill: route.query['bill'],
      account: route.query['account'],
    ),
  ),
  'people/new/{kind}': orbitRoute(
    tab: 'more',
    (context, route) => PartyFormScreen(
      group: route.params['kind'] == 'group',
      initialSource: route.query['source'],
      initialMember: route.query['member'],
    ),
  ),
  'people/edit/{id}': orbitRoute(tab: 'more', (context, route) => PartyFormScreen(editId: route.params['id'])),
  'people/apps': orbitRoute(tab: 'more', (context, route) => const AppsAndSyncScreen()),
  'people/older': orbitRoute(
    tab: 'more',
    (context, route) => PeopleScreen(
      readOnly: true,
      initialItemId: route.query['item'],
      initialCurrency: route.query['currency'],
      initialDirection: DebtDirection.values.where((d) => d.code == route.query['direction']).firstOrNull,
    ),
  ),
  'people/cutover': orbitRoute(tab: 'more', (context, route) => const PeopleCutoverScreen()),
  'people/link': orbitRoute(tab: 'more', (context, route) => const PeopleLinkScreen()),
  'people/splitwise': orbitRoute(tab: 'more', (context, route) => const PeopleSplitwiseScreen()),
  'people/review': orbitRoute(tab: 'more', (context, route) => const PeopleReviewScreen()),
  'people/source/{source}': orbitRoute(tab: 'more', (context, route) {
    final source = _source(route.params['source']);
    return source == null
        ? peopleSourcePage(route.name, 'People', const ErrorState(message: 'This shared account is not available.'))
        : PeopleSourceScreen(source: source);
  }),
  'people/unassigned/{source}': orbitRoute(tab: 'more', (context, route) {
    final source = _source(route.params['source']);
    return source == null
        ? peopleSourcePage(route.name, 'People', const ErrorState(message: 'This shared account is not available.'))
        : PeopleUnassignedScreen(source: source);
  }),
  'people/assign/{source}': orbitRoute(tab: 'more', (context, route) {
    final source = _source(route.params['source']);
    return source == null
        ? peopleSourcePage(route.name, 'People', const ErrorState(message: 'This shared account is not available.'))
        : AssignScreen(source: source);
  }),
  'people/counterparty/{id}': orbitRoute(tab: 'more', (context, route) => PersonScreen(id: route.params['id']!)),
};

/// A shared account key from a route (`splitwise`, `splitkaro`, `borrow` or `account:<id>`), or null.
SourceKind? _source(String? code) {
  try {
    return code == null ? null : SourceKind.of(code);
  } on FormatException {
    return null;
  }
}
