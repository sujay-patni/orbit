import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

class SharedChange {
  const SharedChange(
    this.snapshot, {
    this.newActual = const [],
    this.deleteActual = const {},
  });
  final SharedSnapshot snapshot;
  final List<Tx> newActual;
  final Set<String> deleteActual;
}

/// Candidate builders only. Repository revalidates links and capacity on commit.
abstract final class SharedCommands {
  static String _id() => const Uuid().v4();
  static SharedChange attachBill(
    SharedSnapshot s,
    Tx source,
    String currency,
    String title,
    Map<String, int> shares,
    int ownShare, {
    String? tagId,
  }) {
    final item = SharedItem(
      id: _id(),
      title: title.trim(),
      kind: SharedKind.bill,
      date: source.date,
      currency: currency,
      total: source.amount,
      ownShare: ownShare,
      sourceTxId: source.id,
      categoryId: source.categoryId,
      tagId: tagId,
    );
    return SharedChange(
      s.copyWith(
        items: [...s.items, item],
        debts: [
          ...s.debts,
          for (final e in shares.entries)
            SharedDebt(
              id: _id(),
              itemId: item.id,
              partyId: e.key,
              direction: DebtDirection.receive,
              principal: e.value,
            ),
        ],
      ),
    );
  }

  static SharedChange otherPaid(
    SharedSnapshot s,
    String title,
    String payer,
    int total,
    int own,
    String currency,
    int date,
    String? category,
  ) {
    final item = SharedItem(
      id: _id(),
      title: title.trim(),
      kind: SharedKind.bill,
      date: date,
      currency: currency,
      total: total,
      ownShare: own,
      payerPartyId: payer,
      categoryId: category,
    );
    return SharedChange(
      s.copyWith(
        items: [...s.items, item],
        debts: [
          ...s.debts,
          SharedDebt(
            id: _id(),
            itemId: item.id,
            partyId: payer,
            direction: DebtDirection.pay,
            principal: own,
          ),
        ],
      ),
    );
  }

  static SharedChange claim(
    SharedSnapshot s,
    Tx source,
    String title,
    String organisation,
    int requested,
    String currency, {
    int? dueDate,
  }) {
    final item = SharedItem(
      id: _id(),
      title: title.trim(),
      kind: SharedKind.claim,
      date: source.date,
      currency: currency,
      total: source.amount,
      ownShare: subtractExact(source.amount, requested),
      sourceTxId: source.id,
      categoryId: source.categoryId,
      dueDate: dueDate,
    );
    return SharedChange(
      s.copyWith(
        items: [...s.items, item],
        debts: [
          ...s.debts,
          SharedDebt(
            id: _id(),
            itemId: item.id,
            partyId: organisation,
            direction: DebtDirection.receive,
            principal: requested,
          ),
        ],
      ),
    );
  }

  static SharedChange repay(
    SharedSnapshot s,
    String party,
    DebtDirection direction,
    String currency,
    Tx actual,
    Map<String, int> allocations, {
    required bool createdHere,
  }) {
    final payment = SharedSettlement(
      id: _id(),
      txId: actual.id,
      partyId: party,
      direction: direction,
      currency: currency,
      date: actual.date,
      createdHere: createdHere,
    );
    return SharedChange(
      s.copyWith(
        settlements: [...s.settlements, payment],
        applications: [
          ...s.applications,
          for (final e in allocations.entries.where((e) => e.value > 0))
            SharedApplication(
              id: _id(),
              settlementId: payment.id,
              debtId: e.key,
              amount: e.value,
            ),
        ],
      ),
      newActual: createdHere ? [actual] : [],
    );
  }

  static Tx actualPayment(
    String accountId,
    int amount,
    DebtDirection direction,
    int date,
    String note,
  ) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return Tx(
      id: _id(),
      type: direction == DebtDirection.receive ? TxType.income : TxType.expense,
      date: date,
      accountId: accountId,
      amount: amount,
      note: note,
      createdAt: now,
      updatedAt: now,
    );
  }

  static SharedChange adjustment(
    SharedSnapshot s,
    String debtId,
    AdjustmentKind kind,
    int amount,
    int date, {
    String? reversesId,
  }) => SharedChange(
    s.copyWith(
      adjustments: [
        ...s.adjustments,
        SharedAdjustment(
          id: _id(),
          debtId: debtId,
          date: date,
          kind: kind,
          amount: amount,
          reversesId: reversesId,
        ),
      ],
    ),
  );
  static SharedChange removeItem(SharedSnapshot s, String itemId) {
    final ids = s.debts.where((d) => d.itemId == itemId).map((d) => d.id).toSet();
    require(
      !s.applications.any((a) => ids.contains(a.debtId)),
      'Unlink repayments before removing this item.',
    );
    return SharedChange(
      s.copyWith(
        items: s.items.where((i) => i.id != itemId).toList(),
        debts: s.debts.where((d) => !ids.contains(d.id)).toList(),
        adjustments: s.adjustments.where((a) => !ids.contains(a.debtId)).toList(),
      ),
    );
  }

  static SharedChange unlinkPayment(
    SharedSnapshot s,
    String paymentId, {
    bool deleteCreatedPayment = false,
  }) {
    final payment = s.settlements.singleWhere((p) => p.id == paymentId);
    require(
      !deleteCreatedPayment || payment.createdHere,
      'An existing linked entry cannot be deleted by unlinking.',
    );
    return SharedChange(
      s.copyWith(
        settlements: s.settlements.where((p) => p.id != paymentId).toList(),
        applications: s.applications.where((a) => a.settlementId != paymentId).toList(),
      ),
      deleteActual: deleteCreatedPayment ? {payment.txId} : {},
    );
  }
}
