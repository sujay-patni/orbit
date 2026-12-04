import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const _maxLong = 9223372036854775807;

/// Pure feature validation. The repository calls it with fresh,
/// coherent rows inside its write transaction.
abstract final class SharedEngine {
  static List<int> equalShares(int total, int count) {
    require(total > 0 && count > 0 && total >= count, 'Enter a positive share for each participant.');
    return List.generate(count, (i) => total ~/ count + (i < total % count ? 1 : 0));
  }

  static void validate(
    SharedSnapshot s,
    List<Tx> txs,
    List<Account> accounts, {
    Set<String> unavailableTxIds = const {},
  }) {
    void unique<T>(List<T> rows, String Function(T) id) {
      final ids = rows.map(id).toList();
      require(
        ids.every((i) => i.trim().isNotEmpty) && ids.toSet().length == ids.length,
        'Missing or duplicate record ID.',
      );
    }

    unique(s.parties, (p) => p.id);
    unique(s.items, (i) => i.id);
    unique(s.debts, (d) => d.id);
    unique(s.adjustments, (a) => a.id);
    unique(s.settlements, (p) => p.id);
    unique(s.applications, (a) => a.id);
    unique(txs, (t) => t.id);
    unique(accounts, (a) => a.id);
    final parties = {for (final p in s.parties) p.id: p};
    final items = {for (final i in s.items) i.id: i};
    final debts = {for (final d in s.debts) d.id: d};
    final payments = {for (final p in s.settlements) p.id: p};
    final actual = {for (final t in txs) t.id: t};
    final accts = {for (final a in accounts) a.id: a};
    require(s.parties.every((p) => p.name.trim().isNotEmpty), 'Enter a person or organisation name.');
    final sources = [for (final i in s.items) ?i.sourceTxId];
    require(sources.toSet().length == sources.length, 'An expense is already shared or claimed.');
    require(!sources.any((id) => s.settlements.any((p) => p.txId == id)), 'A bill cannot also be a repayment.');

    void checkTx(Tx t, String currency) {
      require(t.amount > 0 && accts[t.accountId]?.currency == currency, 'Payment amount or currency does not match.');
      require(
        !unavailableTxIds.contains(t.id) && t.splitId == null && t.feeId == null && t.recurringId == null,
        'This entry is managed by another feature. Choose an ordinary entry.',
      );
    }

    for (final item in s.items) {
      require(
        item.title.trim().isNotEmpty && RegExp(r'^[A-Z]{3}$').hasMatch(item.currency),
        'Enter a title and currency.',
      );
      require(
        item.date >= 0 && item.total > 0 && item.ownShare >= 0 && item.ownShare <= item.total,
        'Shares or date are invalid.',
      );
      require(item.dueDate == null || item.dueDate! >= item.date, 'The due date cannot be before the bill date.');
      final ds = s.debts.where((d) => d.itemId == item.id).toList();
      require(
        ds.isNotEmpty && ds.map((d) => d.partyId).toSet().length == ds.length,
        'Add distinct participants and amounts owed.',
      );
      if (item.payerPartyId == null) {
        final source = actual[item.sourceTxId];
        if (source == null) throw RuleViolation('The original expense is missing.');
        require(source.type == TxType.expense, 'Choose an expense as the original payment.');
        checkTx(source, item.currency);
        require(
          source.amount == item.total && source.date == item.date && source.categoryId == item.categoryId,
          'The original expense changed. Review this bill again.',
        );
        require(
          ds.every((d) => d.direction == DebtDirection.receive) &&
              addExact(item.ownShare, _sum(ds.map((d) => d.principal))) == item.total,
          'Shares must add up to the total and match the payer.',
        );
      } else {
        require(
          item.kind == SharedKind.bill &&
              parties.containsKey(item.payerPartyId) &&
              item.sourceTxId == null &&
              !item.sourceCreatedHere,
          "Another person's payment cannot move your bank balance.",
        );
        require(
          ds.length == 1 &&
              ds.single.partyId == item.payerPartyId &&
              ds.single.direction == DebtDirection.pay &&
              ds.single.principal == item.ownShare,
          'Record your share owed to the payer.',
        );
      }
      if (item.kind == SharedKind.claim) {
        require(
          ds.length == 1 && parties[ds.single.partyId]?.kind == PartyKind.organisation,
          'Choose one organisation for a reimbursement claim.',
        );
      } else {
        require(item.claimStatus == ClaimStatus.draft, 'Claim status applies only to reimbursements.');
      }
    }
    for (final d in s.debts) {
      require(
        items.containsKey(d.itemId) && parties.containsKey(d.partyId) && d.principal > 0,
        'An amount owed has an invalid reference or amount.',
      );
    }
    final adjustments = {for (final a in s.adjustments) a.id: a};
    final reversed = <String>{};
    for (final a in s.adjustments) {
      final d = debts[a.debtId];
      if (d == null) throw RuleViolation('Adjustment has no amount owed.');
      final item = items[d.itemId]!;
      require(a.amount > 0 && a.date >= item.date, 'Adjustment amount or date is invalid.');
      require(
        item.kind == SharedKind.claim || a.kind == AdjustmentKind.writeOff || a.kind == AdjustmentKind.reverseWriteOff,
        'Shared bills are already recognised.',
      );
      switch (a.kind) {
        case AdjustmentKind.reverseRecognition || AdjustmentKind.reverseWriteOff:
          final original = adjustments[a.reversesId];
          if (original == null) throw RuleViolation('Choose the adjustment to reverse.');
          final expected = a.kind == AdjustmentKind.reverseRecognition
              ? AdjustmentKind.recognise
              : AdjustmentKind.writeOff;
          require(
            original.kind == expected &&
                original.debtId == a.debtId &&
                original.amount == a.amount &&
                a.date >= original.date &&
                reversed.add(original.id),
            'An adjustment can be reversed once, in full, on or after its date.',
          );
        default:
          require(a.reversesId == null, 'Only a reversal can reference an earlier adjustment.');
      }
    }
    for (final p in s.settlements) {
      require(parties.containsKey(p.partyId), "The repayment's person is missing.");
      final t = actual[p.txId];
      if (t == null) throw RuleViolation('The repayment entry is missing.');
      checkTx(t, p.currency);
      require(
        t.date == p.date && t.type == (p.direction == DebtDirection.receive ? TxType.income : TxType.expense),
        "The repayment entry's date or direction changed.",
      );
      require(s.applications.any((a) => a.settlementId == p.id), 'Choose at least one bill to settle.');
    }
    require(
      s.applications.map((a) => '${a.settlementId}\u0000${a.debtId}').toSet().length == s.applications.length,
      'A bill is allocated twice in this repayment.',
    );
    for (final a in s.applications) {
      final p = payments[a.settlementId];
      if (p == null) throw RuleViolation('Allocation has no repayment.');
      final d = debts[a.debtId];
      if (d == null) throw RuleViolation('Allocation has no amount owed.');
      final item = items[d.itemId]!;
      require(
        a.amount > 0 &&
            p.partyId == d.partyId &&
            p.direction == d.direction &&
            p.currency == item.currency &&
            p.date >= item.date,
        "Selected bills must match the repayment's person, currency, direction and date.",
      );
    }
    for (final MapEntry(key: txId, value: ps) in groupByOrdered(s.settlements, (p) => p.txId).entries) {
      final ids = {for (final p in ps) p.id};
      require(
        _sum(s.applications.where((a) => ids.contains(a.settlementId)).map((a) => a.amount)) <= actual[txId]!.amount,
        'Allocated repayments exceed the actual payment.',
      );
      require(ps.where((p) => p.createdHere).length <= 1, 'A payment has more than one creator.');
    }
    // Check every historical prefix, not only the final balance.
    for (final d in s.debts) {
      _history(s, d, _maxLong);
    }
  }

  /// Validated snapshot only. Outputs remain separated by currency and direction.
  static List<SharedOutstanding> outstanding(SharedSnapshot s, {int through = _maxLong}) {
    final out = <SharedOutstanding>[];
    for (final d in s.debts) {
      final item = singleWhere(s.items, (i) => i.id == d.itemId);
      if (item.date > through) continue;
      final h = _history(s, d, through);
      out.add(
        SharedOutstanding(
          d.id,
          d.partyId,
          item.currency,
          d.direction,
          subtractExact(d.principal, h.recognised),
          h.outstanding,
          h.paid,
          h.writtenOff,
        ),
      );
    }
    return out;
  }

  /// No conversion or aggregation here: existing financial helpers retain that responsibility.
  static SharedReportProjection personalProjection(SharedSnapshot s, List<Tx> txs) {
    final amounts = <String, int>{};
    final extras = <SharedReportExpense>[];
    final items = {for (final i in s.items) i.id: i};
    final debts = {for (final d in s.debts) d.id: d};
    for (final i in s.items.where((i) => i.kind == SharedKind.bill)) {
      if (i.sourceTxId != null) {
        amounts[i.sourceTxId!] = i.ownShare;
      } else {
        extras.add(SharedReportExpense('bill:${i.id}', i.id, i.date, i.currency, i.categoryId, i.ownShare));
      }
    }
    for (final a in s.adjustments) {
      final d = debts[a.debtId]!;
      final item = items[d.itemId]!;
      final expense = switch (a.kind) {
        AdjustmentKind.recognise || AdjustmentKind.reverseWriteOff => -a.amount,
        AdjustmentKind.writeOff || AdjustmentKind.reverseRecognition => a.amount,
      };
      extras.add(
        SharedReportExpense(
          'adjustment:${a.id}',
          item.id,
          a.date,
          item.currency,
          item.categoryId,
          d.direction == DebtDirection.pay ? -expense : expense,
        ),
      );
    }
    final actual = {for (final t in txs) t.id: t};
    for (final MapEntry(key: id, value: ps) in groupByOrdered(s.settlements, (p) => p.txId).entries) {
      final ids = {for (final p in ps) p.id};
      amounts[id] = subtractExact(
        actual[id]!.amount,
        _sum(s.applications.where((a) => ids.contains(a.settlementId)).map((a) => a.amount)),
      );
    }
    return SharedReportProjection(amounts, extras);
  }

  static Set<String> ownedTxIds(SharedSnapshot s) => {
    for (final i in s.items) ?i.sourceTxId,
    for (final p in s.settlements) p.txId,
  };

  static _History _history(SharedSnapshot s, SharedDebt d, int through) {
    final item = singleWhere(s.items, (i) => i.id == d.itemId);
    var recognised = item.kind == SharedKind.bill ? d.principal : 0;
    var paid = 0, writtenOff = 0;
    final events = [
      for (final a in s.adjustments.where((a) => a.debtId == d.id))
        switch (a.kind) {
          AdjustmentKind.recognise => _Event(a.date, 0, a.id, recognised: a.amount),
          AdjustmentKind.writeOff => _Event(a.date, 1, a.id, writtenOff: a.amount),
          AdjustmentKind.reverseWriteOff => _Event(a.date, 2, a.id, writtenOff: -a.amount),
          AdjustmentKind.reverseRecognition => _Event(a.date, 4, a.id, recognised: -a.amount),
        },
      for (final a in s.applications.where((a) => a.debtId == d.id))
        _Event(singleWhere(s.settlements, (p) => p.id == a.settlementId).date, 3, a.id, paid: a.amount),
    ];
    final ordered = sortedStable(events.where((e) => e.date <= through), (a, b) {
      var c = a.date.compareTo(b.date);
      if (c != 0) return c;
      c = a.order.compareTo(b.order);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    for (final e in ordered) {
      recognised = addExact(recognised, e.recognised);
      paid = addExact(paid, e.paid);
      writtenOff = addExact(writtenOff, e.writtenOff);
      require(
        recognised >= 0 && recognised <= d.principal && writtenOff >= 0 && addExact(paid, writtenOff) <= recognised,
        'Repayment, recovery or write-off exceeds the amount available on its date.',
      );
    }
    return _History(recognised, paid, writtenOff);
  }

  static int _sum(Iterable<int> amounts) => amounts.fold(0, addExact);
}

class _History {
  const _History(this.recognised, this.paid, this.writtenOff);
  final int recognised, paid, writtenOff;
  int get outstanding => subtractExact(subtractExact(recognised, paid), writtenOff);
}

class _Event {
  const _Event(this.date, this.order, this.id, {this.recognised = 0, this.paid = 0, this.writtenOff = 0});
  final int date, order;
  final String id;
  final int recognised, paid, writtenOff;
}
