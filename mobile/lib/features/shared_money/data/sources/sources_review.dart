import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:uuid/uuid.dart';

/// One item's outcome in [SourcesReview.applySimple].
class ReviewOutcome {
  const ReviewOutcome(this.item, this.result);
  final ReviewItem item;

  /// `Saved` / `AlreadySaved` when applied; `Refused` / `Failed` (from the dry run or the real write) when not.
  final AtomicResult result;
}

/// F5 Splitwise review (PLAN §5.4 steps 2–4, D3): turns a parsed [SplitwiseRead] into review items and applies the
/// owner's choice on each. Nothing touches a bank account without an explicit accept. Offline: the read comes from
/// the parser (a file now, the D1 client later); this class never fetches.
///
/// Every write goes through [SourcesRepository]: review state alone through `saveRecords` (ruling 3); accepting an
/// item writes the bill, its entries and the item's new state in one `store.atomic` block, so an item is never
/// marked accepted without its entries, nor the other way round.
class SourcesReview {
  SourcesReview(this.repo, {String Function(String prefix)? newId}) : _newId = newId ?? ((_) => const Uuid().v4());
  final SourcesRepository repo;
  final String Function(String prefix) _newId;

  static const noAccountMessage = 'Choose the Splitwise account first.';
  static const staleMessage = 'This change is no longer current. Reload the review list.';

  LedgerStore get _store => repo.store;

  /// The Splitwise account's currency, or null when no account is bound (or it is missing).
  Future<String?> _currency(SourcesSnapshot s) async {
    final id = s.accountOf(SourceKind.splitwise);
    if (id == null) return null;
    final accounts = await _store.runtime.boundary.read(() => OrbitDao(_store.runtime.db).allAccounts());
    for (final a in accounts) {
      if (a.id == id && !a.deleted) return a.currency;
    }
    return null;
  }

  /// Merges [read] into the review list (own rows only). Idempotent: the same read again adds nothing.
  /// Returns (refusal or null, items added).
  Future<(String?, int)> recordSync(int expectedDatasetGeneration, SplitwiseRead read) async {
    final currency = await _currency(await repo.load());
    if (currency == null) return (noAccountMessage, 0);
    var added = 0;
    final message = await repo.saveRecords(expectedDatasetGeneration, (s) {
      final r = SourcesEngine.sync(s, read, accountCurrency: currency, newId: _newId);
      added = r.added;
      return r.snapshot;
    });
    return (message, message == null ? added : 0);
  }

  /// Accepts [item] with [choices]: the bill, its entries and the item's `accepted` state in one atomic write.
  /// [expectedUpdatedAt]: the `updatedAt` of each adopted entry as the screen read it.
  Future<AtomicResult> accept(
    int expectedDatasetGeneration,
    ReviewItem item,
    AcceptChoices choices, {
    Map<String, int> expectedUpdatedAt = const {},
    bool dryRun = false,
  }) async {
    final s = await repo.load();
    final currency = await _currency(s);
    if (currency == null) return const Refused(noAccountMessage);
    final SourceBill next;
    try {
      next = SourcesEngine.acceptedBill(s, item, choices, accountCurrency: currency, newId: _newId);
    } on RuleViolation catch (e) {
      return Refused(e.message);
    }
    return repo.applyBill(
      expectedDatasetGeneration,
      next,
      adopt: choices.adopt,
      expectedUpdatedAt: expectedUpdatedAt,
      paidTransferChoice: choices.paidTransferChoice,
      records: (after) => _mark(after, item, ReviewState.accepted),
      dryRun: dryRun,
    );
  }

  /// D4: sets or (null) removes the Splitwise cutover date, re-sorting open items without a bill (own rows only).
  Future<String?> setCutover(int expectedDatasetGeneration, int? date) async {
    final currency = await _currency(await repo.load());
    if (currency == null) return noAccountMessage;
    return repo.saveRecords(
      expectedDatasetGeneration,
      (s) => SourcesEngine.withCutover(s, date, accountCurrency: currency),
    );
  }

  /// Skips [item] (own rows only); it stays in history and a newer Splitwise version opens a new item.
  Future<String?> skip(int expectedDatasetGeneration, ReviewItem item) =>
      repo.saveRecords(expectedDatasetGeneration, (s) => _mark(s, item, ReviewState.skipped));

  /// Undoes [skip]: the skipped [item] is open again (own rows only). Refused when it is no longer the stored one.
  Future<String?> reopen(int expectedDatasetGeneration, ReviewItem item) =>
      repo.saveRecords(expectedDatasetGeneration, (s) {
        require(item.state == ReviewState.skipped && s.reviews.contains(item), staleMessage);
        return s.copyWith(reviews: [for (final r in s.reviews) r == item ? r.withState(ReviewState.open) : r]);
      });

  /// D3 dry run only: every open item [SourcesEngine.isSimple] accepts, checked as a whole batch with nothing
  /// written. The screen shows "N of M cannot be saved" from this before [applySimple] writes anything.
  Future<List<ReviewOutcome>> previewSimple(int expectedDatasetGeneration, {String? categoryId}) async {
    final s = await repo.load();
    final choices = AcceptChoices(categoryId: categoryId);
    return [
      for (final item in s.reviews)
        if (SourcesEngine.isSimple(s, item))
          ReviewOutcome(item, await accept(expectedDatasetGeneration, item, choices, dryRun: true)),
    ];
  }

  /// D3 "Apply the simple ones": the whole batch is first checked with [previewSimple] (nothing written), then the
  /// ones that passed are applied one atomic write each.
  /// [categoryId]: the category given to the own-share expenses (null = none).
  Future<List<ReviewOutcome>> applySimple(int expectedDatasetGeneration, {String? categoryId}) async {
    final choices = AcceptChoices(categoryId: categoryId);
    final checked = await previewSimple(expectedDatasetGeneration, categoryId: categoryId);
    return [
      for (final c in checked)
        c.result is Saved ? ReviewOutcome(c.item, await accept(expectedDatasetGeneration, c.item, choices)) : c,
    ];
  }

  static SourcesSnapshot _mark(SourcesSnapshot s, ReviewItem item, ReviewState state) {
    require(item.state == ReviewState.open, 'This change was already reviewed.');
    require(s.reviews.contains(item), staleMessage);
    return s.copyWith(reviews: [for (final r in s.reviews) r == item ? r.withState(state) : r]);
  }
}
