import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class BookmarksScreen extends StatelessWidget {
  const BookmarksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final s = store.state;
    final nav = OrbitShell.of(context).nav;
    return PageFrame(
      route: 'bookmarks',
      child: Column(
        children: [
          const OrbitTopBar(title: 'Bookmarks', back: true),
          Expanded(
            child: ListView(
              key: const PageStorageKey('money.bookmarks'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(23, 15, 23, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'How to register Bookmark?',
                        style: TextStyle(fontSize: 14, height: 19 / 14),
                      ),
                      const SizedBox(height: 15),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 49),
                        child: Text(
                          'Open a transaction in Trans. and tap Bookmark next to Delete and Copy. It will appear here as a template you can select when adding another entry.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 16 / 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final b in s.bookmarks)
                  InkWell(
                    onTap: () {
                      final stack = nav.routeNames;
                      final fromEntry = stack.length > 1 && stack[stack.length - 2].startsWith('edit/');
                      if (fromEntry) store.chosenBookmark.value = b;
                      Navigator.pop(context);
                      if (!fromEntry) nav.newTx<void>(preset: 'bm:${b.id}');
                    },
                    child: SizedBox(
                      height: 50,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 15),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    b.note.trim().isEmpty ? s.categoryLabel(b.categoryId) : b.note,
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 19 / 14,
                                    ),
                                  ),
                                  Text(
                                    s.accountById[b.accountId]?.name ?? '',
                                    style: TextStyle(
                                      fontSize: 11,
                                      height: 14 / 11,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (b.amount != null)
                              Text(
                                AmountPrivacy.of(context).show(
                                  money(
                                    b.amount!,
                                    s.accountById[b.accountId]?.currency ?? s.mainCurrency,
                                  ),
                                ),
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 19 / 14,
                                  color: typeColor(b.type),
                                ),
                              ),
                            IconButton(
                              tooltip: 'Remove bookmark',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                if (await confirmDelete(
                                  context,
                                  message: 'Remove bookmark?',
                                )) {
                                  await store.deleteBookmark(b.id);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
