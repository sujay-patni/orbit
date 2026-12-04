import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';

/// F3's view of R0b's notification helper, on the Budgets channel only (PLAN 3 B2, 5.1). F3 has no
/// notification code of its own; this only forwards, so tests can swap it.
abstract interface class BudgetNotifier {
  Future<NotificationStatus> status();

  /// Asks for `POST_NOTIFICATIONS`; called only from the "Notify me" toggle.
  Future<bool> requestPermission();
  Future<bool> post({required String key, required String title, required String text, required String route});

  /// The helper the app uses; only tests replace it.
  static BudgetNotifier current = const _OrbitBudgetNotifier();
}

class _OrbitBudgetNotifier implements BudgetNotifier {
  const _OrbitBudgetNotifier();
  static const _n = OrbitPlatform.notifications;
  static const _channel = OrbitNotificationChannel.budgets;
  @override
  Future<NotificationStatus> status() => _n.status(_channel);
  @override
  Future<bool> requestPermission() => _n.requestPermission();
  @override
  Future<bool> post({required String key, required String title, required String text, required String route}) =>
      _n.post(_channel, key: key, title: title, text: text, route: route);
}

/// The notification for a fired [mark], one per budget per period (owner ruling: 100% replaces 80% under the
/// same key): no amounts (R0b), tap opens the budget's period
/// (`budget/{id}/{YYYY-MM}` from the evaluated period) or, for a weekly budget, its history until the weekly detail route lands.
({String key, String title, String text, String route}) alertNotification(BudgetSummary s, BudgetMark mark) {
  final name = OrbitNotifications.isSafeText(s.label) && s.label.length <= 60 ? s.label : 'A budget';
  final text = mark.percent >= 100
      ? '$name has reached its limit for this period'
      : '$name has used ${mark.percent}% of its limit';
  final route = s.detailRoute;
  return (
    key: 'budget-${s.budgetId}-${mark.periodStart}'.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_'),
    title: 'Budget alert',
    text: OrbitNotifications.isSafeText(text) ? text : 'A budget alert needs a look',
    route: OrbitNotifications.isRoute(route) ? route : 'budgets',
  );
}

/// Turning "Notify me" on (PLAN 2.7, B2): the system permission is asked only here, never at startup.
/// Returns null when notifications can be posted, else why the toggle stays off.
Future<String?> optInToNotifications(BudgetNotifier n) async {
  var status = await n.status();
  if (status == NotificationStatus.permissionNeeded) {
    status = await n.requestPermission() ? NotificationStatus.allowed : NotificationStatus.permissionNeeded;
  }
  return switch (status) {
    NotificationStatus.allowed => null,
    NotificationStatus.permissionNeeded =>
      'Notifications stay off: Android permission was not given. Alerts still show in Orbit.',
    NotificationStatus.appBlocked => 'Orbit notifications are off in Android settings. Alerts still show in Orbit.',
    NotificationStatus.channelBlocked =>
      'Budget notifications are off in Android settings. Alerts still show in Orbit.',
    NotificationStatus.unavailable => 'Notifications are not available here. Alerts still show in Orbit.',
  };
}

/// One alert pass (PLAN 5.5): newly crossed thresholds of the current period are claimed as marks first
/// (so each fires once per threshold per period, even if two passes overlap), then only the marks this
/// pass wrote are delivered, by notification only for budgets that opted in. The in-app alert is the
/// mark itself. Never requests permission. Returns the marks this pass claimed.
Future<Set<BudgetMark>> checkBudgetAlerts(
  OrbitRuntime runtime,
  BudgetEngine engine,
  LocalDate today, {
  required int generation,
  BudgetNotifier? notifier,
}) async {
  final fresh = engine.newMarks(today);
  if (fresh.isEmpty) return const {};
  final added = await BudgetStore(runtime, expectedDatasetGeneration: generation).addMarks(fresh);
  final n = notifier ?? BudgetNotifier.current;
  for (final b in engine.inputs.view.budgets) {
    final plan = engine.planOf(b);
    if (!plan.alertsOn || !plan.notify) continue;
    final mine = added.where((m) => m.budgetId == b.id).toList()..sort((a, c) => a.percent.compareTo(c.percent));
    if (mine.isEmpty) continue;
    // One notification per budget per period: the same key, so a later 100% replaces the 80% one.
    final x = alertNotification(engine.summaryFor(b, engine.periodOf(b, today), today), mine.last);
    try {
      await n.post(key: x.key, title: x.title, text: x.text, route: x.route);
    } catch (_) {
      // Delivery is best effort; the in-app alert (the mark) is already saved.
    }
  }
  return added;
}
