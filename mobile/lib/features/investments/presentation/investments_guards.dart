import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_guard.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

LedgerGuards investmentsGuards(OrbitRuntime runtime) => _InvestmentsGuards(InvestmentRepository.of(runtime));

class _InvestmentsGuards extends LedgerGuards {
  _InvestmentsGuards(this.repository);
  final InvestmentRepository repository;
  Future<Tx?> _current(String id) async =>
      (await repository.ledger.snapshot()).txs.where((t) => t.id == id).firstOrNull;
  @override
  Future<String?> trashIssue(List<String> ids) async =>
      InvestmentGuard.trashIssue(await repository.snapshotLocked(), ids);
  @override
  Future<String?> bulkIssue(List<Tx> updated) async =>
      InvestmentGuard.bulkIssue(await repository.snapshotLocked(), updated, _current);
  @override
  Future<String?> entryIssue(EntryWriteRequest request) async =>
      InvestmentGuard.issue(await repository.snapshotLocked(), request, _current);
  @override
  Future<String?> accountIssue(List<Account> accounts) async =>
      InvestmentGuard.accountIssue(await repository.snapshotLocked(), accounts);
  @override
  Future<bool> usesCategory(String categoryId) async =>
      InvestmentGuard.usesCategory(await repository.snapshotLocked(), categoryId);
  @override
  Future<Set<String>> restoreOnlyAsWhole() async => InvestmentLedger.trashedLegIds(await repository.snapshotLocked());
  @override
  Future<String?> purgeIssue(List<String> ids) async {
    final p = InvestmentGuard.purge(await repository.snapshotLocked(), ids);
    return p is PurgeRefused ? p.message : null;
  }

  @override
  Future<void> afterPurge(List<String> ids) async {
    final p = InvestmentGuard.purge(await repository.snapshotLocked(), ids);
    if (p is PurgeOk) await repository.forgetTrashedTradesLocked(p.tradeIds);
  }

  @override
  Future<void> afterEmptyTrash() => repository.forgetOrphanedTrashedTradesLocked();
  @override
  Future<void> onStartupLocked() async {
    // Handle failures from both operations together.
    try {
      await repository.forgetOrphanedTrashedTradesLocked();
      await repository.generateDueSipsLocked(LocalDate.today());
    } catch (_) {
      /* Startup catch-up failure must not prevent ledger access. */
    }
  }
}
