import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/help.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/help/data/help_repository.dart';
import 'package:orbit/features/help/domain/help_article.dart';
import 'package:orbit/features/onboarding/onboarding.dart'
    show SampleDataEntry, SampleProfile, currencyChoice, ledgerIsEmpty;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';

/// Help home sections, in order (PLAN §8.2).
const helpSections = [
  'Getting started',
  'Accounts',
  'Money',
  'Stats & review',
  'Goals & budgets',
  'Investments',
  'Trading & practice',
  'Shared money',
  'Capture',
  'Agents',
  'Backup & privacy',
  'Settings',
];

/// The `?` for a screen header: opens [articleId]'s article.
HelpLink helpLinkFor(BuildContext context, {required String articleId, required String topic}) => HelpLink(
  topic: topic,
  iconOnly: true,
  onOpen: () => unawaited(OrbitShell.of(context).nav.push<void>('help/$articleId')),
);

/// A Help `needs:` entry as a rule [Need]: `accounts:2`, `account`, `account:<kind>`, `account:<kind>:<currency>`,
/// `category:<type>`, `platform:<assetKind>`, `module:<id>`, `person`, `holding`. Null when unknown.
Need? needFromSpec(String spec) {
  final p = spec.split(':');
  return switch (p) {
    ['accounts', '2'] => const Need.account(count: 2),
    ['account'] => const Need.account(),
    ['account', final kind] => Need.account(kinds: {kind}),
    ['account', final kind, final currency] => Need.account(kinds: {kind}, currency: currency),
    ['category', final type] => Need.category(type),
    ['platform', final kind] => Need.platform(kind),
    ['module', final id] => switch (OrbitModule.byId(id)) {
      final m? => Need.module(m),
      null => null,
    },
    ['person'] => const Need.person(),
    ['holding'] => const Need.holding(),
    _ => null,
  };
}

class _ArticlesLoader extends StatefulWidget {
  const _ArticlesLoader({required this.builder});
  final Widget Function(BuildContext context, List<HelpArticle> articles) builder;

  @override
  State<_ArticlesLoader> createState() => _ArticlesLoaderState();
}

class _ArticlesLoaderState extends State<_ArticlesLoader> {
  late Future<List<HelpArticle>> _articles;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _articles = HelpRepository(DefaultAssetBundle.of(context)).all();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<HelpArticle>>(
    future: _articles,
    builder: (context, snap) {
      if (snap.hasError) return const ErrorState(message: 'Help could not be opened.');
      if (!snap.hasData) return const LoadingState(spinner: false, label: 'Loading Help…');
      return widget.builder(context, snap.data!);
    },
  );
}

/// More → Help: search, then articles by section.
class HelpHomeScreen extends StatefulWidget {
  const HelpHomeScreen({super.key});
  static const route = 'help';

  @override
  State<HelpHomeScreen> createState() => _HelpHomeScreenState();
}

class _HelpHomeScreenState extends State<HelpHomeScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final modules = ModuleScope.of(context);
    final sample = SampleDataEntry.maybeOf(context);
    final ledger = sample == null ? null : LedgerScope.of(context).state;
    final currency = ledger != null && ledgerIsEmpty(ledger) ? currencyChoice(ledger.mainCurrency) : null;
    return PageFrame(
      route: HelpHomeScreen.route,
      child: OrbitScaffold(
        title: 'Help',
        leading: OrbitLeading.back,
        body: _ArticlesLoader(
          builder: (context, articles) {
            final q = _query.text.trim();
            final results = HelpSearch.search(articles, q);
            void open(HelpArticle a) => unawaited(OrbitShell.of(context).nav.push<void>('help/${a.id}'));
            OrbitListRow row(HelpArticle a, {bool showOff = false}) {
              final runs = q.isEmpty ? const <(String, bool)>[] : HelpSearch.titleRuns(a.title, q);
              final highlighted = Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700);
              return OrbitListRow(
                key: ValueKey('help.${a.id}'),
                headline: a.title,
                headlineSpan: runs.any((run) => run.$2)
                    ? TextSpan(
                        children: [
                          for (final (text, matched) in runs) TextSpan(text: text, style: matched ? highlighted : null),
                        ],
                      )
                    : null,
                supporting: showOff ? 'Turned off in Features' : null,
                chevron: true,
                onTap: () => open(a),
              );
            }

            bool off(HelpArticle a) => switch (a.module) {
              final id? => switch (OrbitModule.byId(id)) {
                final m? => !modules.isOn(m),
                null => false,
              },
              null => false,
            };
            return ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.s, OrbitSpacing.gutter, 0),
                  child: TextField(
                    controller: _query,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search help'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (q.isEmpty && sample != null && ledger != null && currency != null)
                  OrbitSection(
                    children: [
                      OrbitListRow(
                        leading: const Icon(Icons.science_outlined),
                        headline: 'Try sample data',
                        chevron: true,
                        onTap: () => unawaited(
                          sample.enter(
                            SampleProfile(
                              currency: currency,
                              grouping: ledger.settings.digitGrouping,
                              today: LocalDate.today(),
                              investments: modules.isOn(OrbitModule.investments),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (q.isNotEmpty)
                  results.isEmpty
                      ? const EmptyState(
                          title: 'No articles match.',
                          message: "Try 'account' or 'transfer'.",
                          compact: true,
                        )
                      : OrbitSection(
                          title: 'Results',
                          // Search finds every article; an off module's article says so instead of hiding.
                          children: [for (final a in results) row(a, showOff: off(a))],
                        )
                else
                  for (final section in helpSections)
                    if (articles.where((a) => a.section == section && !off(a)).toList() case final list
                        when list.isNotEmpty)
                      OrbitSection(
                        title: section,
                        children: [for (final a in list..sort((x, y) => x.order.compareTo(y.order))) row(a)],
                      ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One article: What it is → What you need first (ticked from your data) → Steps → Questions → Related.
class HelpArticleScreen extends StatelessWidget {
  const HelpArticleScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => PageFrame(
    route: 'help/$id',
    child: _ArticlesLoader(
      builder: (context, articles) {
        final a = articles.where((x) => x.id == id).firstOrNull;
        if (a == null) {
          return const OrbitScaffold(
            title: 'Help',
            leading: OrbitLeading.back,
            body: EmptyState(title: 'This article is not available.'),
          );
        }
        return OrbitScaffold(
          title: a.title,
          leading: OrbitLeading.back,
          body: ListView(
            padding: const EdgeInsets.only(bottom: OrbitSpacing.xxl),
            children: [
              ..._body(context, a),
              if (a.related.isNotEmpty)
                OrbitSection(
                  title: 'Related',
                  children: [
                    for (final r in a.related)
                      if (articles.where((x) => x.id == r).firstOrNull case final rel?)
                        OrbitListRow(
                          headline: rel.title,
                          chevron: true,
                          onTap: () => unawaited(OrbitShell.of(context).nav.push<void>('help/${rel.id}')),
                        ),
                  ],
                ),
            ],
          ),
        );
      },
    ),
  );

  /// The blocks, with the "What you need first" list replaced by live ticks when the article has needs.
  List<Widget> _body(BuildContext context, HelpArticle a) {
    final out = <Widget>[];
    var inNeeds = false;
    for (final b in a.blocks) {
      if (b is HelpHeading) {
        inNeeds = b.text == 'What you need first';
        out.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OrbitSpacing.gutter,
              OrbitSpacing.l,
              OrbitSpacing.gutter,
              OrbitSpacing.xs,
            ),
            child: Semantics(
              header: true,
              child: Text(
                b.text,
                style: b.level == 2 ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
        );
        if (inNeeds && a.needs.isNotEmpty) out.add(_needs(context, a));
        continue;
      }
      if (inNeeds && a.needs.isNotEmpty && b is HelpList) continue; // shown as live ticks above
      out.add(HelpBlockView(block: b));
    }
    return out;
  }

  Widget _needs(BuildContext context, HelpArticle a) {
    final facts = context.getInheritedWidgetOfExactType<LedgerScope>() == null ? null : prereqFactsOf(context);
    return OrbitSection(
      children: [
        for (final spec in a.needs)
          if (needFromSpec(spec) case final need?)
            Builder(
              builder: (context) {
                final p = switch (need) {
                  AccountNeed(count: 2) => PrereqRules.of(OrbitFeature.transfer).single,
                  _ => PrereqRules.forField(need),
                };
                final met = facts?.meets(need) ?? false;
                return OrbitListRow(
                  key: ValueKey('need.$spec'),
                  leading: Icon(met ? Icons.check_circle : Icons.radio_button_unchecked),
                  headline: met ? _metLabel(need) : p.missingText,
                  trailing: met
                      ? null
                      : TextButton(
                          onPressed: () => unawaited(openPrereq(context, p)),
                          style: TextButton.styleFrom(minimumSize: const Size(64, OrbitDimensions.touchTarget)),
                          child: Text(p.createLabel),
                        ),
                );
              },
            ),
      ],
    );
  }

  static String _metLabel(Need n) => switch (n) {
    AccountNeed(count: 2) => 'You have two accounts for this',
    AccountNeed() => 'You have the account this needs',
    CategoryNeed() => 'You have a category for this',
    PlatformNeed() => 'Your platform is set up',
    ModuleNeed(:final module) => '${module.label} is on',
    PersonNeed() => 'You have people to share with',
    HoldingNeed() => 'You have something to sell',
  };
}

/// Draws one block of the Help Markdown subset with the theme's text styles.
class HelpBlockView extends StatelessWidget {
  const HelpBlockView({super.key, required this.block});
  final HelpBlock block;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    const pad = EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.xs);
    return switch (block) {
      HelpHeading(:final text) => Padding(
        padding: pad,
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      ),
      HelpParagraph(:final spans) => Padding(padding: pad, child: _rich(context, spans, style)),
      HelpList(:final ordered, :final items) => Padding(
        padding: pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, item) in items.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 28, child: Text(ordered ? '${i + 1}.' : '•', style: style)),
                    Expanded(child: _rich(context, item, style)),
                  ],
                ),
              ),
          ],
        ),
      ),
    };
  }

  Widget _rich(BuildContext context, List<HelpSpan> spans, TextStyle? style) {
    final link = style?.copyWith(
      color: Theme.of(context).colorScheme.primary,
      decoration: TextDecoration.underline,
    );
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (final s in spans)
            TextSpan(
              text: s.text,
              style: s.link != null
                  ? link
                  : s.bold
                  ? style?.copyWith(fontWeight: FontWeight.w600)
                  : s.italic
                  ? style?.copyWith(fontStyle: FontStyle.italic)
                  : null,
              recognizer: s.link == null ? null : (TapGestureRecognizer()..onTap = () => _open(context, s.link!)),
            ),
        ],
      ),
    );
  }

  static void _open(BuildContext context, String link) {
    final nav = OrbitShell.of(context).nav;
    if (link.startsWith('help:')) {
      unawaited(nav.push<void>('help/${link.substring(5)}'));
    } else {
      unawaited(nav.push<void>(link.substring(6)));
    }
  }
}
