import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/home/presentation/home_edit_screen.dart';
import 'package:orbit/features/home/presentation/home_screen.dart';

final Map<String, OrbitPageBuilder> homeRoutes = {
  'home/edit': (context, route) => HomeEditScreen(),
};

final Map<String, OrbitPageBuilder> homeRootRoutes = {
  'home': orbitRoute(bar: true, (context, route) => const HomeRoute()),
};
