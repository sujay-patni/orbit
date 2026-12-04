import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/investments/presentation/pnl_screen.dart';

/// F8 owns this file (R1 ruling 36a). Investments tab, bottom bar shown.
final Map<String, OrbitPageBuilder> pnlRoutes = {
  pnlRoute: orbitRoute(bar: true, (context, route) => const PnlScreen()),
  'investments/pnl/sale/{id}': orbitRoute(
    bar: true,
    (context, route) => PnlSaleScreen(id: route.params['id']!),
  ),
};
