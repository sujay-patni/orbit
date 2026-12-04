import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/transactions/presentation/bookmarks_screen.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_screen.dart';
import 'package:orbit/features/transactions/presentation/memo_screen.dart';
import 'package:orbit/features/transactions/presentation/needs_category_screen.dart';
import 'package:orbit/features/transactions/presentation/transactions_screen.dart';
import 'package:orbit/features/transactions/presentation/trash_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show TxType;

final Map<String, OrbitPageBuilder> transactionsRoutes = {
  'entries/needs-category': orbitRoute(bar: false, (context, route) => const NeedsCategoryScreen()),
  'txs': orbitRoute(bar: true, (context, route) => const TransactionsScreen()),
  // Editing reveals amounts; save feedback still follows the read-only (parent) setting.
  'edit/{id}?preset={preset}&type={type}': (context, route) {
    final type = route.query['type'];
    return AmountEditorReveal(
      child: EntryScreen(
        id: route.params['id'] == 'new' ? null : route.params['id'],
        preset: route.query['preset'],
        initialType: {TxType.income, TxType.expense, TxType.transfer}.contains(type) ? type : null,
        feedbackHidden: AmountPrivacy.of(context).hidden,
      ),
    );
  },
  'memo/{id}': (context, route) => MemoEditScreen(id: route.params['id']),
  'bookmarks': orbitRoute(bar: true, (context, route) => const BookmarksScreen()),
  'trash': orbitRoute(bar: true, (context, route) => const TrashScreen()),
};
