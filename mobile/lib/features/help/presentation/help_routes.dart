import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/help/presentation/help_screens.dart';

/// The Help centre (F8): More → Help, and each article (`help/<id>`) for `?` links and `help:` links.
final Map<String, OrbitPageBuilder> helpRoutes = {
  HelpHomeScreen.route: orbitRoute(bar: true, tab: 'more', (context, route) => const HelpHomeScreen()),
  'help/{id}': orbitRoute(tab: 'more', (context, route) => HelpArticleScreen(id: route.params['id']!)),
};
