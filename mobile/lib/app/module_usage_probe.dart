import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/modules/module_state.dart';

/// Which optional modules have data (F8 PLAN §6.1 "default (upgrade)"): a module with data starts on, so
/// an upgrade or restore keeps what the person already uses. Reads only whether each table has a row.
Future<ModuleUsage> probeModuleUsage(OrbitDatabase db) async {
  Future<bool> any(String table) async =>
      (await db.customSelect('SELECT EXISTS(SELECT 1 FROM $table) AS present').getSingle()).read<int>('present') == 1;
  final tables = {
    OrbitModule.investments: ['investment_records'],
    OrbitModule.trading: ['trading_records', 'paper_records'],
    OrbitModule.shared: ['shared_records', 'shared_source_records'],
    OrbitModule.capture: ['capture_records', 'capture_items'],
    OrbitModule.agents: ['agent_connections', 'agent_remote_grants'],
  };
  final withData = <OrbitModule>{};
  for (final e in tables.entries) {
    for (final t in e.value) {
      if (await any(t)) {
        withData.add(e.key);
        break;
      }
    }
  }
  return ModuleUsage(withData);
}
