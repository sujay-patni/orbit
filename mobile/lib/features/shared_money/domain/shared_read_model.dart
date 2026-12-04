import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

// Coherent read states from SharedRepository.kt. The transactional repository is ported in P3.
sealed class SharedLoadState {
  const SharedLoadState();
}

class SharedLoading extends SharedLoadState {
  const SharedLoading();
}

class SharedReady extends SharedLoadState {
  const SharedReady(this.snapshot, this.generation, this.revision, this.ledger);
  final SharedSnapshot snapshot;
  final int generation;
  final Map<String, String> revision;
  final OrbitData ledger;
}

class SharedInvalid extends SharedLoadState {
  const SharedInvalid(this.message);
  final String message;
}

/// Collection order is not identity; any changed financial/reference fields invalidate a form.
bool sameLedgerReferences(OrbitData a, OrbitData b) {
  bool same<T>(List<T> x, List<T> y, String Function(T) key) {
    final left = {for (final v in x) key(v): v}, right = {for (final v in y) key(v): v};
    return left.length == right.length && left.entries.every((e) => right[e.key] == e.value);
  }

  return same(a.txs, b.txs, (t) => t.id) &&
      same(a.accounts, b.accounts, (a) => a.id) &&
      same(a.categories, b.categories, (c) => c.id) &&
      same(a.tags, b.tags, (t) => t.id) &&
      same(a.currencies, b.currencies, (c) => c.code);
}

void validateSharedSnapshot(
  SharedSnapshot s,
  OrbitData ledger, {
  Set<String> unavailable = const {},
}) {
  SharedEngine.validate(
    s,
    ledger.txs,
    ledger.accounts,
    unavailableTxIds: unavailable,
  );
  final categories = {for (final c in ledger.categories) c.id: c}, tags = ledger.tags.map((t) => t.id).toSet();
  require(
    s.items.every(
      (i) =>
          (i.categoryId == null || categories[i.categoryId]?.type == TxType.expense) &&
          (i.tagId == null || tags.contains(i.tagId)),
    ),
    'A shared expense references a missing category or tag.',
  );
}
