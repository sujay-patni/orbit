import 'package:flutter/foundation.dart';

/// Optional parts of Orbit a person can turn off (F8, PLAN §6). The core (Home, Money, Accounts, Stats,
/// Goals, Budgets, Backup, Settings, Help) is always on. Tax is not listed in 0.6 (D5).
///
/// [id] is stored in `Settings.modules` and travels in backups: never rename or reuse one.
enum OrbitModule {
  investments('investments', 'Investments', 'Stocks, funds and other things you own.'),
  trading('trading', 'Trading & practice', 'Practise with pretend money or track a trading wallet.'),
  shared('shared', 'Shared money', 'People, bill splits, lending and Splitwise or Splitkaro.'),
  capture('capture', 'Capture', 'Turns bank messages into entries for you to review.'),
  agents('agents', 'Agents', 'Connect an agent through a gateway or on this computer.');

  const OrbitModule(this.id, this.label, this.description);
  final String id, label, description;

  static OrbitModule? byId(String id) => values.where((m) => m.id == id).firstOrNull;
}

/// The choices stored in `Settings.modules`: `investments:on,trading:off,…`.
///
/// A module missing from the text has not been chosen, so it follows the data (on when it has data).
/// '' means nothing was chosen. Unknown ids (a newer Orbit's module) are kept on re-encode.
@immutable
class ModuleSelection {
  const ModuleSelection(this.choices, {this.unknown = const {}});

  final Map<OrbitModule, bool> choices;

  /// Entries this Orbit does not know, kept so a backup round trip does not drop them.
  final Map<String, String> unknown;

  static ModuleSelection decode(String text) {
    final choices = <OrbitModule, bool>{};
    final unknown = <String, String>{};
    for (final part in text.split(',')) {
      final i = part.indexOf(':');
      if (i <= 0) continue;
      final id = part.substring(0, i).trim(), value = part.substring(i + 1).trim();
      final module = OrbitModule.byId(id);
      if (module == null) {
        if (RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id) && (value == 'on' || value == 'off')) unknown[id] = value;
      } else if (value == 'on' || value == 'off') {
        choices[module] = value == 'on';
      }
    }
    return ModuleSelection(choices, unknown: unknown);
  }

  /// Modules in declaration order, then unknown ids sorted, so equal choices encode identically.
  String encode() => [
    for (final m in OrbitModule.values)
      if (choices[m] case final on?) '${m.id}:${on ? 'on' : 'off'}',
    for (final id in unknown.keys.toList()..sort()) '$id:${unknown[id]}',
  ].join(',');

  ModuleSelection withChoice(OrbitModule m, bool on) => ModuleSelection({...choices, m: on}, unknown: unknown);

  @override
  bool operator ==(Object other) => other is ModuleSelection && other.encode() == encode();
  @override
  int get hashCode => encode().hashCode;
}

/// Which modules have data (computed by the app from the database). A module with data defaults to on.
@immutable
class ModuleUsage {
  const ModuleUsage(this.withData);
  static const none = ModuleUsage({});
  final Set<OrbitModule> withData;

  @override
  bool operator ==(Object other) => other is ModuleUsage && setEquals(other.withData, withData);
  @override
  int get hashCode => Object.hashAllUnordered(withData);
}

/// Whether each optional module is on. Turning a module off hides it; its data is never touched.
@immutable
class ModuleState {
  const ModuleState({this.selection = const ModuleSelection({}), this.usage = ModuleUsage.none});

  ModuleState.fromSetting(String setting, {ModuleUsage usage = ModuleUsage.none})
    : this(selection: ModuleSelection.decode(setting), usage: usage);

  /// Every module on: for tests and screens that do not care.
  static const allOn = ModuleState(
    selection: ModuleSelection({
      OrbitModule.investments: true,
      OrbitModule.trading: true,
      OrbitModule.shared: true,
      OrbitModule.capture: true,
      OrbitModule.agents: true,
    }),
  );

  final ModuleSelection selection;
  final ModuleUsage usage;

  /// The person's choice, else on when the module has data (upgrades and restores keep what they use;
  /// a fresh install has none, so everything optional starts off: D3).
  bool isOn(OrbitModule m) => selection.choices[m] ?? usage.withData.contains(m);

  /// The setting text after switching [m]; a choice equal to what the data implies is still written,
  /// because the person made it.
  String settingWith(OrbitModule m, bool on) => selection.withChoice(m, on).encode();

  @override
  bool operator ==(Object other) => other is ModuleState && other.selection == selection && other.usage == usage;
  @override
  int get hashCode => Object.hash(selection, usage);
}

/// The module a route belongs to, by its first path segment; null for the always-on core.
/// Home's quick actions, More's tiles and deep links use this to hide or explain an off module.
OrbitModule? moduleForRoute(String route) {
  final first = Uri.parse(route).pathSegments.firstOrNull ?? '';
  return switch (first) {
    'investments' => OrbitModule.investments,
    'trading' => OrbitModule.trading,
    'people' || 'personal-spending' => OrbitModule.shared,
    'capture' => OrbitModule.capture,
    'agents' || 'pcManager' => OrbitModule.agents,
    _ => null,
  };
}
