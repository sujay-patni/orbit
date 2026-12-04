import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/search/presentation/filter_screen.dart';
import 'package:orbit/features/search/presentation/search_screen.dart';

final Map<String, OrbitPageBuilder> searchRoutes = {
  'filter/{month}': (context, route) => FilterScreen(month: route.params['month']!),
  'search?q={q}': (context, route) => SearchScreen(initialQuery: route.query['q']),
};
