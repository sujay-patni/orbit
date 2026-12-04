import 'dart:convert';
import 'dart:io';

import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show EntrySourceRow, GoalRow, OrbitDatabase, PaperRecordRow;
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/investments/data/investment_store.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/platform_setup.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';
import 'package:orbit/features/onboarding/sample/sample_seed.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart' show PaperPortfolioKind;
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

export 'package:orbit/features/onboarding/sample/sample_launcher.dart' show SampleLauncher;

Future<SampleLauncher> createSampleLauncher(Directory files) async => SampleLauncher(
  sampleDatabase: File(await OrbitPlatform.databasePath(SampleLauncher.databaseName)),
  sampleFiles: Directory('${files.path}/sample'),
  readMarker: OrbitPlatform.readDatasetMarker,
  writeMarker: OrbitPlatform.writeDatasetMarker,
  clearSampleSettings: OrbitPlatform.clearSampleSettings,
  resumeRealSetup: () => OrbitPlatform.resumeRealSetup(SetupProgress.start().advance(SetupStep.currency).encode()),
);

/// Seed once at sample startup. The marker commits with all DB rows, and the same profile can rewrite
/// sample prefs if the first transaction was interrupted before committing.
Future<void> seedSample(
  OrbitDatabase db,
  SampleProfile profile, {
  required Future<void> Function(Settings) initializeSettings,
}) => db.transaction(() async {
  await db.customStatement('CREATE TABLE IF NOT EXISTS orbit_sample_seed (complete INTEGER NOT NULL)');
  if ((await db.customSelect('SELECT complete FROM orbit_sample_seed').get()).isNotEmpty) return;

  final data = sampleLedger(profile);
  final today = profile.today;
  final at = today.startOfDayEpochMs;
  final currency = profile.currency.code;
  final bill = SourceBill(
    id: 'sample-bill',
    source: SourceKind.splitkaro,
    externalId: 'sample-bill',
    kind: BillKind.bill,
    counterpartyId: 'sample-group',
    title: 'Shared picnic',
    date: today.epochDay,
    currency: currency,
    total: 6300,
    paid: 6300,
    owed: 2100,
    revision: 1,
    categoryId: 'expense:Food:Eating out',
    bankAccountId: sampleBankId,
  );
  const sourceId = sampleSharedId;
  final billParts = SourcesEngine.entriesFor(bill, sourceId);
  final billEntries = [
    for (final part in billParts)
      Tx(
        id: 'sample-bill-${part.role.code}',
        type: part.type,
        accountId: part.accountId,
        toAccountId: part.toAccountId,
        date: at,
        amount: part.amount,
        categoryId: part.categoryId,
        note: part.title,
        createdAt: at,
        updatedAt: at,
      ),
  ];
  final sources = SourcesSnapshot(
    // Each sample Shared account is bound to its default, so none is created again on first use (§18.12).
    bindings: const [
      SourceBinding(kind: SourceKind.splitwise, accountId: sampleSplitwiseId),
      SourceBinding(kind: SourceKind.splitkaro, accountId: sourceId),
      SourceBinding(kind: SourceKind.borrow, accountId: sampleBorrowId),
    ],
    counterparties: const [
      Counterparty(id: 'sample-person-a', name: 'Sample friend A'),
      Counterparty(id: 'sample-person-b', name: 'Sample friend B'),
      Counterparty(id: 'sample-group', source: SourceKind.splitkaro, name: 'Sample flat', group: true),
    ],
    members: const [
      GroupMember(groupId: 'sample-group', counterpartyId: 'sample-person-a'),
      GroupMember(groupId: 'sample-group', counterpartyId: 'sample-person-b'),
    ],
    bills: [bill],
    roles: [
      for (final (i, part) in billParts.indexed) RoleLink(txId: billEntries[i].id, billId: bill.id, role: part.role),
    ],
    splits: [
      BillSplit(
        billId: bill.id,
        method: SplitMethod.equal,
        groupId: 'sample-group',
        participants: const [
          SplitShare(who: null, input: 1, share: 2100),
          SplitShare(who: 'sample-person-a', input: 1, share: 2100),
          SplitShare(who: 'sample-person-b', input: 1, share: 2100),
        ],
      ),
    ],
  );

  var ledger = data.copyWith(txs: [...data.txs, ...billEntries]);
  SourcesEngine.validate(sources, ledger);
  if (profile.investments && currency == InvestmentLedger.currency) {
    final plan = _sampleInvestment(ledger, at);
    // F5 rework: the sample platform's account follows the "<Platform> · Stocks" naming, so no update is offered.
    final stocks = PlatformSetup.accountName('Sample broker', 'Stocks');
    ledger = ledger.copyWith(
      accounts: [for (final a in ledger.accounts) a.id == sampleBrokerId ? a.copyWith(name: stocks) : a],
      txs: [...ledger.txs, ...plan.upsertTxs],
    );
    await InvestmentStore(db).save(plan.snapshot);
  }
  final dao = OrbitDao(db);
  await dao.replaceAll(ledger);
  await dao.ensureSystemCategories();
  await SourcesStore(db).put(sources);
  final source = SourcesRepository.sourceOf(bill);
  await db
      .into(db.entrySources)
      .insert(
        EntrySourceRow(
          kind: source.kind,
          externalId: source.externalId,
          revision: source.revision,
          txIds: jsonEncode(billEntries.map((t) => t.id).toList()),
          updatedAt: at,
        ),
      );
  await db
      .into(db.goals)
      .insert(
        GoalRow(
          id: 'sample-goal',
          name: 'Weekend getaway',
          kind: Goal.planned,
          currency: currency,
          targetMinor: 45000,
          dueDate: today.plusDays(90).toString(),
          nextContributionDate: today.plusDays(30).toString(),
          archived: 0,
          cycle: 1,
          revision: 0,
          createdAt: at,
          updatedAt: at,
        ),
      );
  final paper = PaperPortfolio(
    id: 'sample-practice',
    name: 'Sample practice portfolio',
    kind: PaperPortfolioKind.investing,
    startingCashPaise: 1000000,
    defaultMarginPercent: ExactDecimal.parse('20'),
    createdAt: at,
  );
  await db.into(db.paperRecords).insert(PaperRecordRow(recordKey: paper.key, json: PaperCodec.encode(paper)));

  await initializeSettings(
    Settings(
      digitGrouping: profile.grouping,
      modules: ModuleSelection({
        OrbitModule.investments: profile.investments,
        OrbitModule.shared: true,
        OrbitModule.trading: true,
        OrbitModule.capture: false,
        OrbitModule.agents: false,
      }).encode(),
    ),
  );
  await db.customStatement('INSERT INTO orbit_sample_seed (complete) VALUES (1)');
});

PlanOk _sampleInvestment(OrbitData ledger, int at) {
  const platform = Platform(
    id: 'sample-platform',
    name: 'Sample broker',
    fundingAccountId: sampleBankId,
    stocksAccountId: sampleBrokerId,
  );
  const instrument = Instrument(
    id: 'sample-stock',
    platformId: 'sample-platform',
    name: 'Sample stock',
    kind: AssetKind.stock,
    mode: HoldingMode.units,
  );
  var next = 0;
  final result = InvestmentLedger.planTrade(
    const InvestmentSnapshot(platforms: [platform], instruments: [instrument]),
    ledger,
    TradeDraft(
      instrumentId: instrument.id,
      side: TradeSide.buy,
      at: at,
      quantity: ExactDecimal.parse('5'),
      price: ExactDecimal.parse('140'),
    ),
    () => 'sample-investment-${next++}',
    at,
  );
  if (result is PlanOk) return result;
  throw StateError((result as PlanFailed).reason);
}
