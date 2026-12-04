import 'package:orbit/features/onboarding/domain/setup_presets.dart';
import 'package:uuid/uuid.dart';

enum SetupStep { welcome, currency, numbers, accounts, categories, features, done }

/// Device-local progress. The session id gives setup's rows stable identities even if a step
/// commits just before the process is interrupted. Neither the checkpoint nor ownership travels.
class SetupProgress {
  const SetupProgress({required this.session, this.step = SetupStep.welcome, this.categories = CategorySet.starter});

  factory SetupProgress.start() => SetupProgress(session: const Uuid().v4());

  final String session;
  final SetupStep step;
  final CategorySet categories;

  SetupProgress advance(SetupStep next, {CategorySet? categories}) =>
      SetupProgress(session: session, step: next, categories: categories ?? this.categories);

  String accountId(String kind) => _id('account:$kind');
  String openingId(String kind) => _id('opening:$kind');
  String categoryId(String type, String? parent, String name) => _id('category:$type:$parent:$name');

  String _id(String key) => const Uuid().v5(Namespace.url.value, 'orbit:setup:$session:$key');

  String encode() => '$session|${step.name}|${categories.name}';

  static SetupProgress? decode(String? value) {
    final parts = value?.split('|');
    if (parts == null || parts.length != 3 || parts.first.isEmpty) return null;
    final step = SetupStep.values.where((step) => step.name == parts[1]).firstOrNull;
    final categories = CategorySet.values.where((set) => set.name == parts[2]).firstOrNull;
    if (step == null || categories == null) return null;
    return SetupProgress(session: parts.first, step: step, categories: categories);
  }
}
