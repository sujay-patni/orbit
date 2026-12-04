import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/features/goals/goals.dart' show GoalsRepository;
import 'package:orbit/features/shared_money/shared_money.dart' show SharedEntryGuard, SharedSnapshot, SharedStore;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Shared-expense write checks plus the Goals startup hook.
/// Every check runs inside LedgerStore's mutation boundary and reads the stored shared rows at that
/// moment. Damaged rows throw so the write is abandoned.
/// The account saver accepts edits while preserving the reserved currency for goals.
LedgerGuards moreGuards(OrbitRuntime runtime) => _MoreGuards(runtime, GoalsRepository.of(runtime));

LedgerGuards moreAccountSaver(OrbitRuntime runtime) => _GoalsAccountSaver(GoalsRepository.of(runtime));

class _MoreGuards extends LedgerGuards {
  const _MoreGuards(this.runtime, this.goals);
  final OrbitRuntime runtime;
  final GoalsRepository goals;

  Future<SharedSnapshot> _shared() => SharedStore(runtime.db).snapshot();
  Future<OrbitData> _ledger() => OrbitDao(runtime.db).snapshot();

  @override
  Future<String?> trashIssue(List<String> ids) async => SharedEntryGuard.trashIssue(await _shared(), ids);
  @override
  Future<String?> bulkIssue(List<Tx> updated) async => SharedEntryGuard.bulkIssue(await _shared(), updated, _ledger);
  @override
  Future<String?> entryIssue(EntryWriteRequest request) async =>
      SharedEntryGuard.issue(await _shared(), request, _ledger);
  @override
  Future<String?> accountIssue(List<Account> accounts) async =>
      SharedEntryGuard.accountIssue(await _shared(), accounts, _ledger);
  @override
  Future<String?> tagIssue(String tagId) async => SharedEntryGuard.tagIssue(await _shared(), tagId);
  @override
  Future<bool> usesCategory(String categoryId) async => SharedEntryGuard.usesCategory(await _shared(), categoryId);
  @override
  Future<void> onStartupLocked() async => goals.markLedgerReady();
}

class _GoalsAccountSaver extends LedgerGuards {
  const _GoalsAccountSaver(this.repository);
  final GoalsRepository repository;
  @override
  Future<bool> saveAccounts(OrbitDao dao, List<Account> accounts) => repository.saveAccounts(accounts);
}
