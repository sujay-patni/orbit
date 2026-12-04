/// Pure rules for F5 shared sources (PLAN.md §2–§5). No database, no network, no clock.
///
/// The repository (and, once F10's saving slice lands, `store.atomic`) turns a [BillPlan] into entries.
/// Everything here is deterministic so a retried or repeated action produces the same plan.
library;

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/sources/shared_accounts.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// One ledger entry a bill needs. [date] is an epoch day; the saver turns it into local midnight.
class ProposedEntry {
  const ProposedEntry({
    required this.role,
    required this.type,
    required this.accountId,
    this.toAccountId,
    required this.amount,
    required this.date,
    this.categoryId,
    required this.title,
  });
  final EntryRole role;
  final String type, accountId;
  final String? toAccountId;
  final int amount, date;
  final String? categoryId;
  final String title;

  /// Whether [t] already says what this entry should say (type, accounts, amount, day, category).
  bool matches(Tx t) =>
      t.type == type &&
      t.accountId == accountId &&
      t.toAccountId == toAccountId &&
      t.amount == amount &&
      (toAccountId == null || (t.toAmount ?? t.amount) == amount) &&
      LocalDate.fromEpochMs(t.date).epochDay == date &&
      (type != TxType.expense || t.categoryId == categoryId);

  @override
  bool operator ==(Object other) =>
      other is ProposedEntry &&
      other.role == role &&
      other.type == type &&
      other.accountId == accountId &&
      other.toAccountId == toAccountId &&
      other.amount == amount &&
      other.date == date &&
      other.categoryId == categoryId &&
      other.title == title;
  @override
  int get hashCode => Object.hash(role, type, accountId, toAccountId, amount, date, categoryId, title);
  @override
  String toString() => 'ProposedEntry(${role.code} $type $accountId→$toAccountId $amount day $date cat $categoryId)';
}

sealed class EntryChange {
  const EntryChange();
}

class CreateEntry extends EntryChange {
  const CreateEntry(this.entry);
  final ProposedEntry entry;
  @override
  bool operator ==(Object other) => other is CreateEntry && other.entry == entry;
  @override
  int get hashCode => entry.hashCode;
  @override
  String toString() => 'Create($entry)';
}

class UpdateEntry extends EntryChange {
  const UpdateEntry(this.txId, this.entry);
  final String txId;
  final ProposedEntry entry;
  @override
  bool operator ==(Object other) => other is UpdateEntry && other.txId == txId && other.entry == entry;
  @override
  int get hashCode => Object.hash(txId, entry);
  @override
  String toString() => 'Update($txId, $entry)';
}

/// Moves the entry to the bin (F5 never deletes outright).
class TrashEntry extends EntryChange {
  const TrashEntry(this.txId);
  final String txId;
  @override
  bool operator ==(Object other) => other is TrashEntry && other.txId == txId;
  @override
  int get hashCode => txId.hashCode;
  @override
  String toString() => 'Trash($txId)';
}

/// Releases the entry from the bill but keeps it, rewritten as [entry] (example E "turn back into an expense").
class ReleaseEntry extends EntryChange {
  const ReleaseEntry(this.txId, this.entry);
  final String txId;
  final ProposedEntry entry;
  @override
  bool operator ==(Object other) => other is ReleaseEntry && other.txId == txId && other.entry == entry;
  @override
  int get hashCode => Object.hash(txId, entry);
  @override
  String toString() => 'Release($txId, $entry)';
}

/// Example E: what happens to the transfer you made when a bill you paid is deleted.
enum PaidTransferChoice { turnBackIntoExpense, keepAsOwed, delete }

/// What you chose on a review item or a manual form.
class AcceptChoices {
  const AcceptChoices({
    this.bankAccountId,
    this.categoryId,
    this.counterpartyId,
    this.paid,
    this.owed,
    this.privateDate,
    this.paidTransferChoice,
    this.adopt = const {},
  });

  /// The real account that paid or received. Needed whenever money moves through a bank.
  final String? bankAccountId;
  final String? categoryId;

  /// Counterparty when Splitwise left it open (a non-group bill with several friends).
  final String? counterpartyId;

  /// Your part in the account's currency, for a bill in another currency (review kind needsAmount).
  final int? paid, owed;
  final int? privateDate;
  final PaidTransferChoice? paidTransferChoice;

  /// Existing unlinked entries to adopt instead of creating new ones, by role (examples B and F, cutover).
  final Map<EntryRole, String> adopt;
}

/// The whole effect of one action on one bill: its new record and the entry changes, applied together.
class BillPlan {
  const BillPlan({required this.bill, required this.changes, required this.roles});
  final SourceBill bill;
  final List<EntryChange> changes;

  /// Role links after the change (entries created by [changes] get theirs once their id is known).
  final List<RoleLink> roles;
  bool get touchesBank => changes.any(
    (c) => switch (c) {
      CreateEntry(:final entry) ||
      UpdateEntry(:final entry) ||
      ReleaseEntry(:final entry) => entry.type == TxType.transfer,
      TrashEntry() => true,
    },
  );
}

class CounterpartyBalance {
  const CounterpartyBalance({
    required this.source,
    required this.counterpartyId,
    required this.currency,
    required this.amount,
  });
  final SourceKind source;

  /// Null = bills accepted without a counterparty.
  final String? counterpartyId;
  final String currency;

  /// Positive: they owe you. Negative: you owe them.
  final int amount;
  @override
  bool operator ==(Object other) =>
      other is CounterpartyBalance &&
      other.source == source &&
      other.counterpartyId == counterpartyId &&
      other.currency == currency &&
      other.amount == amount;
  @override
  int get hashCode => Object.hash(source, counterpartyId, currency, amount);
  @override
  String toString() => 'Balance(${source.code} $counterpartyId $currency $amount)';
}

/// "Orbit's Splitwise account ₹X vs what F5's bills explain" (D4, D5). [unassigned] = older entries without a person.
class Reconciliation {
  const Reconciliation({required this.accountBalance, required this.assigned});
  final int accountBalance, assigned;
  int get unassigned => accountBalance - assigned;
}

class SyncResult {
  const SyncResult(this.snapshot, this.added);
  final SourcesSnapshot snapshot;
  final int added;
}

abstract final class SourcesEngine {
  // ---------------------------------------------------------------- entries

  /// The entries a bill needs (PLAN §2). Throws [RuleViolation] when a bank account is needed but missing.
  static List<ProposedEntry> entriesFor(SourceBill b, String sourceAccountId) {
    require(b.paid >= 0 && b.owed >= 0, 'Amounts cannot be negative.');
    if (b.paid == 0 && b.owed == 0) return const [];
    // A private month moves only personal spending, never the actual bank movement (D6).
    final day = b.date;
    String bank() {
      final id = b.bankAccountId;
      require(id != null && id != sourceAccountId, 'Choose the account that paid or received the money.');
      return id!;
    }

    return [
      if (b.paid > 0)
        ProposedEntry(
          role: b.kind == BillKind.bill ? EntryRole.paidTransfer : EntryRole.moneyOut,
          type: TxType.transfer,
          accountId: bank(),
          toAccountId: sourceAccountId,
          amount: b.paid,
          date: day,
          title: b.title,
        ),
      if (b.owed > 0)
        b.kind == BillKind.bill
            ? ProposedEntry(
                role: EntryRole.ownShare,
                type: TxType.expense,
                accountId: sourceAccountId,
                amount: b.owed,
                date: b.entryDate,
                categoryId: b.categoryId,
                title: b.title,
              )
            : ProposedEntry(
                role: EntryRole.moneyIn,
                type: TxType.transfer,
                accountId: sourceAccountId,
                toAccountId: bank(),
                amount: b.owed,
                date: day,
                title: b.title,
              ),
    ];
  }

  /// Turns the bill's current entries ([SourcesSnapshot.rolesOf]) into [next]'s. Entries that already match are
  /// left alone; [adopt] maps a role to an existing unlinked entry to rewrite instead of creating one.
  static BillPlan plan(
    SourcesSnapshot s,
    SourceBill next,
    List<Tx> txs, {
    Map<EntryRole, String> adopt = const {},
    PaidTransferChoice? paidTransferChoice,
  }) {
    final account = s.accountOf(next.source);
    require(account != null, 'Choose the ${next.source.code} account first.');
    final byId = {for (final t in txs) t.id: t};
    final current = {for (final r in s.rolesOf(next.id)) r.role: r};
    final linked = s.linkedTxIds;
    final changes = <EntryChange>[];
    final roles = <RoleLink>[];
    final wanted = entriesFor(next, account!);
    final wantedRoles = {for (final e in wanted) e.role};
    require(adopt.keys.every(wantedRoles.contains), 'That entry is not needed for this bill.');
    require(adopt.values.toSet().length == adopt.length, 'Choose a different entry for each part of the bill.');
    require(adopt.keys.every((r) => !current.containsKey(r)), 'That part of the bill already has an entry.');
    for (final e in wanted) {
      final have = current[e.role];
      if (have != null) {
        final t = byId[have.txId];
        require(t != null, 'An entry of this bill is missing. Check the bin.');
        if (!e.matches(t!)) changes.add(UpdateEntry(have.txId, e));
        roles.add(have);
      } else if (adopt[e.role] case final id?) {
        require(byId.containsKey(id) && !linked.contains(id), 'That entry is already part of a shared bill.');
        changes.add(UpdateEntry(id, e));
        roles.add(RoleLink(txId: id, billId: next.id, role: e.role));
      } else {
        changes.add(CreateEntry(e));
      }
    }
    for (final r in current.values.where((r) => !wantedRoles.contains(r.role))) {
      if (r.role == EntryRole.paidTransfer && paidTransferChoice == PaidTransferChoice.turnBackIntoExpense) {
        final t = byId[r.txId];
        require(t != null, 'An entry of this bill is missing. Check the bin.');
        changes.add(
          ReleaseEntry(
            r.txId,
            ProposedEntry(
              role: r.role,
              type: TxType.expense,
              accountId: t!.accountId,
              amount: t.amount,
              date: LocalDate.fromEpochMs(t.date).epochDay,
              categoryId: next.categoryId,
              title: next.title,
            ),
          ),
        );
      } else {
        changes.add(TrashEntry(r.txId));
      }
    }
    return BillPlan(bill: next, changes: changes, roles: roles);
  }

  // ---------------------------------------------------------------- Splitwise review

  /// What an incoming Splitwise version means for you, or null when there is nothing to review.
  static ReviewKind? reviewKind(SourcesSnapshot s, ImportedBill incoming, {required String accountCurrency}) {
    final have = s.billByExternal(SourceKind.splitwise, incoming.externalId);
    if (have != null && have.remoteVersion == incoming.remoteVersion) return null;
    if (have == null) {
      if (incoming.deleted) return null;
      final cutover = _cutover(s);
      if (cutover != null && incoming.date < cutover) return ReviewKind.beforeCutover;
      if (incoming.currency != accountCurrency) return ReviewKind.needsAmount;
      return incoming.kind == BillKind.money ? ReviewKind.settlement : ReviewKind.newBill;
    }
    if (incoming.deleted) return have.deleted ? null : ReviewKind.deleted;
    if (incoming.currency != have.currency && incoming.currency != accountCurrency) return ReviewKind.needsAmount;
    final same =
        !have.deleted &&
        incoming.kind == have.kind &&
        incoming.paid == have.paid &&
        incoming.owed == have.owed &&
        incoming.total == have.total &&
        incoming.date == have.date &&
        incoming.title == have.title;
    return same ? null : ReviewKind.edited;
  }

  /// Merges one Splitwise read into [s]: new counterparties (by Splitwise id, never by name), names refreshed,
  /// one open review item per bill (a newer version replaces an older open one). Idempotent.
  static SyncResult sync(
    SourcesSnapshot s,
    SplitwiseRead read, {
    required String accountCurrency,
    required String Function(String) newId,
  }) {
    final parties = [...s.counterparties];
    for (final p in read.parties) {
      // 0.6 F4: a Splitwise friend is a global person (matched by Splitwise id, never by name); a Splitwise group
      // belongs to the Splitwise shared account.
      final i = parties.indexWhere(
        (c) => c.externalId == p.externalId && c.group == p.group && (!p.group || c.source == SourceKind.splitwise),
      );
      if (i < 0) {
        parties.add(
          Counterparty(
            id: newId('cp'),
            source: p.group ? SourceKind.splitwise : null,
            name: p.name,
            group: p.group,
            externalId: p.externalId,
          ),
        );
      } else if (parties[i].name != p.name && p.name.isNotEmpty) {
        parties[i] = parties[i].copyWith(name: p.name);
      }
    }
    final reviews = [...s.reviews];
    var added = 0;
    for (final b in read.bills) {
      final id = ReviewItem.idFor(b);
      final kind = reviewKind(s, b, accountCurrency: accountCurrency);
      // The latest remote state can cancel an unaccepted suggestion (deleted new bill, or edit reverted
      // to the accepted values). History stays, but a superseded open item must never remain actionable.
      reviews.removeWhere(
        (r) => r.state == ReviewState.open && r.incoming.externalId == b.externalId && (kind == null || r.id != id),
      );
      if (kind == null || reviews.any((r) => r.id == id)) continue;
      reviews.add(ReviewItem(id: id, kind: kind, incoming: b));
      added++;
    }
    return SyncResult(s.copyWith(counterparties: parties, reviews: reviews), added);
  }

  /// The bill record that accepting [item] would produce. Your private month and category stay (example D).
  static SourceBill acceptedBill(
    SourcesSnapshot s,
    ReviewItem item,
    AcceptChoices c, {
    required String accountCurrency,
    required String Function(String) newId,
  }) {
    final b = item.incoming;
    final have = s.billByExternal(SourceKind.splitwise, b.externalId);
    require(item.state == ReviewState.open, 'This change was already reviewed.');
    require(s.reviews.any((r) => r == item), 'This change is no longer current. Reload the review list.');
    final foreign = b.currency != accountCurrency;
    String? counterparty = c.counterpartyId ?? have?.counterpartyId;
    if (counterparty == null && b.counterpartyExternalId != null) {
      counterparty = s.counterpartyByExternal(SourceKind.splitwise, b.counterpartyExternalId!)?.id;
    }
    if (item.kind == ReviewKind.deleted) {
      require(have != null, 'This bill was never entered.');
      final keep = have!.kind == BillKind.bill && c.paidTransferChoice == PaidTransferChoice.keepAsOwed;
      require(
        have.kind != BillKind.bill || have.paid == 0 || c.paidTransferChoice != null,
        'Choose what happens to the money you paid.',
      );
      return have.copyWith(
        owed: 0,
        paid: keep ? have.paid : 0,
        deleted: true,
        revision: have.revision + 1,
        remoteVersion: b.remoteVersion,
      );
    }
    require(!foreign || (c.paid != null && c.owed != null), 'Enter the amounts in $accountCurrency.');
    final paid = foreign ? c.paid! : b.paid;
    final owed = foreign ? c.owed! : b.owed;
    require(paid >= 0 && owed >= 0, 'Amounts cannot be negative.');
    if (item.kind == ReviewKind.beforeCutover) {
      require(
        (paid == 0 || c.adopt.containsKey(b.kind == BillKind.bill ? EntryRole.paidTransfer : EntryRole.moneyOut)) &&
            (owed == 0 || c.adopt.containsKey(b.kind == BillKind.bill ? EntryRole.ownShare : EntryRole.moneyIn)),
        'Bills before cutover can only be matched to existing entries.',
      );
    }
    final bank = c.bankAccountId ?? have?.bankAccountId;
    if (have != null) {
      return have.copyWith(
        counterpartyId: counterparty,
        kind: b.kind,
        deleted: false,
        title: b.title,
        date: b.date,
        total: foreign ? have.total : b.total,
        paid: paid,
        owed: owed,
        revision: have.revision + 1,
        remoteVersion: b.remoteVersion,
        privateDate: c.privateDate ?? have.privateDate,
        categoryId: c.categoryId ?? have.categoryId,
        bankAccountId: bank,
      );
    }
    return SourceBill(
      id: newId('bill'),
      source: SourceKind.splitwise,
      externalId: b.externalId,
      kind: b.kind,
      counterpartyId: counterparty,
      title: b.title,
      date: b.date,
      currency: accountCurrency,
      total: foreign ? paid + owed : b.total,
      paid: paid,
      owed: owed,
      revision: 1,
      remoteVersion: b.remoteVersion,
      privateDate: c.privateDate,
      categoryId: c.categoryId,
      bankAccountId: bank,
    );
  }

  /// D3 "Apply the simple ones": only the Splitwise account changes (no bank entry, no counterparty choice,
  /// no override in the way, no foreign amount).
  static bool isSimple(SourcesSnapshot s, ReviewItem item) {
    final b = item.incoming;
    if (item.state != ReviewState.open || b.paid != 0 || b.kind != BillKind.bill) return false;
    if (b.counterpartyExternalId == null) return false;
    final party = s.counterpartyByExternal(SourceKind.splitwise, b.counterpartyExternalId!);
    if (party == null || party.archived) return false;
    final have = s.billByExternal(SourceKind.splitwise, b.externalId);
    return switch (item.kind) {
      ReviewKind.newBill => true,
      ReviewKind.edited => have != null && have.paid == 0 && have.privateDate == null,
      _ => false,
    };
  }

  // ---------------------------------------------------------------- manual forms (every shared account but Splitwise)

  /// "Friend paid" / "I paid", or a money record ("Settle", "Lent", "Got back", "Borrowed", "Paid back") with a
  /// person or a group. Validates the shape; the caller plans and saves it.
  static SourceBill manual({
    required String id,
    required SourceKind source,
    required BillKind kind,
    required String counterpartyId,
    required String title,
    required int date,
    required String currency,
    required int paid,
    required int owed,
    int? total,
    String? categoryId,
    String? bankAccountId,
  }) {
    require(source != SourceKind.splitwise, 'Splitwise bills come from Splitwise.');
    require(paid >= 0 && owed >= 0 && paid + owed > 0, 'Enter an amount.');
    require(kind == BillKind.bill || paid == 0 || owed == 0, 'Money goes one way per record.');
    final t = total ?? (kind == BillKind.bill ? (paid > 0 ? paid : owed) : paid + owed);
    require(kind == BillKind.money || owed <= t && paid <= t, 'Your share cannot be more than the total.');
    return SourceBill(
      id: id,
      source: source,
      externalId: id,
      kind: kind,
      counterpartyId: counterpartyId,
      title: title.trim(),
      date: date,
      currency: currency,
      total: t,
      paid: paid,
      owed: owed,
      revision: 1,
      categoryId: categoryId,
      bankAccountId: bankAccountId,
    );
  }

  // ---------------------------------------------------------------- split a bill (0.6 F4)

  static const notParticipant = "You aren't part of this bill.";
  static const needsOthers = 'Add at least one other person.';

  /// "Split a bill" (0.6 F4 PLAN §3, §5): the bill and its split, with `paid` / `owed` and the counterparty
  /// derived from who paid. With [groupId] (PLAN §18.3 F) the counterparty is the group whoever paid: the bill is
  /// between you and the group, and the members' shares are shown only. [participants]: (who, input) in display order, `who` null for you; inputs as in
  /// [SplitEngine.split]. [payer]: null when you paid, else the person who paid. [previous]: the stored bill
  /// when editing (same id, next revision). Throws [RuleViolation] with a plain message.
  static (SourceBill, BillSplit) splitBill({
    required String id,
    required SourceKind source,
    required String title,
    required int date,
    required String currency,
    required int total,
    required SplitMethod method,
    required List<(String?, int)> participants,
    String? payer,
    String? groupId,
    String? categoryId,
    String? bankAccountId,
    SourceBill? previous,
  }) {
    require(source != SourceKind.splitwise, 'Splitwise bills come from Splitwise. Use Sync now.');
    final whos = [for (final p in participants) p.$1];
    require(whos.toSet().length == whos.length, 'Each person can be in a bill only once.');
    require(whos.any((w) => w != null), needsOthers);
    require(payer == null || whos.contains(null), notParticipant);
    final shares = SplitEngine.split(total, method, [for (final p in participants) p.$2]);
    final split = BillSplit(
      billId: id,
      method: method,
      payer: payer,
      groupId: groupId,
      participants: List.unmodifiable([
        for (var i = 0; i < participants.length; i++)
          SplitShare(
            who: participants[i].$1,
            input: method == SplitMethod.equal ? 1 : participants[i].$2,
            share: shares[i],
          ),
      ]),
    );
    final mine = split.myShare;
    require(payer == null || mine > 0, 'Your share is zero, so there is nothing to record.');
    require(mine == 0 || categoryId != null, 'Choose a category for your share.');
    final others = [
      for (final p in split.participants)
        if (!p.isMe) p.who!,
    ];
    final counterparty = groupId ?? payer ?? others.first;
    require(previous == null || previous.id == id && previous.source == source, 'This bill changed meanwhile.');
    final bill = SourceBill(
      id: id,
      source: source,
      externalId: previous?.externalId ?? id,
      kind: BillKind.bill,
      counterpartyId: counterparty,
      title: title.trim(),
      date: date,
      currency: currency,
      total: total,
      paid: payer == null ? total : 0,
      owed: mine,
      revision: (previous?.revision ?? 0) + 1,
      privateDate: previous?.privateDate,
      categoryId: mine == 0 ? null : categoryId,
      bankAccountId: payer == null ? bankAccountId : null,
    );
    return (bill, split);
  }

  /// Deleting a bill made in Orbit: its entries go to the bin; the record stays as history.
  static SourceBill deleted(SourceBill b) {
    require(b.source != SourceKind.splitwise, 'Splitwise bills change only through Sync.');
    require(!b.deleted, 'This bill is already deleted.');
    return b.copyWith(paid: 0, owed: 0, deleted: true, revision: b.revision + 1);
  }

  /// [s] with [split] stored for its bill (replacing any older one), or without a split for [billId] when null.
  static SourcesSnapshot withSplit(SourcesSnapshot s, String billId, BillSplit? split) {
    require(split == null || split.billId == billId, 'This bill changed meanwhile.');
    return s.copyWith(splits: [...s.splits.where((x) => x.billId != billId), ?split]);
  }

  // ---------------------------------------------------------------- assignments (0.6 F4 shared accounts)

  /// "Assign ₹X" from shared account [source]'s Unaccounted ([unaccounted], signed like a balance) to a person or
  /// group (PLAN §18.11 item 4, §18.14). [amount] is what you typed (> 0); it moves in Unaccounted's direction, or
  /// in [theyOweMe]'s when given (needed when Unaccounted is zero). Any amount is allowed: more than Unaccounted
  /// holds leaves it negative (owner: "Allow, go negative"). Nothing touches the ledger.
  static Assignment assign({
    required String id,
    required SourceKind source,
    required Counterparty to,
    required int amount,
    required int unaccounted,
    required String currency,
    required int date,
    bool? theyOweMe,
    String note = '',
  }) {
    require(amount > 0, 'Enter an amount.');
    final owed = theyOweMe ?? (unaccounted == 0 ? null : unaccounted > 0);
    require(owed != null, 'Choose who owes whom.');
    require(!to.group || to.source == source, 'This group belongs to another shared account.');
    require(!to.archived, 'This person or group is archived.');
    return Assignment(
      id: id,
      source: source,
      counterpartyId: to.id,
      amount: owed! ? amount : -amount,
      currency: currency,
      date: date,
      note: note.trim(),
    );
  }

  // ---------------------------------------------------------------- balances

  /// Per shared account, counterparty and currency; never netted across accounts (D8). Zero balances are left out.
  /// A group bill moves the group only (PLAN §18.3 F); an [Assignment] moves its person or group.
  static List<CounterpartyBalance> balances(SourcesSnapshot s, {OrbitData? ledger, Set<String> ignore = const {}}) {
    final sums = <(SourceKind, String?, String), int>{};
    for (final a in s.assignments) {
      final k = (a.source, a.counterpartyId, a.currency);
      sums[k] = addExact(sums[k] ?? 0, a.amount);
    }
    for (final b in s.bills) {
      final split = b.deleted ? null : s.splitOf(b.id);
      if (split != null) {
        // 0.6 F4: each person (or the group) moves by its share; Σ effects = b.net, so the account still reconciles.
        for (final e in split.balanceEffects().entries) {
          final k = (b.source, e.key, b.currency);
          sums[k] = addExact(sums[k] ?? 0, e.value);
        }
        continue;
      }
      final k = (b.source, b.counterpartyId, b.currency);
      sums[k] = addExact(sums[k] ?? 0, b.net);
    }
    if (ledger != null) {
      for (final (source, party, currency, effect, _) in liveTagEntries(s, ledger, ignore: ignore)) {
        final k = (source, party.id, currency);
        sums[k] = addExact(sums[k] ?? 0, effect);
      }
    }
    return [
      for (final e in sums.entries)
        if (e.value != 0)
          CounterpartyBalance(source: e.key.$1, counterpartyId: e.key.$2, currency: e.key.$3, amount: e.value),
    ];
  }

  /// Orbit's shared-account balance against what bills, assignments and your D5 tags explain; the rest is
  /// "Unaccounted" (PLAN §18.3 I). An entry recorded straight into the account (Add expense) lands there.
  static Reconciliation reconcile(
    SourcesSnapshot s,
    SourceKind k,
    int accountBalance, {
    OrbitData? ledger,
    Set<String> ignore = const {},
  }) {
    var assigned = s.bills.where((b) => b.source == k).fold(0, (a, b) => addExact(a, b.net));
    for (final a in s.assignments) {
      if (a.source == k) assigned = addExact(assigned, a.amount);
    }
    if (ledger != null) {
      for (final (source, _, _, effect, _) in liveTagEntries(s, ledger, ignore: ignore)) {
        if (source == k) assigned = addExact(assigned, effect);
      }
    }
    return Reconciliation(accountBalance: accountBalance, assigned: assigned);
  }

  /// What one entry does to [accountId]'s balance (same rule as the account balance itself).
  static int entryEffect(Tx t, String accountId) => balancesBeforeEpoch([t], 9223372036854775807)[accountId] ?? 0;

  /// D5 tags that still count: the entry exists, is not in [ignore] (trash, owned elsewhere), touches a shared
  /// account (a group's own account for a group), and is not part of a bill.
  /// Yields (person or group, account currency, effect on the account).
  static Iterable<(Counterparty, String, int)> liveTags(
    SourcesSnapshot s,
    OrbitData ledger, {
    Set<String> ignore = const {},
  }) => liveTagEntries(s, ledger, ignore: ignore).map((e) => (e.$2, e.$3, e.$4));

  /// [liveTags] with the shared account and the tagged entry itself (for dated reads such as the monthly review).
  static Iterable<(SourceKind, Counterparty, String, int, Tx)> liveTagEntries(
    SourcesSnapshot s,
    OrbitData ledger, {
    Set<String> ignore = const {},
  }) sync* {
    final txs = {for (final t in ledger.txs) t.id: t};
    final linked = s.linkedTxIds;
    if (s.tags.isEmpty) return;
    final byAccount = {for (final a in SharedAccounts.of(s, ledger)) a.account.id: a.kind};
    for (final tag in s.tags) {
      final t = txs[tag.txId], party = s.counterparty(tag.counterpartyId);
      if (t == null || party == null || ignore.contains(t.id) || linked.contains(t.id)) continue;
      // A group counts in its own account; a person in the shared account the entry touches.
      final account = party.source != null
          ? (s.accountOf(party.source!) ?? byAccount.entries.where((e) => e.value == party.source).firstOrNull?.key)
          : (byAccount.containsKey(t.accountId) ? t.accountId : t.toAccountId);
      final source = byAccount[account];
      if (account == null || source == null || (t.accountId != account && t.toAccountId != account)) continue;
      final currency = ledger.accounts.where((a) => a.id == account).firstOrNull?.currency;
      if (currency == null) continue;
      yield (source, party, currency, entryEffect(t, account), t);
    }
  }

  /// D5: entries in [k]'s account that no bill explains, newest first — the ones you may tag with a person.
  static List<Tx> unassignedEntries(
    SourcesSnapshot s,
    OrbitData ledger,
    SourceKind k, {
    Set<String> ignore = const {},
  }) {
    final account = s.accountOf(k) ?? SharedAccounts.find(s, ledger, k)?.account.id;
    if (account == null) return const [];
    final linked = s.linkedTxIds;
    return [
      for (final t in ledger.txs)
        if ((t.accountId == account || t.toAccountId == account) && !linked.contains(t.id) && !ignore.contains(t.id)) t,
    ]..sort((a, b) => a.date != b.date ? b.date.compareTo(a.date) : a.id.compareTo(b.id));
  }

  // ---------------------------------------------------------------- matching (suggestions only)

  /// Entries that could be the bank side of a bill or settlement: same amount, within [days] days, an ordinary
  /// unlinked entry of [type] on a non-source account. Date + amount is never identity: you confirm each one.
  static List<Tx> candidates(
    SourcesSnapshot s,
    List<Tx> txs, {
    required String type,
    required int amount,
    required int date,
    int days = 3,
    Set<String> unavailable = const {},
  }) {
    final sources = s.sourceAccountIds;
    final linked = s.linkedTxIds;
    final found = txs
        .where(
          (t) =>
              t.type == type &&
              t.amount == amount &&
              !linked.contains(t.id) &&
              !unavailable.contains(t.id) &&
              !sources.contains(t.accountId) &&
              (t.toAccountId == null || !sources.contains(t.toAccountId)) &&
              t.splitId == null &&
              t.feeId == null &&
              (LocalDate.fromEpochMs(t.date).epochDay - date).abs() <= days,
        )
        .toList();
    found.sort((a, b) {
      final d =
          (LocalDate.fromEpochMs(a.date).epochDay - date).abs() - (LocalDate.fromEpochMs(b.date).epochDay - date).abs();
      return d != 0 ? d : a.id.compareTo(b.id);
    });
    return found;
  }

  /// D4 matching: entries you typed into the source account before the cutover that could be part [role] of the
  /// incoming bill [b]. Same amount, within [days] days, unlinked, not owned elsewhere. Suggestions only: you pick.
  /// Empty when the bill is not in the account's currency (the amount in that currency is not known).
  static List<Tx> matchCandidates(
    SourcesSnapshot s,
    List<Tx> txs,
    ImportedBill b,
    EntryRole role, {
    required String accountCurrency,
    int days = 7,
    Set<String> unavailable = const {},
  }) {
    final account = s.accountOf(SourceKind.splitwise);
    if (account == null || b.currency != accountCurrency) return const [];
    final linked = s.linkedTxIds;
    bool fits(Tx t) => switch (role) {
      EntryRole.ownShare => t.type == TxType.expense && t.accountId == account && t.amount == b.owed,
      EntryRole.paidTransfer || EntryRole.moneyOut =>
        t.type == TxType.transfer && t.toAccountId == account && t.accountId != account && t.amount == b.paid,
      EntryRole.moneyIn =>
        t.type == TxType.transfer && t.accountId == account && t.toAccountId != account && t.amount == b.owed,
    };
    final found = [
      for (final t in txs)
        if (fits(t) &&
            !linked.contains(t.id) &&
            !unavailable.contains(t.id) &&
            t.splitId == null &&
            t.feeId == null &&
            (LocalDate.fromEpochMs(t.date).epochDay - b.date).abs() <= days)
          t,
    ];
    found.sort((x, y) {
      final d =
          (LocalDate.fromEpochMs(x.date).epochDay - b.date).abs() -
          (LocalDate.fromEpochMs(y.date).epochDay - b.date).abs();
      return d != 0 ? d : x.id.compareTo(y.id);
    });
    return found;
  }

  /// D4: sets (or with null removes) the Splitwise cutover and re-sorts the open items that have no bill yet, so a
  /// bill before the date waits for matching and one from the date onwards is entered. Reviewed items stay as they are.
  static SourcesSnapshot withCutover(SourcesSnapshot s, int? date, {required String accountCurrency}) {
    final next = s.copyWith(
      cutovers: [
        ...s.cutovers.where((c) => c.source != SourceKind.splitwise),
        if (date != null) Cutover(source: SourceKind.splitwise, date: date),
      ],
    );
    return next.copyWith(
      reviews: [
        for (final r in next.reviews)
          if (r.state == ReviewState.open && next.billByExternal(SourceKind.splitwise, r.incoming.externalId) == null)
            switch (reviewKind(next, r.incoming, accountCurrency: accountCurrency)) {
              final kind? when kind != r.kind => ReviewItem(id: r.id, kind: kind, incoming: r.incoming),
              _ => r,
            }
          else
            r,
      ],
    );
  }

  /// D10: repeats that post into the Splitwise account, offered for ending at cutover.
  static List<Recurring> repeatsIntoSource(SourcesSnapshot s, List<Recurring> repeats, SourceKind k) {
    final account = s.accountOf(k);
    if (account == null) return const [];
    return [
      for (final r in repeats)
        if (r.active && (r.accountId == account || r.toAccountId == account)) r,
    ];
  }

  // ---------------------------------------------------------------- validation

  /// The whole snapshot against the ledger it sits beside. Throws [RuleViolation] with a plain message.
  /// [unavailable]: entries owned by another feature (e.g. the 0.4 People records, D7).
  static void validate(SourcesSnapshot s, OrbitData ledger, {Set<String> unavailable = const {}}) {
    void unique(Iterable<String> ids, String what) {
      final l = ids.toList();
      require(l.every((i) => i.trim().isNotEmpty) && l.toSet().length == l.length, 'Missing or duplicate $what.');
    }

    unique(s.bindings.map((b) => b.kind.code), 'source');
    unique(s.bindings.map((b) => b.accountId), 'source account');
    unique(s.counterparties.map((c) => c.id), 'person or group');
    unique(s.assignments.map((a) => a.id), 'assignment');
    unique(s.bills.map((b) => b.id), 'bill');
    unique(s.bills.map((b) => '${b.source.code}:${b.externalId}'), 'bill');
    unique(s.roles.map((r) => r.txId), 'linked entry');
    unique(s.reviews.map((r) => r.id), 'review item');
    unique(s.tags.map((t) => t.txId), 'tagged entry');
    for (final t in s.tags) {
      require(s.counterparty(t.counterpartyId) != null, 'A tagged person is missing.');
    }
    unique(s.cutovers.map((c) => c.source.code), 'cutover');

    final accounts = {for (final a in ledger.accounts) a.id: a};
    for (final b in s.bindings) {
      require(
        b.kind.isDefault || b.kind.accountId == b.accountId,
        'A shared account binding points to another account.',
      );
    }
    // Every shared account the records use (bindings, groups, bills, assignments) must exist and move money as
    // transfers.
    for (final k in s.usedKinds) {
      final a = accounts[s.accountOf(k)];
      final name = k.defaultName ?? 'shared';
      require(a != null && !a.deleted, 'The $name account is missing.');
      require(
        !a!.transferAsExpense,
        '"${a.name}" counts transfers as spending. Switch that off in the account settings before using it as a shared account.',
      );
    }
    final parties = {for (final c in s.counterparties) c.id: c};
    for (final c in s.counterparties) {
      require(c.name.trim().isNotEmpty, 'Enter a name for each person or group.');
      // 0.6 F4: people are global; a group belongs to one shared account.
      require(c.group == (c.source != null), 'A group must belong to a shared account.');
      require(
        !c.group || (c.source == SourceKind.splitwise) == (c.externalId != null),
        'Only Splitwise groups carry a Splitwise id.',
      );
    }
    unique(s.counterparties.where((c) => c.externalId != null).map((c) => c.externalId!), 'Splitwise person');
    final sharedAccounts = s.sourceAccountIds;

    final txs = {for (final t in ledger.txs) t.id: t};
    final bills = {for (final b in s.bills) b.id: b};
    for (final b in s.bills) {
      final account = s.accountOf(b.source);
      require(account != null, 'The ${b.source.code} account is missing.');
      if (b.paid > 0 || b.kind == BillKind.money && b.owed > 0) {
        final bank = accounts[b.bankAccountId];
        require(
          bank != null && !bank.deleted && !sharedAccounts.contains(bank.id),
          'The account that paid or received is missing or is a shared-source account.',
        );
        require(bank!.currency == b.currency, 'Choose a paying or receiving account in ${b.currency}.');
      }
      require(b.currency == accounts[account]!.currency, 'A bill is not in its account\'s currency.');
      final party = parties[b.counterpartyId];
      require(
        b.counterpartyId == null || party != null && (!party.group || party.source == b.source),
        'A bill points at a missing person.',
      );
      require(b.revision >= 1 && b.total >= 0 && b.paid >= 0 && b.owed >= 0, 'A bill has invalid amounts.');
      require((b.source == SourceKind.splitwise) == (b.remoteVersion != null), 'A bill has the wrong origin.');
      final expected = {for (final e in entriesFor(b, account!)) e.role: e};
      final have = {for (final r in s.rolesOf(b.id)) r.role: r.txId};
      require(have.length == s.rolesOf(b.id).length, 'A bill has two entries for one part.');
      require(
        expected.keys.toSet().containsAll(have.keys) && have.keys.toSet().containsAll(expected.keys),
        'A shared bill and its entries do not match. Review it in People.',
      );
      for (final e in expected.values) {
        final t = txs[have[e.role]];
        require(t != null, 'An entry of a shared bill is missing.');
        require(!unavailable.contains(t!.id), 'An entry is linked to both People records and a shared source.');
        require(e.matches(t), 'An entry of a shared bill was changed. Review it in People.');
      }
    }
    for (final r in s.roles) {
      require(bills.containsKey(r.billId), 'A linked entry points at a missing bill.');
    }
    _validateGroupsAndSplits(s, parties, bills);
    for (final a in s.assignments) {
      final party = parties[a.counterpartyId];
      require(
        party != null && (!party.group || party.source == a.source),
        'An assignment points at a missing person or group.',
      );
      require(a.amount != 0, 'An assignment has no amount.');
      require(
        a.currency == accounts[s.accountOf(a.source)]!.currency,
        "An assignment is not in its account's currency.",
      );
    }
  }

  /// 0.6 F4: group members and per-person splits.
  static void _validateGroupsAndSplits(
    SourcesSnapshot s,
    Map<String, Counterparty> parties,
    Map<String, SourceBill> bills,
  ) {
    final memberIds = [for (final m in s.members) m.id];
    require(memberIds.toSet().length == memberIds.length, 'Missing or duplicate group member.');
    for (final m in s.members) {
      final group = parties[m.groupId], person = parties[m.counterpartyId];
      require(group != null && group.group, 'A group member points at a missing group.');
      require(person != null && !person.group, 'A group member must be a person.');
    }
    const invalid = 'A shared bill split is invalid. Review it in People.';
    final splitIds = [for (final x in s.splits) x.billId];
    require(splitIds.toSet().length == splitIds.length, 'Missing or duplicate bill split.');
    for (final x in s.splits) {
      final b = bills[x.billId];
      require(b != null && b.kind == BillKind.bill && b.source.allowsBills, invalid);
      bool person(String? id) {
        final c = parties[id];
        return c != null && !c.group;
      }

      final whos = [for (final p in x.participants) p.who];
      require(whos.isNotEmpty && whos.toSet().length == whos.length, invalid);
      require(whos.every((w) => w == null || person(w)), invalid);
      require(whos.any((w) => w != null), invalid);
      require(x.payer == null || person(x.payer) && whos.contains(null), invalid);
      require(
        x.groupId == null || parties[x.groupId]?.group == true && parties[x.groupId]!.source == b!.source,
        invalid,
      );
      require(x.participants.every((p) => p.share >= 0), invalid);
      if (b!.deleted) continue;
      List<int>? recomputed;
      try {
        recomputed = SplitEngine.split(b.total, x.method, [for (final p in x.participants) p.input]);
      } on RuleViolation {
        recomputed = null;
      }
      require(recomputed != null && x.total == b.total, invalid);
      for (var i = 0; i < recomputed!.length; i++) {
        require(recomputed[i] == x.participants[i].share, invalid);
      }
      require(x.method != SplitMethod.equal || x.participants.every((p) => p.input == 1), invalid);
      require(b.paid == (x.iPaid ? b.total : 0) && b.owed == x.myShare, invalid);
      // PLAN §18.3 F: a group bill is between you and the group, whoever paid.
      require(
        x.groupId != null
            ? b.counterpartyId == x.groupId && (x.iPaid || x.myShare > 0)
            : x.iPaid || b.counterpartyId == x.payer && x.myShare > 0,
        invalid,
      );
    }
  }

  static int? _cutover(SourcesSnapshot s) {
    for (final c in s.cutovers) {
      if (c.source == SourceKind.splitwise) return c.date;
    }
    return null;
  }
}
