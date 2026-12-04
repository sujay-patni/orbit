import 'package:flutter/widgets.dart';

import 'package:orbit/shared/ledger/data/ledger_store.dart';

/// Gives pages the one [LedgerStore]; pages that read `LedgerScope.of(context).state` rebuild on change.
class LedgerScope extends InheritedNotifier<LedgerStore> {
  const LedgerScope({super.key, required LedgerStore store, required super.child}) : super(notifier: store);

  static LedgerStore of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LedgerScope>()!.notifier!;

  /// Without listening (for actions in callbacks).
  static LedgerStore read(BuildContext context) => context.getInheritedWidgetOfExactType<LedgerScope>()!.notifier!;
}
