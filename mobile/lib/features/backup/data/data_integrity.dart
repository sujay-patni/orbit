import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Read-only checks. A missing historical definition is different
/// from an unusable posting account. Findings have stable codes, messages, ordering, and samples.
enum Severity { blocking, warning }

class Finding {
  const Finding(
    this.code,
    this.severity,
    this.table,
    this.message,
    this.count,
    this.sampleIds,
  );
  final String code;
  final Severity severity;
  final String table;
  final String message;
  final int count;
  final List<String> sampleIds;

  @override
  String toString() => 'Finding($code, ${severity.name}, $table, $count, $sampleIds)';
}

class IntegrityReport {
  const IntegrityReport(this.findings);
  final List<Finding> findings;
  bool get canReplace => findings.every((f) => f.severity != Severity.blocking);
  int get blockingCount => findings.where((f) => f.severity == Severity.blocking).fold(0, (s, f) => s + f.count);
  int get warningCount => findings.where((f) => f.severity == Severity.warning).fold(0, (s, f) => s + f.count);
}

abstract final class DataIntegrity {
  static IntegrityReport inspect(OrbitData data) {
    // Group by code, severity, table and message in first-seen order.
    final found =
        <
          String,
          ({
            String code,
            Severity severity,
            String table,
            String message,
            List<String> ids,
            List<int> count,
          })
        >{};
    void issue(
      String code,
      String table,
      String id,
      String message, {
      bool blocking = false,
    }) {
      final severity = blocking ? Severity.blocking : Severity.warning;
      final key = '$code\u0000${severity.index}\u0000$table\u0000$message';
      final s = found.putIfAbsent(
        key,
        () => (
          code: code,
          severity: severity,
          table: table,
          message: message,
          ids: <String>[],
          count: [0],
        ),
      );
      s.count[0]++;
      s.ids
        ..add(id)
        ..sort();
      if (s.ids.length > 20) s.ids.removeLast();
    }

    Set<String> ids(String table, Iterable<String> values) {
      final seen = <String>{};
      for (final id in values) {
        if (isBlank(id)) {
          issue(
            'blank_id',
            table,
            id,
            'A record has an empty identifier.',
            blocking: true,
          );
        }
        if (!seen.add(id)) {
          issue(
            'duplicate_id',
            table,
            id,
            'Multiple records use the same identifier.',
            blocking: true,
          );
        }
      }
      return seen;
    }

    final groups = ids('groups', data.groups.map((e) => e.id));
    final accounts = ids('accounts', data.accounts.map((e) => e.id));
    final categories = ids('categories', data.categories.map((e) => e.id));
    ids('txs', data.txs.map((e) => e.id));
    final recurring = ids('recurring', data.recurring.map((e) => e.id));
    final currencies = ids('currencies', data.currencies.map((e) => e.code));
    ids('bookmarks', data.bookmarks.map((e) => e.id));
    ids('budgets', data.budgets.map((e) => e.id));
    final tags = ids('tags', data.tags.map((e) => e.id));
    ids('memos', data.memos.map((e) => e.id));

    void currency(String table, String id, String? code) {
      if (code != null && !currencies.contains(code)) {
        issue(
          'missing_currency',
          table,
          id,
          'A currency definition is missing.',
          blocking: true,
        );
      }
    }

    void category(String table, String id, String? ref) {
      if (ref != null && !categories.contains(ref)) {
        issue(
          'missing_historical_category',
          table,
          id,
          'A category definition is missing; history is preserved.',
        );
      }
    }

    void tagRefs(String table, String id, String refs) {
      if (refs.split(',').any((t) => !isBlank(t) && !tags.contains(t))) {
        issue(
          'missing_historical_tag',
          table,
          id,
          'Some historical tags no longer have a definition.',
        );
      }
    }

    const types = {TxType.income, TxType.expense, TxType.transfer};
    void posting(
      String table,
      String id,
      String type,
      String? account,
      String? destination,
    ) {
      if (!types.contains(type)) {
        issue(
          'invalid_type',
          table,
          id,
          'The entry type is unsupported.',
          blocking: true,
        );
      }
      if (!accounts.contains(account)) {
        issue(
          'missing_account',
          table,
          id,
          'The posting account is missing.',
          blocking: true,
        );
      }
      if (type == TxType.transfer && !accounts.contains(destination)) {
        issue(
          'missing_transfer_destination',
          table,
          id,
          'The transfer destination is missing.',
          blocking: true,
        );
      }
      if (type == TxType.transfer && account == destination) {
        issue(
          'self_transfer',
          table,
          id,
          'The transfer uses the same account for both legs.',
        );
      }
    }

    for (final c in data.currencies) {
      if (!c.rate.isFinite || c.rate <= 0) {
        issue(
          'invalid_rate',
          'currencies',
          c.code,
          'Exchange rates must be finite and positive.',
          blocking: true,
        );
      }
    }
    if ((data.accounts.isNotEmpty || data.currencies.isNotEmpty) && data.currencies.where((c) => c.main).length != 1) {
      issue(
        'main_currency_count',
        'currencies',
        '',
        'A populated dataset must have one main currency.',
        blocking: true,
      );
    }
    for (final a in data.accounts) {
      if (!groups.contains(a.groupId)) {
        issue(
          'missing_group',
          'accounts',
          a.id,
          'The account group is missing.',
          blocking: true,
        );
      }
      currency('accounts', a.id, a.currency);
      if (a.payFromAccountId != null && !accounts.contains(a.payFromAccountId)) {
        issue(
          'missing_payment_account',
          'accounts',
          a.id,
          'The saved card payment account is missing.',
        );
      }
      if ([
        a.statementDay,
        a.paymentDay,
      ].whereType<int>().any((d) => d < 1 || d > 31)) {
        issue(
          'invalid_card_day',
          'accounts',
          a.id,
          'A statement or payment day is outside 1–31.',
          blocking: true,
        );
      }
    }

    final parent = {for (final c in data.categories) c.id: c.parentId};
    // Colour each path once: linear traversal even for a very deep malformed category chain.
    final visited = <String>{};
    for (final c in data.categories) {
      if (c.type != TxType.income && c.type != TxType.expense) {
        issue(
          'invalid_type',
          'categories',
          c.id,
          'The category type is unsupported.',
          blocking: true,
        );
      }
      if (c.parentId != null && !categories.contains(c.parentId)) {
        issue(
          'missing_parent',
          'categories',
          c.id,
          'The category parent is missing.',
        );
      }
      if (!visited.contains(c.id)) {
        final path = <String>{}; // LinkedHashSet
        String? at = c.id;
        while (at != null && categories.contains(at) && !visited.contains(at) && path.add(at)) {
          at = parent[at];
        }
        if (at != null && path.contains(at)) {
          issue(
            'category_cycle',
            'categories',
            at,
            'Category parents form a cycle.',
            blocking: true,
          );
        }
        visited.addAll(path);
      }
    }

    final accountCurrency = {for (final a in data.accounts) a.id: a.currency};
    for (final t in data.txs) {
      posting('txs', t.id, t.type, t.accountId, t.toAccountId);
      category('txs', t.id, t.categoryId);
      currency('txs', t.id, t.currency);
      tagRefs('txs', t.id, t.tags);
      if (t.originalAmount != null && !t.originalAmount!.isFinite) {
        issue(
          'invalid_original_amount',
          'txs',
          t.id,
          'The original amount is not finite.',
          blocking: true,
        );
      }
      if (t.amount == int64Min || t.toAmount == int64Min) {
        issue(
          'amount_overflow',
          'txs',
          t.id,
          'This amount cannot be safely negated.',
          blocking: true,
        );
      }
      if (t.recurringId != null && !recurring.contains(t.recurringId)) {
        issue(
          'missing_historical_recurring',
          'txs',
          t.id,
          'The original recurring definition was removed; the transaction is retained.',
        );
      }
      if (t.type == TxType.transfer &&
          t.toAmount == null &&
          accountCurrency[t.accountId] != accountCurrency[t.toAccountId]) {
        issue(
          'uncertain_transfer_amount',
          'txs',
          t.id,
          'The transfer crosses currencies without a recorded destination amount.',
        );
      }
      final part = t.splitPart, total = t.splitTotal;
      if (t.splitId == null && (part != null || total != null) ||
          t.splitId != null && (part == null || total == null || total < 2 || part < 1 || part > total)) {
        issue(
          'invalid_split',
          'txs',
          t.id,
          'Instalment part or total is inconsistent.',
        );
      }
    }
    groupByOrdered(
      data.txs.where((t) => t.splitId != null),
      (Tx t) => t.splitId,
    ).forEach((_, parts) {
      final totals = parts.map((t) => t.splitTotal).toSet();
      final numbers = parts.map((t) => t.splitPart).whereType<int>().toList();
      if (totals.length != 1 || numbers.toSet().length != numbers.length) {
        issue(
          'inconsistent_split_group',
          'txs',
          parts.first.id,
          'Instalment totals or part numbers disagree.',
        );
      } else if (parts.first.splitTotal != parts.length) {
        issue(
          'incomplete_split_group',
          'txs',
          parts.first.id,
          'Some instalments are absent; entries may have been deleted.',
        );
      }
    });
    groupByOrdered(
      data.txs.where((t) => t.feeId != null),
      (Tx t) => t.feeId,
    ).forEach((_, linked) {
      final transfers = linked.where((t) => t.type == TxType.transfer).toList();
      final fees = linked.where((t) => t.type == TxType.expense).toList();
      if (transfers.length != 1 ||
          fees.length != 1 ||
          linked.length != 2 ||
          transfers.first.accountId != fees.first.accountId) {
        issue(
          'uncertain_fee_link',
          'txs',
          linked.first.id,
          'The fee link is incomplete or inconsistent; a linked entry may have been deleted.',
        );
      }
    });

    final frequencies = {for (final f in Frequency.all) f.$1};
    for (final r in data.recurring) {
      posting('recurring', r.id, r.type, r.accountId, r.toAccountId);
      category('recurring', r.id, r.categoryId);
      currency('recurring', r.id, r.currency);
      tagRefs('recurring', r.id, r.tags);
      if (r.active && !frequencies.contains(r.frequency)) {
        issue(
          'invalid_frequency',
          'recurring',
          r.id,
          'An active schedule has an unsupported frequency.',
          blocking: true,
        );
      }
    }
    for (final b in data.bookmarks) {
      if (!types.contains(b.type)) {
        issue(
          'invalid_type',
          'bookmarks',
          b.id,
          'The template type is unsupported.',
          blocking: true,
        );
      }
      if (b.accountId != null && !accounts.contains(b.accountId) ||
          b.toAccountId != null && !accounts.contains(b.toAccountId)) {
        issue(
          'missing_template_account',
          'bookmarks',
          b.id,
          'A template account is missing.',
        );
      }
      category('bookmarks', b.id, b.categoryId);
    }
    for (final b in data.budgets) {
      category('budgets', b.id, b.categoryId);
      if (!isBlank(b.periods) &&
          b.periods.split(',').any((entry) {
            final pair = entry.split(':');
            if (pair.length != 2 || pair[0].length != 6 || parseInt32OrNull(pair[0]) == null) {
              return true;
            }
            final month = parseInt32OrNull(pair[0].substring(4));
            return month == null || month < 1 || month > 12 || parseIntOrNull(pair[1]) == null;
          })) {
        issue(
          'invalid_budget_period',
          'budgets',
          b.id,
          'A monthly budget amount cannot be read.',
          blocking: true,
        );
      }
    }
    final s = data.settings;
    if (s != null &&
        (s.monthStartDay < 1 ||
            s.monthStartDay > 31 ||
            !{
              Settings.weekendNone,
              Settings.weekendPrevFriday,
              Settings.weekendNextMonday,
            }.contains(s.monthStartWeekend) ||
            !{
              Settings.cardAtTime,
              Settings.cardLumpSum,
            }.contains(s.cardDisplay) ||
            !{
              Settings.repeatOnDate,
              Settings.repeatFirstOfMonth,
            }.contains(s.repeatTiming))) {
      issue(
        'invalid_settings',
        'settings',
        '',
        'A portable setting has an unsupported value.',
        blocking: true,
      );
    }

    final findings = [
      for (final f in found.values)
        Finding(
          f.code,
          f.severity,
          f.table,
          f.message,
          f.count[0],
          List.unmodifiable(f.ids),
        ),
    ];
    return IntegrityReport(
      sortedStable(findings, (a, b) {
        final bySeverity = a.severity.index.compareTo(b.severity.index);
        if (bySeverity != 0) return bySeverity;
        final byTable = a.table.compareTo(b.table);
        return byTable != 0 ? byTable : a.code.compareTo(b.code);
      }),
    );
  }
}
