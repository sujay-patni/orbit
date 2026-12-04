import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';

/// People ⋮ Shared accounts (0.6 F4 PLAN §18.5): every account of type Shared with its Unaccounted, the three
/// defaults you have not set up yet, adding another shared account (Add account with type Shared), Splitwise sync
/// and review, and merging two records of the same person.
class AppsAndSyncScreen extends StatelessWidget {
  const AppsAndSyncScreen({super.key});

  static const route = 'people/apps';
  static const title = 'Shared accounts';

  @override
  Widget build(BuildContext context) => PeopleSourcesBody(
    fallbackRoute: route,
    fallbackTitle: title,
    builder: (context, ready) {
      final s = ready.snapshot;
      final reviews = s.reviews.where((r) => r.state == ReviewState.open).length;
      final missing = [
        for (final k in SourceKind.defaults)
          if (ready.account(k) == null) k,
      ];
      return sharedPage(
        route: route,
        title: title,
        body: ListView(
          children: [
            OrbitSection(
              title: 'Your shared accounts',
              children: [
                if (ready.accounts.isEmpty)
                  const OrbitListRow(headline: 'No shared accounts yet', supporting: 'Add one below'),
                for (final a in ready.accounts)
                  OrbitListRow(
                    headline: a.name,
                    supporting: [
                      ?a.kind.defaultName == null || a.kind.defaultName == a.name ? null : a.kind.defaultName,
                      if (ready.unaccounted(a.kind) != 0) 'Unaccounted' else 'All assigned',
                    ].join(' · '),
                    trailing: ready.unaccounted(a.kind) == 0
                        ? null
                        : sharedMoney(context, ready.unaccounted(a.kind), a.currency),
                    chevron: true,
                    onTap: () => peopleOpen(context, 'people/source/${a.kind.code}'),
                  ),
                OrbitListRow(
                  leading: const Icon(Icons.add),
                  headline: 'Add a shared account',
                  supporting: 'Or change an account\'s type to Shared in Accounts',
                  chevron: true,
                  onTap: () => peopleOpen(context, newSharedAccountRoute),
                ),
              ],
            ),
            if (missing.isNotEmpty)
              OrbitSection(
                title: 'Defaults',
                children: [
                  for (final k in missing)
                    OrbitListRow(
                      headline: 'Set up ${k.defaultName}',
                      supporting: k == SourceKind.splitwise ? 'Bills come from Splitwise sync' : 'Not set up',
                      chevron: true,
                      onTap: () => peopleOpen(context, 'people/source/${k.code}'),
                    ),
                ],
              ),
            if (ready.account(SourceKind.splitwise) != null)
              OrbitSection(
                title: 'Splitwise',
                children: [
                  OrbitListRow(
                    headline: 'Review changes',
                    supporting: reviews == 0 ? 'Nothing to review' : '$reviews waiting',
                    chevron: true,
                    onTap: () => peopleOpen(context, 'people/review'),
                  ),
                  OrbitListRow(
                    headline: 'API key and Sync now',
                    chevron: true,
                    onTap: () => peopleOpen(context, 'people/splitwise'),
                  ),
                  OrbitListRow(
                    headline: 'Starting date',
                    chevron: true,
                    onTap: () => peopleOpen(context, 'people/cutover'),
                  ),
                ],
              ),
            OrbitSection(
              title: 'People',
              children: [
                OrbitListRow(
                  headline: 'Merge people',
                  supporting: 'Two records of the same person become one',
                  chevron: true,
                  onTap: () => peopleOpen(context, 'people/link'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
