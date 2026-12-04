import 'package:orbit/shared/ledger/domain/models.dart';

/// Immutable baseline editor requests. Persistence is supplied in P3.
sealed class EntryWriteRequest {
  const EntryWriteRequest();
}

class SingleEntry extends EntryWriteRequest {
  const SingleEntry(this.transaction);
  final Tx transaction;
}

class TransferEntry extends EntryWriteRequest {
  const TransferEntry(this.transaction, this.fee);
  final Tx transaction;
  final int? fee;
}

class InstallmentEntry extends EntryWriteRequest {
  const InstallmentEntry(this.transaction, this.months);
  final Tx transaction;
  final int months;
}

class RepeatingEntry extends EntryWriteRequest {
  const RepeatingEntry(this.transaction, this.recurring);
  final Tx transaction;
  final Recurring recurring;
}

class RecurringTemplate extends EntryWriteRequest {
  const RecurringTemplate(this.recurring);
  final Recurring recurring;
}

Tx? requestTransaction(EntryWriteRequest request) => switch (request) {
  SingleEntry(:final transaction) ||
  TransferEntry(:final transaction) ||
  InstallmentEntry(:final transaction) ||
  RepeatingEntry(:final transaction) => transaction,
  RecurringTemplate() => null,
};

bool isPlainEntryEdit(EntryWriteRequest request) =>
    request is SingleEntry || request is TransferEntry && request.fee == null;
