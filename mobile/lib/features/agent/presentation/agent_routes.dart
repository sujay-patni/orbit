import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/agent/presentation/agent_gateway_screen.dart';
import 'package:orbit/features/agent/presentation/agent_history_screen.dart';
import 'package:orbit/features/agent/presentation/agent_screens.dart';

final Map<String, OrbitPageBuilder> agentRoutes = {
  'agents': orbitRoute((context, route) => const AgentsScreen(), tab: 'more'),
  'agents/gateway': orbitRoute((context, route) => const AgentGatewayScreen(), tab: 'more'),
  'agents/gateway/activity': orbitRoute((context, route) => const AgentGatewayActivityScreen(), tab: 'more'),
  'agents/connect': orbitRoute((context, route) => const AgentConnectionScreen(), tab: 'more'),
  // Before 'agents/{id}': the first matching pattern wins.
  'agents/history': orbitRoute((context, route) => const AgentHistoryScreen(), tab: 'more'),
  'agents/{id}': orbitRoute((context, route) => AgentConnectionScreen(connectionId: route.params['id']), tab: 'more'),
};
