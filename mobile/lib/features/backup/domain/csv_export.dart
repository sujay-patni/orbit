import 'package:orbit/shared/ledger/domain/models.dart';

/// Spreadsheet-friendly export of all transactions: one header row,
/// every field quoted, rows oldest first. [txsNewestFirst] is the ledger's own order (date descending),
/// which is reversed for export. Amounts use a decimal point and two decimal places.
String transactionsCsv(List<Tx> txsNewestFirst, List<Account> accounts, List<Category> categories) {
  final accountById = {for (final a in accounts) a.id: a};
  final categoryById = {for (final c in categories) c.id: c};
  String q(String v) => '"${v.replaceAll('"', '""')}"';
  String two(int v) => v.toString().padLeft(2, '0');
  String stamp(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  final sb = StringBuffer('Date,Type,Account,To account,Category,Subcategory,Note,Description,Amount,Currency\n');
  for (final t in txsNewestFirst.reversed) {
    final c = categoryById[t.categoryId];
    final p = c?.parentId == null ? null : categoryById[c!.parentId];
    sb
      ..write(
        [
          stamp(t.date),
          t.type,
          accountById[t.accountId]?.name ?? '',
          accountById[t.toAccountId]?.name ?? '',
          (p ?? c)?.name ?? '',
          p != null ? c!.name : '',
          t.note,
          t.description,
          (t.amount / 100.0).toStringAsFixed(2),
          accountById[t.accountId]?.currency ?? '',
        ].map(q).join(','),
      )
      ..write('\n');
  }
  return sb.toString();
}
