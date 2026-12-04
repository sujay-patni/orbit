import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/trading/presentation/trading_forms.dart';
import 'package:orbit/features/trading/presentation/trading_screens.dart';

/// Owned builders. R1 adds the shared registry spread after feature review.
final Map<String, OrbitPageBuilder> tradingRoutes = {
  'trading': orbitRoute(tab: 'investments', bar: true, (_, r) => const TradingHome()),
  'trading/setup': orbitRoute(tab: 'investments', bar: true, (_, r) => const TradingSetupScreen()),
  'trading/new': orbitRoute(tab: 'investments', (_, r) => const AmountEditorReveal(child: TradingFillForm())),
  'trading/deleted': orbitRoute(tab: 'investments', bar: true, (_, r) => const TradingDeletedScreen()),
  'trading/fill/{id}': orbitRoute(
    tab: 'investments',
    (_, r) => AmountEditorReveal(child: TradingFillForm(id: r.params['id'])),
  ),
  'trading/position/{id}': orbitRoute(
    tab: 'investments',
    bar: true,
    (_, r) => TradingPositionScreen(id: r.params['id']!),
  ),
};
