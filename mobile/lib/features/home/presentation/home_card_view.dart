import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/blocks.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitTokens;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/home/presentation/home_attention.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_card_observation.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

// Home draws every owner's card the same way (decision D2 = A) and formats and masks every figure
// itself (contract section 1). The frame and attention rows are F9's S1 blocks (SummaryCard, AttentionRow,
// ViewAllRow), and Loading / Unavailable are F9's compact LoadingState / ErrorState. The card lines stay Home's
// own (narrow-layout fallback, counts and notes never masked, lines without a value) until F9's SummaryLine
// covers those (owner decision 18 Nov; asked of R1).

/// Opens a card's or an attention item's destination; Home never saves anything.
void openHomeTarget(OrbitNavigator nav, HomeTarget target) => switch (target) {
  PushRoute(:final route) => nav.push<void>(route),
  MoneyPage(:final page) => nav.openMoney(page),
  OpenTab(:final tab) => nav.openTab(tab),
};

/// The text for a value; amounts and percentages are masked while amounts are hidden.
String homeValueText(HomeValue v, AmountPrivacy privacy) => switch (v) {
  HomeAmount(:final minor, :final currency) => privacy.show(
    money(minor, currency),
  ),
  HomeAmountRatio(:final minor, :final ofMinor, :final currency) =>
    '${privacy.show(money(minor, currency))} of ${privacy.show(money(ofMinor, currency))}',
  HomePercent(:final percent) => privacy.show('$percent%'),
  HomeCount(:final count) => '$count',
};

/// Attention text with `{amount}` filled in, or masked.
String homeAttentionText(HomeAttention a, AmountPrivacy privacy) {
  final amount = a.amount;
  return amount == null ? a.text : a.text.replaceAll('{amount}', homeValueText(amount, privacy));
}

// Theme tokens, not the dark-only MoneyColors constants, so signed amounts keep 4.5:1 in light mode too.
Color _tone(BuildContext context, HomeTone t) => switch (t) {
  HomeTone.normal => Theme.of(context).colorScheme.onSurface,
  HomeTone.good => OrbitTokens.of(context).income,
  HomeTone.bad => OrbitTokens.of(context).expense,
};

TextStyle _dim(BuildContext context) => OrbitText.dim(context, OrbitText.caption);

/// Shared outline for Home's cards: F9's [SummaryCard] with Home's body under the title.
class HomeCardFrame extends StatelessWidget {
  const HomeCardFrame({
    super.key,
    required this.title,
    required this.child,
    this.onTap,
    this.practice = false,
    this.padded = true,
  });
  final String title;
  final Widget child;
  final VoidCallback? onTap;
  final bool practice;

  /// False when [child] insets itself ([HomeCardBody] does, for F9's compact states).
  final bool padded;
  @override
  Widget build(BuildContext context) => SummaryCard(
    title: title,
    practice: practice,
    onTap: onTap,
    body: padded ? homeCardInset(child) : child,
  );
}

/// The inset of a Home card's lines under the title.
Widget homeCardInset(Widget child) => Padding(
  padding: const EdgeInsets.fromLTRB(
    OrbitSpacing.l,
    OrbitSpacing.s,
    OrbitSpacing.l,
    0,
  ),
  child: child,
);

/// One owner card. Listens to its own source, so a change rebuilds this card only.
class HomeSourceCard extends StatelessWidget {
  const HomeSourceCard({
    super.key,
    required this.card,
    required this.observation,
  });
  final HomeCatalogueCard card;
  final HomeCardObservation observation;

  @override
  Widget build(BuildContext context) {
    final nav = OrbitShell.of(context).nav;
    final source = card.source!;
    return ValueListenableBuilder<HomeCardState>(
      valueListenable: observation,
      builder: (context, state, _) => HomeCardFrame(
        title: source.practice ? source.title : card.title,
        practice: source.practice,
        padded: false,
        onTap: () => openHomeTarget(nav, switch (state) {
          HomeCardReady(open: final target?) => target,
          _ => source.open,
        }),
        child: HomeCardBody(
          state: state,
          today: LocalDate.today(),
          onRetry: observation.retry,
          onSetUp: (t) => openHomeTarget(nav, t),
        ),
      ),
    );
  }
}

class HomeCardBody extends StatelessWidget {
  const HomeCardBody({
    super.key,
    required this.state,
    required this.today,
    required this.onRetry,
    required this.onSetUp,
  });
  final HomeCardState state;
  final LocalDate today;
  final VoidCallback onRetry;
  final ValueChanged<HomeTarget> onSetUp;

  /// Extra lines are dropped, not squeezed (contract section 1).
  static const maxLines = 3;

  @override
  Widget build(BuildContext context) {
    final privacy = AmountPrivacy.of(context);
    return switch (state) {
      // Static, so a Home with a slow source still settles in tests and reads the same to TalkBack.
      HomeCardLoading() => const LoadingState(compact: true, spinner: false),
      HomeCardUnavailable(:final reason, :final retryable) => ErrorState(
        message: reason,
        onRetry: retryable ? onRetry : null,
        retryLabel: 'Retry',
        compact: true,
      ),
      HomeCardNotSetUp(:final prompt, :final target) => homeCardInset(
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => onSetUp(target),
            child: Text(prompt),
          ),
        ),
      ),
      HomeCardReady(
        :final lines,
        :final asOf,
        :final freshness,
        :final coverage,
      ) =>
        homeCardInset(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in lines.take(maxLines))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final label = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line.label, style: OrbitText.on(context, OrbitText.row)),
                          if (line.note case final note?) Text(note, style: _dim(context)),
                        ],
                      );
                      final value = line.value;
                      final amount = value == null
                          ? null
                          : Text(
                              homeValueText(value, privacy),
                              style: OrbitText.amount.copyWith(
                                color: _tone(context, line.tone),
                              ),
                            );
                      if (constraints.maxWidth < 340 || MediaQuery.textScalerOf(context).scale(14) > 21) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [label, ?amount],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: label),
                          if (amount != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 10),
                              child: amount,
                            ),
                        ],
                      );
                    },
                  ),
                ),
              if (_footer(asOf, freshness, coverage) case final footer?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(footer, style: _dim(context)),
                ),
            ],
          ),
        ),
    };
  }

  String? _footer(LocalDate asOf, String? freshness, String? coverage) {
    final parts = [
      if (asOf != today) freshness ?? 'As of ${asOf.day} ${_months[asOf.month - 1]}',
      ?coverage,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Needs attention" (always second; absent when empty). Three items, then "View all (n)".
class HomeAttentionSection extends StatefulWidget {
  const HomeAttentionSection({super.key, required this.items, this.onItemOpened});
  final List<HomeAttentionItem> items;
  final ValueChanged<HomeAttention>? onItemOpened;
  @override
  State<HomeAttentionSection> createState() => _HomeAttentionSectionState();
}

class _HomeAttentionSectionState extends State<HomeAttentionSection> {
  var _all = false;
  @override
  Widget build(BuildContext context) {
    final list = HomeAttentionMerge.merge(
      widget.items,
      limit: _all ? 1 << 30 : HomeAttentionMerge.cap,
    );
    if (list.isEmpty) return const SizedBox.shrink();
    final nav = OrbitShell.of(context).nav;
    final privacy = AmountPrivacy.of(context);
    return SummaryCard(
      title: 'Needs attention',
      body: Padding(
        padding: const EdgeInsets.only(top: OrbitSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final i in list.shown)
              AttentionRow(
                text: homeAttentionText(i.item, privacy),
                severity: i.item.severity >= 3 ? OrbitTone.negative : OrbitTone.dim,
                onTap: () {
                  widget.onItemOpened?.call(i.item);
                  openHomeTarget(nav, i.item.target);
                },
              ),
            if (list.total > list.shown.length)
              ViewAllRow(
                count: list.total,
                onTap: () => setState(() => _all = true),
              ),
          ],
        ),
      ),
    );
  }
}
