import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/motion.dart';
import 'package:orbit/core/modules/module_state.dart';

/// Route rules.
abstract final class OrbitRoutes {
  static const home = 'home', txs = 'txs', accounts = 'accounts', stats = 'stats';
  static const investments = 'investments', more = 'more', money = 'money';

  static const rootRoutes = {home, txs, accounts, stats, investments, more};
  static const moneyRoutes = [txs, accounts, stats];

  /// Pages that draw the tab bar: the `bar: true` route lines (`orbitRoute` in each registry). Edit,
  /// search, memo, goals, people, rules and privacy have none; a name no route matches has none.
  static bool showsBar(String route) => RouteTable.specOf(route).bar;

  static bool isMoney(String route) => moneyRoutes.contains(route);

  /// The tab a route belongs to, for the bottom bar.
  static String tabOf(String root) => isMoney(root) ? money : root;
}

class OrbitTab {
  const OrbitTab(this.route, this.label, this.icon);
  final String route, label;
  final IconData icon;
}

/// The tabs to draw: Investments drops out while its module is off (F8), leaving three.
List<OrbitTab> visibleTabs(ModuleState modules) => [
  for (final t in orbitTabs)
    if (moduleForRoute(t.route) case final m? when !modules.isOn(m)) ...[] else t,
];

const orbitTabs = [
  OrbitTab(OrbitRoutes.home, 'Home', Icons.home_outlined),
  OrbitTab(OrbitRoutes.money, 'Money', Icons.account_balance_wallet_outlined),
  OrbitTab(OrbitRoutes.investments, 'Investments', Icons.show_chart),
  OrbitTab(OrbitRoutes.more, 'More', Icons.more_horiz),
];

/// In-memory UI values for one route instance. Tab switches retain this object; ordinary Back
/// releases it. Cache plain UI values, never controllers/repositories or durable ledger state.
class OrbitRouteUiState {
  final _values = <String, Object?>{};
  final _scroll = PageStorageBucket();
  T? read<T>(String key) => _values[key] as T?;

  /// An explicit null (for example a None picker choice) is present until removed.
  bool contains(String key) => _values.containsKey(key);
  void remove(String key) => _values.remove(key);
  void write(String key, Object? value) => _values[key] = value;
  static OrbitRouteUiState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RouteUiScope>()?.state;
  static OrbitRouteUiState of(BuildContext context) =>
      maybeOf(context) ?? (throw FlutterError('OrbitRouteUiState requires an OrbitNavigator route.'));
}

class _RouteUiScope extends InheritedWidget {
  const _RouteUiScope({required this.state, required super.child});
  final OrbitRouteUiState state;
  @override
  bool updateShouldNotify(_RouteUiScope old) => !identical(state, old.state);
}

typedef PageBuilder = Widget Function(BuildContext context, RouteSettings settings);

/// One Navigator pushes tab routes over `home` and saves their stacks on tab switches.
/// Each tab's sub-page stack is saved when leaving it and rebuilt instantly when coming back.
class OrbitNavigator extends ChangeNotifier {
  OrbitNavigator(this.pageBuilder, {this.investmentEntryRoute});

  final PageBuilder pageBuilder;
  final String? Function(String txId)? investmentEntryRoute;
  final key = GlobalKey<NavigatorState>();
  late final observer = _StackObserver(this);

  final List<Route<dynamic>> _stack = [];
  // Money destinations have independent saved stacks,.
  final Map<String, List<RouteSettings>> _saved = {};
  final _uiStates = Map<RouteSettings, OrbitRouteUiState>.identity();

  /// Last Money page; the Money tab reopens it.
  String lastMoney = OrbitRoutes.txs;

  List<String> get routeNames => [for (final r in _stack) r.settings.name ?? ''];
  String get current => routeNames.isEmpty ? OrbitRoutes.home : routeNames.last;

  /// The last root route on the stack, otherwise home.
  String get activeRoot {
    for (final n in routeNames.reversed) {
      if (OrbitRoutes.rootRoutes.contains(n)) return n;
    }
    return OrbitRoutes.home;
  }

  bool isBelow(bool Function(String) test, Route<dynamic> route) {
    final i = _stack.indexOf(route);
    return i > 0 && _stack.sublist(i + 1).any((r) => test(r.settings.name ?? ''));
  }

  Route<T> route<T>(RouteSettings settings, {bool instant = false}) {
    final ui = _uiStates.putIfAbsent(settings, OrbitRouteUiState.new);
    return OrbitPageRoute<T>(
      settings: settings,
      instant: instant,
      builder: (_) => _RouteUiScope(
        state: ui,
        child: PageStorage(
          bucket: ui._scroll,
          child: Builder(builder: (context) => pageBuilder(context, settings)),
        ),
      ),
    );
  }

  void _pruneUiStates() {
    final retained = Set<RouteSettings>.identity()
      ..addAll(_stack.map((r) => r.settings))
      ..addAll(_saved.values.expand((s) => s));
    _uiStates.removeWhere((settings, _) => !retained.contains(settings));
  }

  NavigatorState get _nav => key.currentState!;

  Future<T?> push<T>(String name, {Object? arguments}) =>
      _nav.push<T>(route<T>(RouteSettings(name: name, arguments: arguments)));

  /// Opening a trade leg opens its owning investment screen.
  Future<T?> openTx<T>(String id) => push<T>(investmentEntryRoute?.call(id) ?? 'edit/${Uri.encodeComponent(id)}');

  Future<T?> newTx<T>({String? preset, String? type}) {
    final query = {'preset': ?preset, 'type': ?type};
    return push<T>(Uri(path: 'edit/new', queryParameters: query.isEmpty ? null : query).toString());
  }

  void _saveActive() {
    final root = activeRoot;
    if (root == OrbitRoutes.home && _stack.length <= 1) return;
    final i = routeNames.lastIndexOf(root);
    _saved[root] = [for (final r in _stack.sublist(i)) r.settings];
  }

  /// Opens a bottom tab: the saved stack of that tab, or its root. Tapping the active tab while on a
  /// sub-page returns to that tab's root.
  void openTab(String tab) {
    OrbitMotion.switchNow();
    if (tab == OrbitRoutes.tabOf(activeRoot)) {
      final root = activeRoot;
      _nav.popUntil((r) => r.settings.name == root || r.isFirst);
      return;
    }
    _openRoot(tab == OrbitRoutes.money ? lastMoney : tab);
  }

  void _openRoot(String root) {
    _saveActive();
    _nav.popUntil((r) => r.isFirst);
    final saved = _saved.remove(root);
    final stack = root == OrbitRoutes.home
        ? (saved?.skip(1) ?? const <RouteSettings>[])
        : (saved ?? [RouteSettings(name: root)]);
    for (final settings in stack) {
      _nav.push(route<dynamic>(settings, instant: true));
    }
    _pruneUiStates();
  }

  /// Money switch: save/restore each destination independently; always instant.
  void openMoney(String page) {
    OrbitMotion.switchNow();
    if (activeRoot == page) {
      _nav.popUntil((r) => r.settings.name == page || r.isFirst);
      return;
    }
    _openRoot(page);
  }

  void _changed() {
    final root = activeRoot;
    if (OrbitRoutes.isMoney(root)) lastMoney = root;
    // Route changes can be reported while a frame is building; listeners rebuild after it.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }
}

class _StackObserver extends NavigatorObserver {
  _StackObserver(this.nav);
  final OrbitNavigator nav;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    nav._stack.add(route);
    nav._changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    nav._stack.remove(route);
    nav._pruneUiStates();
    nav._changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    nav._stack.remove(route);
    nav._pruneUiStates();
    nav._changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : nav._stack.indexOf(oldRoute);
    if (i >= 0 && newRoute != null) nav._stack[i] = newRoute;
    nav._pruneUiStates();
    nav._changed();
  }
}
