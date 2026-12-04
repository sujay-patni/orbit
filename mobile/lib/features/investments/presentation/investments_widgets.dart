import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/design_system.dart' show OrbitListRow;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

InvestmentRepository investments(BuildContext c) => InvestmentRepository.of(LedgerScope.of(c).runtime);
String shown(BuildContext c, int paise) => AmountPrivacy.of(c).show(money(paise));
String signed(BuildContext c, int paise) => '${paise > 0 ? '+' : ''}${shown(c, paise)}';
Color pnlColor(BuildContext context, int value) => value > 0
    ? OrbitTokens.of(context).income
    : value < 0
    ? OrbitTokens.of(context).expense
    : Theme.of(context).colorScheme.onSurface;
String dayLabel(int at) {
  final d = DateTime.fromMillisecondsSinceEpoch(at);
  const months = [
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
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String decimal(ExactDecimal value) => value.stripTrailingZeros().toPlainString();
String priceShown(BuildContext c, ExactDecimal? v) =>
    v == null ? '—' : AmountPrivacy.of(c).show('₹${decimal(v.setScale(2, Rounding.halfUp))}');
Map<String, int> todayBalances(LedgerView s) => balancesThrough(s.txs, LocalDate.today());
OrbitData orbitData(LedgerView s) => OrbitData(
  groups: s.groups,
  accounts: s.accounts,
  categories: s.categories,
  txs: s.txs,
  recurring: s.recurring,
  currencies: s.currencies,
);

/// A summary card's key–value line: dim label, value end-aligned (DESIGN-OVERHAUL §3.2; 3a alignment fix).
Widget cardLine(BuildContext context, String label, Widget value, {Key? key}) => Padding(
  key: key,
  padding: const EdgeInsets.only(top: OrbitSpacing.s),
  child: Row(
    children: [
      Expanded(child: Text(label, style: OrbitText.dim(context, OrbitText.row))),
      const SizedBox(width: OrbitSpacing.m),
      Flexible(
        child: Align(alignment: AlignmentDirectional.centerEnd, child: value),
      ),
    ],
  ),
);

void navigate(BuildContext c, String route) => OrbitShell.of(c).nav.push<void>(route);
String instrumentRoute(String id) => 'investments/instrument/${Uri.encodeComponent(id)}';
String tradeRoute(String id) => 'investments/trade/${Uri.encodeComponent(id)}';
const migrationRoute = 'investments/migrate';
String unaccountedRoute(String accountId) => 'investments/unaccounted/${Uri.encodeComponent(accountId)}';
String ipoRoute(String id) => 'investments/ipo/${Uri.encodeComponent(id)}';
String sipFormRoute([String? platform]) =>
    Uri(path: 'investments/sip/new', queryParameters: platform == null ? null : {'platform': platform}).toString();
String editTradeRoute(String id) => 'investments/trade/${Uri.encodeComponent(id)}/edit';

/// [platform]: the platform selected on Investments home; it answers the wizard's Platform step (B2).
/// [unaccounted]: a Stocks or Mutual funds account whose Unaccounted pays for (or receives) the trade.
String newTradeRoute([String? id, TradeSide? side, String? platform, String? unaccounted]) {
  final query = {
    'instrument': ?id,
    if (side != null) 'side': side.code,
    'platform': ?platform,
    'unaccounted': ?unaccounted,
  };
  return Uri(
    path: 'investments/new',
    queryParameters: query.isEmpty ? null : query,
  ).toString();
}

String tradeSummary(BuildContext c, Trade t) => isWriteOff(t)
    ? '${t.quantity ?? ''} written off'.trim()
    : t.quantity != null
    ? '${t.quantity} @ ${AmountPrivacy.of(c).show('₹${t.price}')}'
    : t.legs.any((l) => l.role == PostingRole.contribution)
    ? 'Contribution'
    : t.side == TradeSide.buy
    ? 'Amount invested'
    : 'Amount redeemed';
String roleLabel(PostingRole r) => switch (r) {
  PostingRole.purchase => 'Purchase money',
  PostingRole.buyCharges => 'Buy charges',
  PostingRole.sale => 'Sale money',
  PostingRole.realisedGain => 'Profit',
  PostingRole.realisedLoss => 'Loss',
  PostingRole.sellCharges => 'Sell charges',
  PostingRole.ipoBlock => 'IPO money blocked',
  PostingRole.ipoRefund => 'IPO refund',
  PostingRole.contribution => 'Contribution',
  PostingRole.writeOff => 'Written off',
};

/// The Investments home header: the summary card scrolls away, the tabs and chip line stay pinned.
@immutable
class InvestmentListHeader {
  const InvestmentListHeader({required this.top, required this.pinned});
  final Widget top;
  final List<Widget> pinned;
}

/// One Investments home tab's list (DESIGN-OVERHAUL §3.2): [header] first — its card scrolls with the rows while
/// its tabs and chips stay under the bar — then [children], with room for the FAB at the end. Each list keeps its
/// own scroll position.
class InvestmentHomeList extends StatelessWidget {
  const InvestmentHomeList({super.key, this.header, required this.children});
  final InvestmentListHeader? header;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final h = header;
    return CustomScrollView(
      slivers: [
        if (h != null) ...[
          SliverToBoxAdapter(child: h.top),
          PinnedHeaderSliver(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: h.pinned,
              ),
            ),
          ),
        ],
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 88),
          sliver: SliverList.list(children: children),
        ),
      ],
    );
  }
}

class InvestmentPage extends StatelessWidget {
  const InvestmentPage({
    super.key,
    required this.route,
    required this.title,
    required this.child,
    this.back = true,
    this.actions = const [],
    this.onBack,
  });
  final String route, title;
  final Widget child;
  final bool back;
  final List<Widget> actions;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => PageFrame(
    route: route,
    onBack: onBack,
    child: Column(
      children: [
        OrbitTopBar(title: title, back: back, actions: actions, onBack: onBack),
        Expanded(child: child),
      ],
    ),
  );
}

class InvestmentLoading extends StatelessWidget {
  const InvestmentLoading({super.key, required this.view, required this.child});
  final InvestmentView view;
  final Widget child;
  @override
  Widget build(BuildContext context) => !view.ready
      ? const EmptyNote('Loading investments…')
      : view.error != null
      ? EmptyNote(view.error!)
      : child;
}

class InvestmentLabelValue extends StatelessWidget {
  const InvestmentLabelValue(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      Text(value, style: const TextStyle(fontSize: 16)),
    ],
  );
}

/// One trade as a flat row (DESIGN-OVERHAUL §3.2): "Buy · name", date and summary, the amount on the right —
/// neutral for a buy (money moved into the holding), income for a sale — then an inset hairline.
class InvestmentTradeRow extends StatelessWidget {
  const InvestmentTradeRow({
    super.key,
    required this.trade,
    required this.name,
  });
  final Trade trade;
  final String name;
  @override
  Widget build(BuildContext context) {
    final tokens = OrbitTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OrbitListRow(
          headline: '${trade.side == TradeSide.buy ? 'Buy' : 'Sell'} · $name',
          supporting:
              '${dayLabel(trade.at)} · ${tradeSummary(context, trade)}${trade.origin == TradeOrigin.sip ? ' · unconfirmed SIP' : ''}',
          trailing: Text(
            shown(context, trade.grossPaise),
            maxLines: 1,
            softWrap: false,
            style: OrbitText.amount.copyWith(
              color: trade.side == TradeSide.buy ? tokens.transfer : tokens.income,
            ),
          ),
          onTap: () => navigate(context, tradeRoute(trade.id)),
        ),
        Divider(
          height: 1,
          thickness: 1,
          indent: OrbitSpacing.gutter,
          endIndent: OrbitSpacing.gutter,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ],
    );
  }
}

class InvestmentSummaryCard extends StatelessWidget {
  const InvestmentSummaryCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: OrbitTokens.of(context).gridLine, width: .5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

Widget summaryHead(BuildContext context, String label, String value, [Color? color]) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      label,
      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
    const SizedBox(height: 4),
    Text(value, style: TextStyle(fontSize: 24, color: color ?? Theme.of(context).colorScheme.onSurface)),
  ],
);
Widget summaryLine(BuildContext context, String label, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
      Text(value, style: const TextStyle(fontSize: 14)),
    ],
  ),
);
