import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/transactions/presentation/entry_list_screen.dart';

final Map<String, OrbitPageBuilder> commonRoutes = {
  'entries': (context, route) => EntryListScreen(
    args: route.arguments is EntryListArgs ? route.arguments as EntryListArgs : null,
  ),
};
