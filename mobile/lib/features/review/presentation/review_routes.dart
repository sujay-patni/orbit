import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/features/review/presentation/monthly_review_screen.dart';

YearMonth? _month(String? text) {
  if (text == null || !ReviewNote.monthPattern.hasMatch(text) || text.startsWith('0000')) return null;
  return YearMonth.parse(text);
}

final Map<String, OrbitPageBuilder> reviewRoutes = {
  // No bottom bar; belongs to the Money tab (PLAN.md 5.6, screens C2).
  'monthly-review?month={month}': orbitRoute(
    (context, route) => MonthlyReviewScreen(initialMonth: _month(route.query['month'])),
    tab: 'money',
  ),
};
