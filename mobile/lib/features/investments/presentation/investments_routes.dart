import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/presentation/account_migration_screen.dart';
import 'package:orbit/features/investments/presentation/investment_details.dart';
import 'package:orbit/features/investments/presentation/investments_home.dart';
import 'package:orbit/features/investments/presentation/ipo_screen.dart';
import 'package:orbit/features/investments/presentation/setup_screen.dart';
import 'package:orbit/features/investments/presentation/sip_ipo_forms.dart';
import 'package:orbit/features/investments/presentation/trade_wizard/trade_wizard_screen.dart';
import 'package:orbit/features/investments/presentation/unaccounted_screen.dart';

/// A live trade takes precedence over IPO event ownership.
String? investmentEntryRoute(OrbitRuntime runtime, String txId) {
  final s = InvestmentRepository.of(runtime).view.value.snapshot;
  final trade = s.trades.where((t) => !t.trashed && t.legs.any((l) => l.txId == txId)).firstOrNull;
  if (trade != null) return 'investments/trade/${Uri.encodeComponent(trade.id)}';
  final ipo = s.ipos.where((a) => a.events.any((e) => e.txId == txId || e.pnlTxId == txId)).firstOrNull;
  return ipo == null ? null : 'investments/ipo/${Uri.encodeComponent(ipo.id)}';
}

/// M3 owns this file. Investments: investments graph (setup, instrument, trade, new, SIP, IPO).
/// Literal new-IPO route precedes the parameter route; Keep query names and path IDs stable.
final Map<String, OrbitPageBuilder> investmentsRoutes = {
  'investments': orbitRoute(bar: true, (context, route) => const InvestmentsHome()),
  'investments/setup?kind={kind}': orbitRoute(
    bar: true,
    (context, route) => InvestmentSetupScreen(
      preset: PlatformHolds.values.where((holds) => holds.assetKind == route.query['kind']).firstOrNull,
    ),
  ),
  'investments/instrument/{id}': orbitRoute(bar: true, (context, route) => InstrumentScreen(id: route.params['id']!)),
  'investments/trade/{id}': orbitRoute(bar: true, (context, route) => TradeScreen(id: route.params['id']!)),
  'investments/trade/{id}/edit': (context, route) => TradeWizardScreen(editTradeId: route.params['id']),
  'investments/new?instrument={instrument}&side={side}&platform={platform}&unaccounted={unaccounted}':
      (context, route) => TradeWizardScreen(
        instrumentId: route.query['instrument'],
        initialSide: route.query['side'] == 'SELL' ? TradeSide.sell : TradeSide.buy,
        platformId: route.query['platform'],
        unaccountedAccountId: route.query['unaccounted'],
      ),
  'investments/unaccounted/{account}': (context, route) => UnaccountedScreen(accountId: route.params['account']!),
  'investments/migrate': (context, route) => const AccountMigrationScreen(),
  'investments/sip/new?platform={platform}': (context, route) => SipFormScreen(platformId: route.query['platform']),
  'investments/ipo/new': (context, route) => const IpoApplyScreen(),
  'investments/ipo/{id}': orbitRoute(bar: true, (context, route) => IpoScreen(id: route.params['id']!)),
};
