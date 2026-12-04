import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_gateway_store.dart';

AgentGatewayRuntime gatewayRuntime(OrbitRuntime runtime) => AgentGatewayRuntime(
  db: runtime.db,
  boundary: runtime.boundary,
  datasetGeneration: runtime.datasetGeneration,
  replacingDataset: runtime.replacingDataset,
  readinessChanges: runtime.startup,
  isReady: () => runtime.startup.value is StartupReady,
  sampleMode: runtime.sampleMode,
);
