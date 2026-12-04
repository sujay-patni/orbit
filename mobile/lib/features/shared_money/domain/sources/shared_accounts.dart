/// 0.6 F4 shared accounts (PLAN §18.3 A, §18.11): which ledger accounts are shared ledgers, and which
/// [SourceKind] each one is. Pure: no database, no clock.
library;

import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// One shared account: its key in shared-money records and its ledger account.
class SharedAccount {
  const SharedAccount(this.kind, this.account);
  final SourceKind kind;
  final Account account;

  String get name => account.name;
  String get currency => account.currency;

  @override
  bool operator ==(Object other) => other is SharedAccount && other.kind == kind && other.account == account;
  @override
  int get hashCode => Object.hash(kind, account);
}

abstract final class SharedAccounts {
  /// Name comparison for the defaults: case and spaces ignored ("Split Karo" is Splitkaro).
  static String normalized(String name) => name.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  /// Whether [account] is of type Shared (its group's kind).
  static bool isSharedType(OrbitData ledger, Account account) =>
      ledger.groups.any((g) => g.id == account.groupId && g.kind == GroupKind.shared);

  /// Every shared account, in account order. An account is shared when it is of type Shared, or when shared-money
  /// records already use it (a 0.5 binding, or records keyed by it), so records never lose their account.
  ///
  /// Its kind: the stored binding; else `account:<id>` when records already use that key; else a default whose
  /// name matches (case and spaces ignored) and that nothing else holds yet; else `account:<id>`. A default
  /// therefore never gets a second account: your own account named Splitkaro *is* Splitkaro.
  static List<SharedAccount> of(SourcesSnapshot s, OrbitData ledger) {
    final accounts = [...ledger.accounts.where((a) => !a.deleted)]
      ..sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.id.compareTo(b.id));
    final bound = {for (final b in s.bindings) b.accountId: b.kind};
    final claimed = {for (final b in s.bindings) b.kind};
    final used = s.sourceAccountIds;
    final out = <SharedAccount>[];
    for (final a in accounts) {
      final kind = bound[a.id];
      if (kind != null) {
        out.add(SharedAccount(kind, a));
        continue;
      }
      if (!used.contains(a.id) && !isSharedType(ledger, a)) continue;
      final own = SourceKind.account(a.id);
      if (used.contains(a.id)) {
        out.add(SharedAccount(own, a));
        continue;
      }
      final match = SourceKind.defaults
          .where((d) => !claimed.contains(d) && normalized(d.defaultName!) == normalized(a.name))
          .firstOrNull;
      if (match != null) claimed.add(match);
      out.add(SharedAccount(match ?? own, a));
    }
    return out;
  }

  /// The shared account keyed [kind], if it exists.
  static SharedAccount? find(SourcesSnapshot s, OrbitData ledger, SourceKind kind) =>
      of(s, ledger).where((a) => a.kind == kind).firstOrNull;

  /// [s] with a stored binding for every default that a Shared account matches by name (§18.11 item 3: the
  /// binding is stored on the first shared-money save). Never creates or merges a ledger account.
  static SourcesSnapshot bindDefaults(SourcesSnapshot s, OrbitData ledger) {
    final missing = [
      for (final a in of(s, ledger))
        if (a.kind.isDefault && s.accountOf(a.kind) == null) SourceBinding(kind: a.kind, accountId: a.account.id),
    ];
    return missing.isEmpty ? s : s.copyWith(bindings: [...s.bindings, ...missing]);
  }

  /// Ledger accounts that may never be the bank side of a shared record: every shared account.
  static Set<String> accountIds(SourcesSnapshot s, OrbitData ledger) => {
    for (final a in of(s, ledger)) a.account.id,
    ...s.sourceAccountIds,
  };
}
