import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/design_system.dart'
    show
        MoneyField,
        MoneyText,
        OrbitButton,
        OrbitCard,
        OrbitFormat,
        OrbitListRow,
        OrbitNumberFormat,
        OrbitSegmentedControl,
        OrbitTwoLevelPicker,
        SelectorField;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/accounts/presentation/accounts_routes.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/features/investments/presentation/account_migration_screen.dart';
import 'package:orbit/features/investments/presentation/investment_details.dart';
import 'package:orbit/features/investments/presentation/investments_guards.dart';
import 'package:orbit/features/investments/presentation/investments_home.dart';
import 'package:orbit/features/investments/presentation/investments_routes.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/features/investments/presentation/pnl_routes.dart';
import 'package:orbit/features/investments/presentation/setup_screen.dart';
import 'package:orbit/features/investments/presentation/sip_ipo_forms.dart';
import 'package:orbit/features/investments/presentation/sip_ipo_lists.dart' show DateChip;
import 'package:orbit/features/investments/presentation/trade_wizard/trade_wizard_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../support/orbit_guidelines.dart';
import '../fixture.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late InvestmentRepository repo;
  late LedgerStore ledger;
  late OrbitNavigator nav;
  late ValueNotifier<bool> hidden;
  late ValueNotifier<AutoBackupStatus> backup;
  late ValueNotifier<ModuleState> modules;
  final now = LocalDate(2026, 11, 5).startOfDayEpochMs;

  Future<void> flush(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await flush(tester);
  }

  Future<void> waitForRoute(WidgetTester tester, String route) async {
    for (var i = 0; i < 20 && nav.current != route; i++) {
      await flush(tester);
    }
    expect(nav.current, route);
    await flush(tester);
  }

  Future<void> boot(
    WidgetTester tester, {
    InvestmentSnapshot? snapshot,
    OrbitData? data,
    String route = 'investments',
    bool masked = false,
    Brightness brightness = Brightness.dark,
    bool offerUpdate = false,
  }) async {
    InvestmentsHome.offerUpdate = offerUpdate;
    tester.view.resetPhysicalSize();
    await tester.runAsync(() async {
      tmp = Directory.systemTemp.createTempSync('orbit_m3_ui');
      final raw = sqlite3.open('${tmp.path}/orbit.db');
      for (final line in File(
        'test/fixtures/legacy-schema-v13.sql',
      ).readAsLinesSync()) {
        if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
          raw.execute(line);
        }
      }
      raw.execute('PRAGMA user_version = 13');
      raw.close();
      db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
      await OrbitDao(db).replaceAll(data ?? Fixture().data);
      runtime = await OrbitRuntime.create(
        db,
        tmp,
        settingsFile: MemoryKeyValueStore(),
        backupPrefs: MemoryKeyValueStore(),
        cipher: _Cipher(),
      );
      await runtime.start();
      repo = InvestmentRepository.of(runtime);
      await runtime.boundary.mutate(
        () => repo.store.save(snapshot ?? Fixture().empty),
      );
      ledger = LedgerStore(
        runtime,
        guards: investmentsGuards(runtime),
        clock: () => now,
      );
      await ledger.start();
      // The app's More guard signals this after ledger startup. This investment-only harness
      // still needs that signal for the real Account editor's Save action.
      GoalsRepository.of(runtime).markLedgerReady();
    });
    hidden = ValueNotifier(masked);
    modules = ValueNotifier(ModuleState.allOn);
    backup = ValueNotifier(const AutoBackupStatus());
    nav = OrbitNavigator((context, settings) {
      if (settings.name == 'home') {
        return const Scaffold(body: Text('Test Home'));
      }
      final matched = RouteTable.matchIn({...investmentsRoutes, ...pnlRoutes, ...accountsRoutes}, settings);
      return matched == null ? Scaffold(body: Text('Destination ${settings.name}')) : matched.$1(context, matched.$2);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: orbitTheme(brightness: brightness),
        navigatorKey: nav.key,
        navigatorObservers: [nav.observer],
        onGenerateRoute: nav.route,
        builder: (context, child) => ValueListenableBuilder<bool>(
          valueListenable: hidden,
          builder: (context, mask, _) => AmountPrivacy(
            hidden: mask,
            enabled: true,
            toggle: () => hidden.value = !mask,
            child: OrbitFormat(
              baseCurrency: ledger.state.mainCurrency,
              numbers: OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(ledger.state.mainCurrency)),
              child: OrbitShell(
                nav: nav,
                backupStatus: backup,
                openBackup: () {},
                hideBackupBanner: () {},
                leaveApp: () {},
                child: LedgerScope(
                  store: ledger,
                  child: ValueListenableBuilder<ModuleState>(
                    valueListenable: modules,
                    builder: (_, state, _) => ModuleScope(state: state, child: child!),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(nav.push<void>(route));
    await flush(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      ledger.dispose();
      hidden.dispose();
      modules.dispose();
      backup.dispose();
      nav.dispose();
      await tester.runAsync(() async {
        await repo.dispose();
        await GoalsRepository.of(runtime).dispose();
        await db.close();
        tmp.deleteSync(recursive: true);
      });
    });
  }

  Future<Trade> buy(WidgetTester tester) async {
    late Trade trade;
    await tester.runAsync(() async {
      trade = (await repo.recordTrade(
        Fixture.units(TradeSide.buy, now, '10', '100', fee: 50),
      ) as InvestmentSaved).trade!;
    });
    await flush(tester);
    return trade;
  }

  Future<void> open(WidgetTester tester, String route) async {
    unawaited(nav.push<void>(route));
    await flush(tester);
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).first);
    await flush(tester);
  }

  Finder picker(String label) => find.byWidgetPredicate((w) => w is SelectorField<String> && w.label == label);
  Future<void> pick(WidgetTester tester, String label, String value) async {
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    final field = picker(label);
    final usesSheet = field.evaluate().isNotEmpty;
    final button = usesSheet ? field : find.byTooltip('Choose $label');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final option = usesSheet
        ? find.descendant(of: find.byType(BottomSheet), matching: find.text(value))
        : find.widgetWithText(MenuItemButton, value).last;
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await flush(tester);
  }

  /// A text field by its label, or the field inside F1's MoneyField with that label.
  Finder input(String label) => find.byElementPredicate((e) {
    final w = e.widget;
    if (w is! TextField) return false;
    if (w.decoration?.labelText == label) return true;
    return e.findAncestorWidgetOfExactType<MoneyField>()?.label == label;
  });
  String draft(WidgetTester tester, String label) => tester.widget<TextField>(input(label)).controller!.text;
  String picked(WidgetTester tester, String label) {
    final field = tester.widget<SelectorField<String>>(picker(label));
    return field.value == null ? field.placeholder : field.display(field.value!);
  }

  Future<void> shellReturn(WidgetTester tester) async {
    tester.testTextInput.hide();
    nav.openTab('more');
    await flush(tester);
    nav.openTab('investments');
    await flush(tester);
  }

  testWidgets('saved UI home tab, segment and platform survive shell recreation', (tester) async {
    await boot(
      tester,
      snapshot: Fixture().empty.copyWith(
        platforms: [
          Fixture.platform,
          const Platform(id: 'p2', name: 'Second broker', fundingAccountId: 'bank', stocksAccountId: 'stocks'),
        ],
      ),
    );
    await tester.tap(find.text('All platforms'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second broker').last);
    await flush(tester);
    await tab(tester, 'SIPs & IPOs');
    await tab(tester, 'IPOs');
    final first = tester.state(find.byType(InvestmentsHome));
    nav.openTab('more');
    await flush(tester);
    expect(first.mounted, isFalse);
    nav.openTab('investments');
    await flush(tester);
    expect(tester.widget<OrbitTabStrip>(find.byType(OrbitTabStrip)).selected, 2);
    expect(find.widgetWithText(ChoiceChip, 'Second broker'), findsOneWidget);
    expect(find.text('Apply for IPO'), findsOneWidget);
  });

  testWidgets('saved UI holdings sort survives return but resets on a view change; kinds are sections', (
    tester,
  ) async {
    await boot(tester);
    await buy(tester);
    await tester.runAsync(
      () => repo.recordTrade(TradeDraft(instrumentId: 'f', side: TradeSide.buy, at: now, amountPaise: 25000)),
    );
    await flush(tester);
    expect(find.text('Stocks'), findsOneWidget);
    expect(find.text('Mutual funds'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('investments-summary')), matching: find.text('2')), findsOneWidget);
    await tester.tap(find.byTooltip('Sort: Invested amount'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(of: find.text('Name').last, matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem)),
    );
    await flush(tester);
    await shellReturn(tester);
    expect(find.byTooltip('Sort: Name'), findsOneWidget);
    await tab(tester, 'Sold');
    await tab(tester, 'Current');
    expect(find.byTooltip('Sort: Invested amount'), findsOneWidget);
  });

  testWidgets('saved UI setup keeps ticked types and accounts; unticking clears them; saves nulls', (tester) async {
    await boot(
      tester,
      snapshot: Fixture().empty.copyWith(platforms: [Fixture.platform.copyWith(mfFundingAccountId: 'bank')]),
    );
    await open(tester, 'investments/setup');
    expect(find.text('Stocks · Mutual funds · IPOs · Trades from wallet'), findsOneWidget);
    await tester.tap(find.text('Platform settings'));
    await flush(tester);
    expect(find.text('Edit platform'), findsOneWidget);
    await tester.ensureVisible(find.text('Funds use a different bank', skipOffstage: false));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    await tester.scrollUntilVisible(
      input('Platform name'),
      -80,
      scrollable: find.descendant(of: find.byType(PlatformForm), matching: find.byType(Scrollable)).first,
    );
    await tester.enterText(input('Platform name'), 'Draft broker');
    tester.testTextInput.hide();
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'IPOs'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'IPOs'));
    await flush(tester);
    expect(find.text('ipo'), findsNothing, reason: 'unticking IPOs drops its account row');
    await tester.ensureVisible(find.text('Funds use a different bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Funds use a different bank'));
    await flush(tester);
    expect(find.text('Funds paid from, redeemed to'), findsNothing);
    final first = tester.state(find.byType(PlatformForm));
    await shellReturn(tester);
    expect(first.mounted, isFalse);
    await tester.scrollUntilVisible(
      input('Platform name'),
      -80,
      scrollable: find.descendant(of: find.byType(PlatformForm), matching: find.byType(Scrollable)).first,
    );
    expect(draft(tester, 'Platform name'), 'Draft broker');
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'IPOs')).selected, isFalse);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
    await tester.runAsync(() => tester.tap(find.text('Save platform')));
    await flush(tester);
    final saved = (await tester.runAsync(repo.snapshot))!.platforms.single;
    expect(
      saved,
      const Platform(
        id: 'p',
        name: 'Draft broker',
        fundingAccountId: 'wallet',
        stocksAccountId: 'stocks',
        mfAccountId: 'mf',
        chargesCategoryId: 'fees',
        gainCategoryId: 'gain',
        lossCategoryId: 'loss',
      ),
    );
    expect(find.text('Draft broker'), findsOneWidget);
    await tester.tap(find.text('Platform settings'));
    await flush(tester);
    await tester.enterText(input('Platform name'), 'Discard me');
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    await tester.tap(find.text('Platform settings'));
    await flush(tester);
    expect(draft(tester, 'Platform name'), 'Draft broker');
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    await tester.tap(find.text('Add platform'));
    await flush(tester);
    expect(draft(tester, 'Platform name'), isEmpty);
    expect(find.text('Platform · Stocks'), findsOneWidget, reason: 'Stocks starts ticked; Orbit creates its account');
  });

  testWidgets(
    'saved UI SIP inline fund and frequency survive return and retap discards draft',
    (tester) async {
      await boot(tester);
      await open(tester, 'investments/sip/new');
      await tester.tap(find.text('New fund'));
      await flush(tester);
      await tester.enterText(input('Name'), 'Draft fund');
      await tester.enterText(input('Amount per instalment'), '456.78');
      await tester.tap(find.widgetWithText(FilterChip, 'Weekly'));
      final first = tester.state(find.byType(SipFormScreen));
      await shellReturn(tester);
      expect(first.mounted, isFalse);
      expect(draft(tester, 'Name'), 'Draft fund');
      expect(draft(tester, 'Amount per instalment'), '456.78');
      expect(
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Weekly')).selected,
        isTrue,
      );
      nav.openTab('investments');
      await flush(tester);
      expect(nav.current, 'investments');
      await open(tester, 'investments/sip/new');
      expect(find.text('New fund'), findsOneWidget);
      expect(draft(tester, 'Amount per instalment'), isEmpty);
      expect(
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Monthly')).selected,
        isTrue,
      );
    },
  );

  testWidgets(
    'saved UI IPO draft preserves explicit funding selection and Back resets defaults',
    (tester) async {
      await boot(tester);
      await open(tester, 'investments/ipo/new');
      await tester.enterText(input('Company'), 'Draft IPO');
      await tester.enterText(input('Amount blocked'), '1000');
      await pick(tester, 'Money blocked from', 'bank');
      final first = tester.state(find.byType(IpoApplyScreen));
      await shellReturn(tester);
      expect(first.mounted, isFalse);
      expect(draft(tester, 'Company'), 'Draft IPO');
      expect(draft(tester, 'Amount blocked'), '1000');
      expect(picked(tester, 'Money blocked from'), 'bank');
      nav.key.currentState!.pop();
      await flush(tester);
      await open(tester, 'investments/ipo/new');
      expect(draft(tester, 'Company'), isEmpty);
      expect(picked(tester, 'Money blocked from'), 'wallet');
    },
  );

  ScrollPosition scrollPosition(WidgetTester tester, Finder owner) => tester
      .state<ScrollableState>(
        find.descendant(of: owner, matching: find.byType(Scrollable)).first,
      )
      .position;

  Future<void> chooseDifferentDay(WidgetTester tester, String prefix) async {
    tester.testTextInput.hide();
    final button = find.widgetWithText(
      OutlinedButton,
      '$prefix${dayLabel(LocalDate.today().startOfDayEpochMs)}',
    );
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final day = LocalDate.today().day == 15 ? '16' : '15';
    await tester.tap(find.text(day).last);
    await tester.tap(find.text('OK'));
    await flush(tester);
  }

  testWidgets(
    'saved UI history filters and sort restore only for the retained subview',
    (tester) async {
      await boot(tester);
      await buy(tester);
      await tester.runAsync(() async {
        await repo.recordTrade(Fixture.units(TradeSide.sell, now, '2', '120'));
        await repo.recordTrade(
          TradeDraft(
            instrumentId: 'f',
            side: TradeSide.buy,
            at: now,
            amountPaise: 25000,
          ),
        );
        await repo.recordTrade(
          TradeDraft(
            instrumentId: 'f',
            side: TradeSide.sell,
            at: now,
            amountPaise: 15000,
            brokerPnlPaise: 5000,
          ),
        );
      });
      await flush(tester);
      await tab(tester, 'Sold');
      expect(find.text('Stocks'), findsOneWidget);
      expect(find.text('Mutual funds'), findsOneWidget);
      await tester.tap(find.byTooltip('Sort: Latest sale'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('Profit, highest first').last,
          matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
        ),
      );
      await flush(tester);
      await shellReturn(tester);
      expect(tester.widget<OrbitTabStrip>(find.byType(OrbitTabStrip)).selected, 0);
      expect(find.byType(HistoryList), findsOneWidget);
      expect(find.byTooltip('Sort: Profit, highest first'), findsOneWidget);
      await tab(tester, 'Current');
      await tab(tester, 'Sold');
      expect(find.byTooltip('Sort: Latest sale'), findsOneWidget);
    },
  );

  testWidgets(
    'saved UI holdings activity and instrument scroll follow screen lifetimes',
    (tester) async {
      final instruments = [
        for (var i = 0; i < 20; i++)
          Instrument(
            id: 'scroll-$i',
            platformId: 'p',
            name: 'Holding $i',
            kind: AssetKind.stock,
            mode: HoldingMode.units,
          ),
      ];
      await boot(
        tester,
        snapshot: Fixture().empty.copyWith(instruments: instruments),
      );
      await tester.runAsync(() async {
        for (final i in instruments) {
          await repo.recordTrade(
            TradeDraft(
              instrumentId: i.id,
              side: TradeSide.buy,
              at: now,
              quantity: ExactDecimal.parse('1'),
              price: ExactDecimal.parse('100'),
            ),
          );
        }
        for (var i = 0; i < 12; i++) {
          await repo.recordTrade(
            TradeDraft(
              instrumentId: 'scroll-0',
              side: TradeSide.buy,
              at: now,
              quantity: ExactDecimal.parse('1'),
              price: ExactDecimal.parse('100'),
            ),
          );
        }
      });
      await flush(tester);
      await tester.drag(find.byType(HoldingsList), const Offset(0, -500));
      await tester.pumpAndSettle();
      final heldOffset = scrollPosition(
        tester,
        find.byType(HoldingsList),
      ).pixels;
      expect(heldOffset, greaterThan(100));
      await shellReturn(tester);
      expect(
        scrollPosition(tester, find.byType(HoldingsList)).pixels,
        closeTo(heldOffset, 1),
      );
      await open(tester, 'investments/instrument/scroll-0');
      await tester.drag(
        find.byType(InstrumentScreen).last,
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      final detailOffset = scrollPosition(
        tester,
        find.byType(InstrumentScreen).last,
      ).pixels;
      expect(detailOffset, greaterThan(100));
      await shellReturn(tester);
      expect(
        scrollPosition(tester, find.byType(InstrumentScreen).last).pixels,
        closeTo(detailOffset, 1),
      );
      await open(tester, 'investments/instrument/scroll-1');
      expect(
        scrollPosition(tester, find.byType(InstrumentScreen).last).pixels,
        0,
      );
      nav.key.currentState!.pop();
      await flush(tester);
      expect(
        scrollPosition(tester, find.byType(InstrumentScreen).last).pixels,
        closeTo(detailOffset, 1),
      );
      nav.key.currentState!.pop();
      await flush(tester);
      expect(
        scrollPosition(tester, find.byType(HoldingsList)).pixels,
        closeTo(heldOffset, 1),
      );
      await tab(tester, 'Activity');
      expect(scrollPosition(tester, find.byType(ActivityList)).pixels, 0);
      await tester.drag(find.byType(ActivityList), const Offset(0, -350));
      await tester.pumpAndSettle();
      final activityOffset = scrollPosition(
        tester,
        find.byType(ActivityList),
      ).pixels;
      await shellReturn(tester);
      expect(
        scrollPosition(tester, find.byType(ActivityList)).pixels,
        closeTo(activityOffset, 1),
      );
      await tab(tester, 'Holdings');
      expect(scrollPosition(tester, find.byType(HoldingsList)).pixels, 0);
    },
  );

  testWidgets('saved UI setup drafts end on Back without leaking across platforms', (tester) async {
    await boot(
      tester,
      snapshot: Fixture().empty.copyWith(
        platforms: [
          Fixture.platform,
          const Platform(id: 'second', name: 'Second broker', fundingAccountId: 'bank', stocksAccountId: 'stocks'),
        ],
      ),
    );
    Finder settings(String id) => find.descendant(
      of: find.byKey(ValueKey('platform-section-$id'), skipOffstage: false),
      matching: find.text('Platform settings', skipOffstage: false),
    );
    await open(tester, 'investments/setup');
    await tester.tap(settings('p'));
    await flush(tester);
    await tester.enterText(input('Platform name'), 'Discarded platform draft');
    await shellReturn(tester);
    expect(draft(tester, 'Platform name'), 'Discarded platform draft');
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    await tester.ensureVisible(settings('second'));
    await tester.pumpAndSettle();
    await tester.tap(settings('second'));
    await flush(tester);
    expect(draft(tester, 'Platform name'), 'Second broker');
    expect(find.text('bank'), findsOneWidget);
    expect(find.text('Linked'), findsOneWidget, reason: 'only the Stocks account; no Mutual funds row');
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    await tester.tap(settings('p'));
    await flush(tester);
    expect(draft(tester, 'Platform name'), 'Broker');
  });

  testWidgets(
    'saved UI SIP selected fund start and frequency survive and save',
    (tester) async {
      const second = Instrument(
        id: 'second-fund',
        platformId: 'p',
        name: 'Second fund',
        kind: AssetKind.mf,
        mode: HoldingMode.amount,
      );
      await boot(
        tester,
        snapshot: Fixture().empty.copyWith(
          instruments: [Fixture.stock, Fixture.fund, second],
        ),
      );
      await open(tester, 'investments/sip/new');
      await pick(tester, 'Fund', 'Second fund');
      await tester.tap(find.widgetWithText(FilterChip, 'Quarterly'));
      await chooseDifferentDay(tester, 'First instalment: ');
      await tester.enterText(input('Amount per instalment'), '789.01');
      await shellReturn(tester);
      expect(picked(tester, 'Fund'), 'Second fund');
      expect(
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Quarterly')).selected,
        isTrue,
      );
      expect(draft(tester, 'Amount per instalment'), '789.01');
      final date = LocalDate(
        LocalDate.today().year,
        LocalDate.today().month,
        LocalDate.today().day == 15 ? 16 : 15,
      );
      expect(
        find.text('First instalment: ${dayLabel(date.startOfDayEpochMs)}'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Save'));
      await tester.runAsync(() => tester.tap(find.text('Save')));
      await flush(tester);
      final sip = (await tester.runAsync(repo.snapshot))!.sips.single;
      expect(
        (sip.instrumentId, sip.frequency, sip.start, sip.amountPaise),
        ('second-fund', SipFrequency.quarterly, date.toString(), 78901),
      );
    },
  );

  testWidgets('saved UI IPO platform date funding and scroll survive and save', (
    tester,
  ) async {
    await boot(
      tester,
      snapshot: Fixture().empty.copyWith(
        platforms: [
          Fixture.platform,
          const Platform(
            id: 'second',
            name: 'Second broker',
            fundingAccountId: 'bank',
            stocksAccountId: 'stocks',
            ipoAccountId: 'ipo',
          ),
        ],
      ),
    );
    await open(tester, 'investments/ipo/new');
    await pick(tester, 'Platform', 'Second broker');
    await tester.enterText(input('Company'), 'Second IPO');
    await pick(tester, 'Money blocked from', 'other');
    await tester.enterText(input('Amount blocked'), '2345.67');
    await chooseDifferentDay(tester, 'Date: ');
    // Make this short form scrollable; the default test viewport fits it whole.
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(IpoApplyScreen), const Offset(0, -150));
    await tester.pumpAndSettle();
    final offset = scrollPosition(tester, find.byType(IpoApplyScreen)).pixels;
    expect(offset, greaterThan(0));
    await shellReturn(tester);
    expect(picked(tester, 'Platform'), 'Second broker');
    expect(picked(tester, 'Money blocked from'), 'other');
    expect(draft(tester, 'Company'), 'Second IPO');
    expect(draft(tester, 'Amount blocked'), '2345.67');
    expect(
      scrollPosition(tester, find.byType(IpoApplyScreen)).pixels,
      closeTo(offset, 1),
    );
    final date = LocalDate(
      LocalDate.today().year,
      LocalDate.today().month,
      LocalDate.today().day == 15 ? 16 : 15,
    );
    expect(
      find.text('Date: ${dayLabel(date.startOfDayEpochMs)}'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Save'));
    await tester.runAsync(() => tester.tap(find.text('Save')));
    await flush(tester);
    final snapshot = (await tester.runAsync(repo.snapshot))!;
    final ipo = snapshot.ipos.single;
    final instrument = snapshot.instruments.singleWhere(
      (i) => i.id == ipo.instrumentId,
    );
    expect(
      (instrument.name, instrument.platformId, ipo.fundingAccountId),
      ('Second IPO', 'second', 'other'),
    );
    expect(
      (ipo.events.single.at, ipo.events.single.amountPaise),
      (date.startOfDayEpochMs, 234567),
    );
  });

  testWidgets('home empty state opens setup; Back returns to home tab', (
    tester,
  ) async {
    await boot(tester, snapshot: const InvestmentSnapshot());
    expect(find.text('Set up your broker or fund platform to record trades.'), findsOneWidget);
    expect(find.text('Record trade'), findsNothing);
    await tester.tap(find.text('Set up platform'));
    await flush(tester);
    expect(find.text('Platforms and accounts'), findsOneWidget);
    expect(find.text('Add your first platform'), findsOneWidget);
    expect(find.text('Add platform'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    expect(nav.current, 'investments');
  });
  testWidgets('investment home shows the Trading row only while the module is on', (tester) async {
    await boot(tester, snapshot: const InvestmentSnapshot());
    expect(find.text('Trading'), findsOneWidget);
    modules.value = ModuleState.fromSetting('investments:on,trading:off');
    await flush(tester);
    expect(find.text('Trading'), findsNothing);
    expect(find.text('Platforms and accounts'), findsOneWidget);
  });

  testWidgets('holdings cost, amount masking, instrument navigation and Back', (
    tester,
  ) async {
    await boot(tester);
    await buy(tester);
    expect(find.text('Example'), findsOneWidget);
    expect(find.text('Invested at cost'), findsOneWidget);
    expect(find.text('Market value is not tracked.'), findsOneWidget);
    expect(find.textContaining('10 shares'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide amounts'));
    await flush(tester);
    expect(find.text(money(100000)), findsNothing);
    expect(find.text('••••'), findsWidgets);
    await tester.tap(find.text('Example'));
    await flush(tester);
    expect(find.text('Recorded cost'), findsOneWidget);
    expect(find.text('Remaining purchases (oldest first)'), findsOneWidget);
    expect(find.textContaining('Average cost ••••'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    expect(nav.current, 'investments');
  });
  testWidgets('history shows partial sale and realised totals', (tester) async {
    await boot(tester);
    await buy(tester);
    await tester.runAsync(
      () => repo.recordTrade(Fixture.units(TradeSide.sell, now + 1, '4', '150')),
    );
    await flush(tester);
    await tab(tester, 'Sold');
    expect(find.text('Realised P/L'), findsNWidgets(2), reason: 'the summary card and the sold totals');
    expect(find.textContaining('Sold for ${money(60000)}'), findsOneWidget);
    expect(find.textContaining('4 shares sold · 6 still held'), findsOneWidget);
    expect(find.text('+${money(20000)}'), findsNWidgets(3), reason: 'summary card, sold totals and the row');
    await tester.tap(find.text('Example'));
    await flush(tester);
    expect(nav.current, 'investments/instrument/x');
  });
  testWidgets('activity separates deleted trades and opens owning trade', (
    tester,
  ) async {
    await boot(tester);
    final t = await buy(tester);
    await tester.runAsync(() => repo.deleteTrade(t.id));
    await flush(tester);
    await tab(tester, 'Activity');
    expect(find.text('No trades recorded yet.'), findsOneWidget);
    expect(find.text('Deleted trades'), findsOneWidget);
    await tester.tap(find.text('Buy · Example'));
    await flush(tester);
    expect(
      find.text('Deleted. Its entries are in the recycle bin.'),
      findsOneWidget,
    );
    expect(find.text('Restore trade'), findsOneWidget);
    await tester.runAsync(() => tester.tap(find.text('Restore trade')));
    await flush(tester);
    expect(
      (await tester.runAsync(repo.snapshot))!.trades.single.trashed,
      isFalse,
    );
  });
  testWidgets('setup creates the type accounts, asks only for the default bank and saves the Platform', (tester) async {
    await boot(tester, snapshot: const InvestmentSnapshot(), route: 'investments/setup');
    await tester.tap(find.text('Add platform'));
    await flush(tester);
    expect(find.text('New platform'), findsOneWidget);
    expect(find.byType(SelectorField<String>), findsOneWidget, reason: 'only the default account is chosen');
    await tester.enterText(input('Platform name'), 'Groww');
    await tester.tap(find.widgetWithText(FilterChip, 'Stocks'));
    await flush(tester);
    // Validation needs no database work, so these taps stay on the test clock (the scroll to the error animates).
    await tester.tap(find.text('Save platform'));
    await flush(tester);
    expect(find.text('Choose stocks or mutual funds'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'Stocks'));
    await tester.tap(find.widgetWithText(FilterChip, 'Mutual funds'));
    await flush(tester);
    expect(find.text('Groww · Stocks'), findsOneWidget);
    expect(find.text('Groww · Mutual funds'), findsOneWidget);
    expect(find.text('Created when you save'), findsNWidgets(2));
    await tester.tap(find.text('Save platform'));
    await flush(tester);
    expect(find.text('Choose the default account for trades'), findsOneWidget);
    // The error line sits under the field, so tap the field's label rather than the pair's centre.
    tester.testTextInput.hide();
    await tester.ensureVisible(picker('Trades from'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: picker('Trades from'), matching: find.text('Trades from')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('wallet')));
    await flush(tester);
    expect(find.text('Choose the default account for trades'), findsNothing);
    await tester.runAsync(() => tester.tap(find.text('Save platform')));
    await flush(tester);
    expect(find.text('Platforms and accounts'), findsOneWidget);
    expect(find.text('Groww'), findsOneWidget);
    final saved = (await tester.runAsync(repo.snapshot))!.platforms.single;
    final accounts = {for (final a in ledger.state.accounts) a.id: a};
    expect(accounts[saved.stocksAccountId]?.name, 'Groww · Stocks');
    expect(accounts[saved.mfAccountId]?.name, 'Groww · Mutual funds');
    final group = ledger.state.groups.singleWhere((g) => g.id == accounts[saved.stocksAccountId]!.groupId);
    expect((group.name, group.kind), ('Investments', GroupKind.investment));
    expect(
      saved,
      Platform(
        id: saved.id,
        name: 'Groww',
        fundingAccountId: 'wallet',
        stocksAccountId: saved.stocksAccountId,
        mfAccountId: saved.mfAccountId,
      ),
    );
    expect(find.byKey(ValueKey('type-account-${saved.stocksAccountId}')), findsOneWidget);
    await tester.tap(find.text('Platform settings'));
    await flush(tester);
    expect(find.text('Linked'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    expect(find.text('Add platform'), findsOneWidget);
    expect(nav.current, 'investments/setup');
  });

  testWidgets('trade money entries open plain editor and mask values', (
    tester,
  ) async {
    await boot(tester);
    final t = await buy(tester);
    await open(tester, tradeRoute(t.id));
    expect(find.text('Trade value'), findsOneWidget);
    expect(find.text('Money entries'), findsOneWidget);
    expect(find.text('Purchase money'), findsOneWidget);
    hidden.value = true;
    await flush(tester);
    expect(find.text(money(t.grossPaise)), findsNothing);
    final entry = find.byType(TxRow).first;
    await tester.tap(entry);
    await flush(tester);
    expect(nav.current, 'edit/${t.legs.first.txId}');
  });
  testWidgets(
    'trade account correction requires confirmation and updates balances',
    (tester) async {
      await boot(tester);
      final t = await buy(tester);
      await open(tester, tradeRoute(t.id));
      await pick(tester, 'Paid from', 'bank');
      expect(find.text('Change account?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await flush(tester);
      expect(
        (await tester.runAsync(repo.snapshot))!.trades.single.cashAccountId,
        'wallet',
      );
      await pick(tester, 'Paid from', 'bank');
      await tester.runAsync(() => tester.tap(find.text('Change')));
      await flush(tester);
      expect(
        (await tester.runAsync(repo.snapshot))!.trades.single.cashAccountId,
        'bank',
      );
    },
  );
  testWidgets('trade delete confirmation moves whole trade and returns', (
    tester,
  ) async {
    await boot(tester);
    final t = await buy(tester);
    await open(tester, tradeRoute(t.id));
    await tester.ensureVisible(find.text('Delete whole trade'));
    await tester.tap(find.text('Delete whole trade'));
    await flush(tester);
    expect(find.text('Delete this trade?'), findsOneWidget);
    await tester.runAsync(() => tester.tap(find.text('Delete')));
    await flush(tester);
    expect(nav.current, 'investments');
    expect(
      (await tester.runAsync(repo.snapshot))!.trades.single.trashed,
      isTrue,
    );
  });
  testWidgets('SIP pending badge confirms instalment; stop/resume schedule', (
    tester,
  ) async {
    await boot(tester);
    await tester.runAsync(
      () => repo.saveSip(
        SipSchedule(
          id: 'sip',
          instrumentId: 'f',
          frequency: SipFrequency.monthly,
          start: LocalDate.today().toString(),
          amountPaise: 12300,
        ),
        LocalDate.today(),
      ),
    );
    await flush(tester);
    await tab(tester, 'SIPs & IPOs (1)');
    expect(find.text('To check (1)'), findsOneWidget);
    await tester.runAsync(() => tester.tap(find.text('Confirm')));
    await flush(tester);
    expect(find.text('To check (1)'), findsNothing);
    expect(find.text('SIPs'), findsOneWidget);
    // Stop / Resume sit in the schedule row's overflow menu (DESIGN-OVERHAUL §3.2).
    Future<void> menu(String action) async {
      // Centred, so the row is not under the pinned tabs and chips.
      await Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('sip-sip'))), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byKey(const ValueKey('sip-sip')), matching: find.byIcon(Icons.more_vert)),
      );
      await tester.pumpAndSettle();
      // The menu calls the action once it has closed, inside the test clock; the save's database steps then
      // need a few real-async turns.
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      for (var i = 0; i < 10 && find.textContaining(action == 'Stop' ? '• stopped' : '• due').evaluate().isEmpty; i++) {
        await flush(tester);
      }
    }

    await menu('Stop');
    expect(find.textContaining('• stopped'), findsOneWidget);
    await menu('Resume');
    expect(find.textContaining('• due'), findsOneWidget);
  });
  testWidgets('SIP correction reveals amounts and updates one occurrence', (
    tester,
  ) async {
    await boot(tester, masked: true);
    await tester.runAsync(
      () => repo.saveSip(
        SipSchedule(
          id: 'sip',
          instrumentId: 'f',
          frequency: SipFrequency.monthly,
          start: LocalDate.today().toString(),
          amountPaise: 12300,
        ),
        LocalDate.today(),
      ),
    );
    await flush(tester);
    await tab(tester, 'SIPs & IPOs (1)');
    await tester.tap(find.text('Correct'));
    await flush(tester);
    expect(find.text('Amounts are visible while editing.'), findsOneWidget);
    expect(find.text('Correct instalment'), findsOneWidget);
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Amount invested (₹)',
    );
    await tester.enterText(field, '150.00');
    await tester.runAsync(() => tester.tap(find.text('Save')));
    await flush(tester);
    expect(
      (await tester.runAsync(repo.snapshot))!.trades.single.grossPaise,
      15000,
    );
    expect(find.text('Amounts are visible while editing.'), findsNothing);
  });
  testWidgets('IPO list shows blocked and awaiting amount, opens application', (
    tester,
  ) async {
    await boot(tester);
    await tester.runAsync(() => repo.ipoApply('x', 'wallet', 15000, now));
    await flush(tester);
    await tab(tester, 'SIPs & IPOs');
    await tab(tester, 'IPOs');
    expect(find.textContaining(' • awaiting ${money(15000)}'), findsOneWidget);
    await tester.tap(find.text('Example'));
    await flush(tester);
    expect(nav.current, startsWith('investments/ipo/'));
  });
  testWidgets('missing investment and trade show explicit empty states', (
    tester,
  ) async {
    await boot(tester, route: 'investments/instrument/gone');
    expect(find.text('This investment no longer exists.'), findsOneWidget);
    await open(tester, 'investments/trade/gone');
    expect(find.text('This trade no longer exists.'), findsOneWidget);
  });
  testWidgets('damaged records show attention text on home', (tester) async {
    await boot(tester);
    await tester.runAsync(
      () => db.customUpdate(
        "UPDATE investment_records SET json = '{}'",
        updates: {db.investmentRecords},
      ),
    );
    await flush(tester);
    expect(
      find.text(
        'Investment records need attention. Restore a backup or contact support.',
      ),
      findsOneWidget,
    );
  });
  testWidgets('Profit & loss action opens the period screen for the current financial year', (
    tester,
  ) async {
    await boot(tester);
    await buy(tester);
    await tester.tap(find.byTooltip('Profit & loss'));
    await flush(tester);
    expect(find.text('Profit and loss'), findsWidgets);
    final fy = LocalDate.today().month >= 4 ? LocalDate.today().year : LocalDate.today().year - 1;
    expect(find.textContaining('FY $fy-'), findsOneWidget);
    expect(
      RouteTable.specIn(pnlRoutes, 'investments/pnl').bar,
      isTrue,
    );
    await tester.tap(find.byIcon(Icons.chevron_left));
    await flush(tester);
    expect(find.textContaining('FY ${fy - 1}-'), findsOneWidget);
    expect(find.text('Nothing sold this year'), findsOneWidget);
    expect(find.textContaining('tax'), findsNothing);
  });
  testWidgets('P/L sale row opens the sale drill-down with its lots and trade link', (
    tester,
  ) async {
    await boot(tester);
    await buy(tester);
    await tester.runAsync(
      () => repo.recordTrade(Fixture.units(TradeSide.sell, now, '2', '120', fee: 30)),
    );
    await flush(tester);
    await open(tester, 'investments/pnl');
    await tester.tap(find.textContaining('2 units'));
    await flush(tester);
    expect(nav.current, startsWith('investments/pnl/sale/'));
    expect(find.text('Sold 5 Nov 2026'), findsOneWidget);
    expect(find.text('Lots used (1)'), findsOneWidget);
    expect(find.text('2 bought 5 Nov 2026'), findsOneWidget);
    expect(find.text('Buying ${money(10)} · selling ${money(30)}'), findsOneWidget);
    expect(find.textContaining('tax'), findsNothing);
    expect(find.textContaining('term'), findsNothing);
    await tester.ensureVisible(find.text('Open the trade'));
    await tester.tap(find.text('Open the trade'));
    await flush(tester);
    expect(nav.current, startsWith('investments/trade/'));
    await open(tester, 'investments/pnl/sale/gone');
    expect(find.text('This sale no longer exists'), findsOneWidget);
  });
  testWidgets('SIP editor saves existing fund and catches up only once', (
    tester,
  ) async {
    await boot(tester, route: 'investments/sip/new', masked: true);
    expect(find.text('Amounts are visible while editing.'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Amount per instalment',
    );
    await tester.enterText(field, '250');
    tester.testTextInput.hide();
    await flush(tester);
    await tester.ensureVisible(find.text('Save'));
    await tester.runAsync(() => tester.tap(find.text('Save')));
    await flush(tester);
    final s = (await tester.runAsync(repo.snapshot))!;
    expect(s.sips.single.amountPaise, 25000);
    expect(s.trades.single.confirmed, isFalse);
  });
  testWidgets('SIP new fund fields and date dialog preserve editor on cancel', (
    tester,
  ) async {
    await boot(
      tester,
      snapshot: const InvestmentSnapshot(platforms: [Fixture.platform]),
      route: 'investments/sip/new',
    );
    expect(
      find.text('The fund is tracked by amount; units and NAV stay unknown.'),
      findsOneWidget,
    );
    final name = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Name',
    );
    await tester.enterText(name, 'New Fund');
    final date = find.widgetWithText(
      OutlinedButton,
      'First instalment: ${dayLabel(LocalDate.today().startOfDayEpochMs)}',
    );
    await tester.tap(date);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await flush(tester);
    expect(find.text('New Fund'), findsOneWidget);
    final amount = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Amount per instalment',
    );
    await tester.enterText(amount, '100');
    tester.testTextInput.hide();
    await flush(tester);
    await tester.ensureVisible(find.text('Save'));
    await tester.runAsync(() => tester.tap(find.text('Save')));
    await flush(tester);
    final s = (await tester.runAsync(repo.snapshot))!;
    expect(s.instruments.single.name, 'New Fund');
    expect(s.sips.single.instrumentId, s.instruments.single.id);
  });
  testWidgets(
    'IPO apply has no tab bar, reveals amounts and reuses matching instrument',
    (tester) async {
      await boot(tester, route: 'investments/ipo/new', masked: true);
      expect(find.text('Home'), findsNothing);
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      await tester.enterText(field('Company'), 'example');
      await tester.enterText(field('Amount blocked'), '1000');
      tester.testTextInput.hide();
      await flush(tester);
      await tester.ensureVisible(find.text('Save'));
      await tester.runAsync(() => tester.tap(find.text('Save')));
      await flush(tester);
      final s = (await tester.runAsync(repo.snapshot))!;
      expect(s.ipos.single.instrumentId, 'x');
      expect(s.instruments, hasLength(2));
    },
  );
  testWidgets(
    'IPO apply without mapping and missing detail have explicit instructions',
    (tester) async {
      await boot(
        tester,
        snapshot: const InvestmentSnapshot(),
        route: 'investments/ipo/new',
      );
      expect(
        find.text(
          'None of your platforms has an IPO account yet.',
        ),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull);
      await tester.tap(find.byTooltip('Back'));
      await flush(tester);
      await open(tester, 'investments/ipo/gone');
      expect(find.text('This IPO no longer exists.'), findsOneWidget);
    },
  );
  testWidgets(
    'IPO detail refuses premature close, records allotment/refund and closes',
    (tester) async {
      await boot(tester, masked: true);
      await tester.runAsync(() => repo.ipoApply('x', 'wallet', 15000, now));
      await flush(tester);
      final a = (await tester.runAsync(repo.snapshot))!.ipos.single;
      await open(tester, ipoRoute(a.id));
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Still outstanding'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.text('Close')));
      await flush(tester);
      expect(
        find.text(
          'Money is still outstanding. Record the allotment or refund first.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Allotment'));
      await flush(tester);
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      await tester.enterText(field('Shares allotted'), '1.5');
      await tester.enterText(field('Issue price (₹)'), '100');
      await tester.tap(find.text('Save'));
      await flush(tester);
      expect(find.text('Enter whole shares and the price'), findsOneWidget);
      await tester.enterText(field('Shares allotted'), '1');
      await tester.runAsync(() => tester.tap(find.text('Save')));
      await flush(tester);
      expect(find.text('Shares allotted: 1'), findsOneWidget);
      await tester.tap(find.text('Refund').last);
      await flush(tester);
      await tester.enterText(field('Amount refunded (₹)'), '50');
      await tester.runAsync(() => tester.tap(find.text('Save')));
      await flush(tester);
      await tester.runAsync(() => tester.tap(find.text('Close')));
      await flush(tester);
      expect(find.text('Closed'), findsOneWidget);
      expect(
        (await tester.runAsync(repo.snapshot))!.ipos.single.closed,
        isTrue,
      );
    },
  );
  testWidgets('investment home fits a narrow phone and keeps tab/FAB targets', (
    tester,
  ) async {
    await boot(tester);
    await buy(tester);
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await flush(tester);
    expect(find.text('Record trade'), findsOneWidget);
    await tab(tester, 'SIPs & IPOs');
    expect(find.text('New SIP'), findsOneWidget);
    await tab(tester, 'IPOs');
    expect(find.text('Apply for IPO'), findsOneWidget);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await flush(tester);
    expect(find.text('Apply for IPO'), findsOneWidget);
    // At 3× the summary card is taller than the screen; scrolling pins the tabs under the bar.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
    await tester.pumpAndSettle();
    await tab(tester, 'Holdings');
    expect(find.text('Record trade'), findsOneWidget);
  });
  testWidgets('every pushed investment page returns with Back', (tester) async {
    await boot(tester);
    for (final route in [
      'investments/setup',
      'investments/instrument/gone',
      'investments/trade/gone',
      'investments/new',
      'investments/sip/new',
      'investments/ipo/new',
      'investments/ipo/gone',
      'investments/pnl/sale/gone',
    ]) {
      await open(tester, route);
      await tester.tap(find.byTooltip('Back'));
      await flush(tester);
      expect(nav.current, 'investments', reason: route);
    }
  });
  testWidgets(
    'home has explicit loading state before investment records arrive',
    (tester) async {
      await boot(tester);
      repo.view.value = const InvestmentView();
      await tester.pumpAndSettle();
      expect(find.text('Loading investments…'), findsOneWidget);
      expect(
        find.text('No holdings yet. Record a purchase to start.'),
        findsNothing,
      );
    },
  );

  // ---------------------------------------------------------------- Record trade (0.6 F5 wizard)

  final wizardList = find.descendant(of: find.byType(TradeWizardScreen), matching: find.byType(Scrollable)).first;

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.scrollUntilVisible(input(label), 80, scrollable: wizardList);
    await tester.enterText(input(label), text);
    await tester.pump();
  }

  /// Scrolls the wizard until [f] is built and visible (steps are lazy lists).
  Future<void> seen(WidgetTester tester, Finder f) async {
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(f, 80, scrollable: wizardList);
    expect(f, findsOneWidget);
  }

  Future<void> answers(WidgetTester tester) async {
    await tester.tap(find.text('Your answers'));
    await tester.pumpAndSettle();
  }

  Future<void> saveTrade(WidgetTester tester) async {
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Save')));
    await flush(tester);
  }

  testWidgets('EUR setup asks for an explicit INR rate, selects the new bank and creates the INR stocks account', (
    tester,
  ) async {
    final eurOnly = Fixture().data.copyWith(
      accounts: [],
      groups: [],
      currencies: const [Currency(code: 'EUR', name: 'Euro', symbol: '€', rate: 1, main: true)],
    );
    await boot(tester, data: eurOnly, snapshot: const InvestmentSnapshot(), route: 'investments/setup');
    await tapText(tester, 'Add platform');
    await tester.enterText(input('Platform name'), 'Euro ledger broker');
    await tester.pump();
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Stocks')).selected, isTrue);
    final savePlatform = find.widgetWithText(OrbitButton, 'Save platform');
    expect(tester.widget<OrbitButton>(savePlatform).onPressed, isNull);
    final rateField = input('EUR for 1 INR');
    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    await tapText(tester, 'Add account');
    final rateEditor = find.descendant(of: rateField, matching: find.byType(EditableText));
    expect(tester.widget<EditableText>(rateEditor).controller.text, isEmpty);
    for (final invalid in ['0', '-0.02', 'NaN', 'Infinity']) {
      await tester.enterText(rateField, invalid);
      await tester.pump();
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
    }
    await tapText(tester, 'Cancel');
    expect((await tester.runAsync(ledger.dao.snapshot))!.currencies.map((c) => c.code), ['EUR']);

    await tapText(tester, 'Add account');
    await tester.enterText(rateField, '0.011');
    await tester.pump();
    await tester.tap(continueButton);
    await waitForRoute(tester, 'accountEdit/new?kind=bank&currency=INR');
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    final afterCancel = (await tester.runAsync(ledger.dao.snapshot))!;
    expect(afterCancel.accounts, isEmpty);
    expect(afterCancel.currencies.where((c) => !c.main).single.rate, 0.011);
    expect(afterCancel.currencies.where((c) => c.main).single.code, 'EUR');

    await tapText(tester, 'Add account');
    expect(nav.current, 'accountEdit/new?kind=bank&currency=INR');
    await tester.enterText(input('Name'), 'Rupee bank');
    await tester.enterText(input('Amount'), '5000');
    await flush(tester);
    final saveAccount = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(saveAccount).onPressed, isNotNull);
    await tester.runAsync(() => tester.tap(saveAccount));
    await waitForRoute(tester, 'investments/setup');
    expect(find.text('Rupee bank'), findsOneWidget);

    expect(find.text('Euro ledger broker · Stocks', skipOffstage: false), findsOneWidget, reason: 'created on save');
    expect(tester.widget<OrbitButton>(savePlatform).onPressed, isNotNull);
    await tester.runAsync(() => tester.tap(savePlatform));
    await flush(tester);

    final data = (await tester.runAsync(ledger.dao.snapshot))!;
    final platform = (await tester.runAsync(repo.snapshot))!.platforms.single;
    final accounts = {for (final account in data.accounts) account.id: account};
    final groups = {for (final group in data.groups) group.id: group.kind};
    expect(accounts[platform.fundingAccountId]?.currency, 'INR');
    expect(accounts[platform.stocksAccountId]?.currency, 'INR');
    expect(groups[accounts[platform.fundingAccountId]?.groupId], GroupKind.bank);
    expect(groups[accounts[platform.stocksAccountId]?.groupId], GroupKind.investment);
    final roundTrip = Backup.fromJson(Backup.toJson(data, ledger.state.settings));
    expect(roundTrip.currencies, data.currencies);

    await open(tester, 'investments/new');
    await tapText(tester, 'Buy');
    await tapText(tester, 'Stock');
    await tapText(tester, 'Euro ledger broker');
    await tapText(tester, 'New holding');
    await type(tester, 'Name', 'Synthetic stock');
    await tapText(tester, 'Next');
    await type(tester, 'Shares', '2');
    await type(tester, 'Price per share', '100');
    await tapText(tester, 'Review');
    await saveTrade(tester);
    final trade = (await tester.runAsync(repo.snapshot))!.trades.single;
    expect(trade.cashAccountId, platform.fundingAccountId);
    expect(trade.grossPaise, 20000);
    expect(ledger.state.mainCurrency, 'EUR');
  });

  testWidgets('Record trade: Buy → kind → platform → holding → details → review, saved with amounts revealed', (
    tester,
  ) async {
    await boot(tester, masked: true, route: 'investments/new');
    expect(find.text('Record trade'), findsOneWidget);
    expect(find.text('Step 1 of 6'), findsOneWidget);
    expect(find.text('Amounts are visible while editing.'), findsOneWidget);
    await tapText(tester, 'Buy');
    expect(find.text('What are you buying?'), findsOneWidget);
    expect(find.text('Other, e.g. PF'), findsNothing, reason: 'no platform holds other investments (D1)');
    await tapText(tester, 'Stock');
    await tapText(tester, 'Broker');
    expect(find.text('Previously held'), findsNWidgets(2), reason: 'section title and the holding detail');
    await tapText(tester, 'Example');
    expect(find.text('Step 5 of 6'), findsOneWidget);
    expect(find.text('Buy · Stock · Broker · Example'), findsOneWidget);
    await answers(tester);
    expect(find.bySemanticsLabel('Change Buy or sell: Buy'), findsOneWidget);
    await type(tester, 'Shares', '1.5');
    await tapText(tester, 'Review');
    expect(find.text('Shares must be whole numbers'), findsOneWidget);
    await type(tester, 'Shares', '10');
    await type(tester, 'Price per share', '100');
    await type(tester, 'Charges (optional)', '5');
    await tapText(tester, 'Review');
    expect(find.text('Buy 10 shares of Example'), findsOneWidget);
    await seen(tester, find.text('Entries Orbit will add'));
    await seen(tester, find.text('Purchase money'));
    await seen(tester, find.text('Buy charges'));
    await saveTrade(tester);
    final trade = (await tester.runAsync(repo.snapshot))!.trades.single;
    expect((trade.quantity, trade.grossPaise, trade.chargesPaise, trade.cashAccountId), ('10', 100000, 500, 'wallet'));
    expect(find.byType(TradeWizardScreen), findsNothing);
  });

  testWidgets('Record trade: a new holding saves only with its trade; Back walks every step and closes', (
    tester,
  ) async {
    await boot(tester, route: 'investments/new');
    await tapText(tester, 'Buy');
    await tapText(tester, 'Mutual fund');
    await tapText(tester, 'Broker');
    await tapText(tester, 'New holding');
    await tapText(tester, 'Next');
    expect(find.text('Enter a name'), findsOneWidget);
    await type(tester, 'Name', 'Index Fund');
    await tapText(tester, 'Only the amount');
    await tapText(tester, 'Next');
    expect(find.text('Step 5 of 6'), findsOneWidget);
    await type(tester, 'Amount invested', '500.75');
    for (final step in [4, 3, 2, 1]) {
      tester.testTextInput.hide();
      await tester.tap(find.byTooltip('Back'));
      await flush(tester);
      expect(find.text('Step $step of 6'), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Back'));
    await flush(tester);
    expect(find.byType(TradeWizardScreen), findsNothing);
    expect((await tester.runAsync(repo.snapshot))!.instruments.map((i) => i.name), isNot(contains('Index Fund')));

    await open(tester, 'investments/new');
    await tapText(tester, 'Buy');
    await tapText(tester, 'Mutual fund');
    await tapText(tester, 'Broker');
    await tapText(tester, 'New holding');
    await type(tester, 'Name', 'Index Fund');
    await tapText(tester, 'Only the amount');
    await tapText(tester, 'Next');
    await type(tester, 'Amount invested', '500.75');
    await tapText(tester, 'Total paid');
    await type(tester, 'Total paid', '510.75');
    await tapText(tester, 'Review');
    expect(find.text('New holding'), findsOneWidget);
    await saveTrade(tester);
    final s = (await tester.runAsync(repo.snapshot))!;
    final fund = s.instruments.singleWhere((i) => i.name == 'Index Fund');
    expect((fund.platformId, fund.kind, fund.mode), ('p', AssetKind.mf, HoldingMode.amount));
    final trade = s.trades.single;
    expect((trade.instrumentId, trade.grossPaise, trade.chargesPaise), (fund.id, 50075, 1000));
  });

  testWidgets('Record trade: Sell from a holding opens on details, blocks over-selling and previews lots', (
    tester,
  ) async {
    await boot(tester);
    await buy(tester);
    await open(tester, 'investments/new?instrument=x&side=SELL');
    expect(find.text('Step 5 of 6'), findsOneWidget);
    expect(find.text('You hold 10 shares'), findsOneWidget);
    await type(tester, 'Shares', '11');
    await type(tester, 'Price per share', '120');
    await tapText(tester, 'Review');
    expect(find.text('More than you hold (10)'), findsOneWidget);
    await type(tester, 'Shares', '2');
    await tapText(tester, 'Total received');
    await type(tester, 'Total received', '235');
    await tapText(tester, 'Review');
    expect(find.text('Sell 2 shares of Example'), findsOneWidget);
    await seen(tester, find.text('Lots sold (oldest first)'));
    await seen(tester, find.text('2 bought 5 Nov 2026'));
    await seen(tester, find.text('Buying ${money(10)} · selling ${money(500)}'));
    await seen(tester, find.text('Realised profit'));
    await saveTrade(tester);
    final sale = (await tester.runAsync(repo.snapshot))!.trades.singleWhere((t) => t.side == TradeSide.sell);
    expect((sale.grossPaise, sale.chargesPaise), (24000, 500));
  });

  testWidgets('Record trade: a sale dated before the buy is refused by the ledger on review', (tester) async {
    await boot(tester);
    await tester.runAsync(
      () => repo.recordTrade(Fixture.units(TradeSide.buy, LocalDate.today().startOfDayEpochMs, '10', '100')),
    );
    await flush(tester);
    await open(tester, 'investments/new?instrument=x&side=SELL');
    await tapText(tester, 'Date');
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').last);
    await tester.tap(find.text('OK'));
    await flush(tester);
    await type(tester, 'Shares', '2');
    await type(tester, 'Price per share', '120');
    await tapText(tester, 'Review');
    expect(find.textContaining('on this date'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull);
  });

  testWidgets('Record trade: Sell with nothing held explains why and Record a buy switches to Buy', (tester) async {
    await boot(tester, route: 'investments/new');
    await tapText(tester, 'Sell');
    expect(find.text('You have nothing to sell yet.'), findsOneWidget);
    await tapText(tester, 'Record a buy');
    expect(find.text('What are you buying?'), findsOneWidget);
  });

  testWidgets('Record trade: changing Buy to Sell clears the later answers', (tester) async {
    await boot(tester);
    await buy(tester);
    await open(tester, 'investments/new');
    await tapText(tester, 'Buy');
    await tapText(tester, 'Stock');
    expect(find.text('Step 3 of 6'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Change Buy or sell: Buy'));
    await flush(tester);
    await tapText(tester, 'Sell');
    expect(find.text('Step 2 of 6'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Change Kind')), findsNothing);
    expect(find.text('Nothing to sell'), findsOneWidget, reason: 'no mutual funds held');
  });

  testWidgets('Record trade: no platform shows the setup gate', (tester) async {
    await boot(tester, snapshot: const InvestmentSnapshot(), route: 'investments/new');
    await tapText(tester, 'Buy');
    expect(find.text('Set up your broker or fund platform to record trades.'), findsOneWidget);
    await tapText(tester, 'Set up platform');
    expect(nav.current, 'investments/setup');
  });

  testWidgets('Record trade: a typed platform gate returns the new eligible platform selected', (tester) async {
    final stockOnly = Fixture.platform.copyWith(mfAccountId: null);
    await boot(
      tester,
      snapshot: InvestmentSnapshot(platforms: [stockOnly], instruments: [Fixture.stock]),
    );
    await open(tester, 'investments/new');
    await tapText(tester, 'Buy');
    await tapText(tester, 'Mutual fund');
    expect(find.text('Step 3 of 6'), findsOneWidget);
    await tapText(tester, 'Set up platform');
    expect(nav.current, 'investments/setup?kind=mf');
    await tapText(tester, 'Add platform');
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Mutual funds')).selected, isTrue);
    await tester.enterText(input('Platform name'), 'Funds broker');
    await tester.pump();
    expect(find.text('Funds broker · Mutual funds', skipOffstage: false), findsOneWidget);
    await pick(tester, 'Trades from', 'bank');
    await tester.runAsync(() => tester.tap(find.text('Save platform')));
    await flush(tester);
    expect(nav.current, 'investments/new');
    await flush(tester);
    expect(find.text('Step 4 of 6'), findsOneWidget);
    expect(find.text('Funds broker'), findsOneWidget);
  });

  testWidgets('Record trade: step and answers survive shell recreation; a new route starts empty', (tester) async {
    await boot(tester);
    const route = 'investments/new?instrument=x&side=BUY';
    await open(tester, route);
    await type(tester, 'Shares', '7');
    await type(tester, 'Note (optional)', 'First route');
    await shellReturn(tester);
    expect(find.text('Review'), findsOneWidget);
    expect(draft(tester, 'Shares'), '7');
    await seen(tester, input('Note (optional)'));
    expect(draft(tester, 'Note (optional)'), 'First route');
    nav.key.currentState!.pop();
    await flush(tester);
    await open(tester, route);
    expect(draft(tester, 'Shares'), isEmpty);
  });

  testWidgets('F5 screens meet the tap-target, label and contrast guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await boot(tester);
    await buy(tester);
    // The extended FAB floats over the list at rest; check with the list scrolled to its end (its padding).
    await tester.drag(find.byType(HoldingsList), const Offset(0, -600));
    await tester.pumpAndSettle();
    await expectMeetsOrbitGuidelines(tester);
    await open(tester, 'investments/new');
    await expectMeetsOrbitGuidelines(tester);
    await tapText(tester, 'Buy');
    await tapText(tester, 'Stock');
    await tapText(tester, 'Broker');
    await expectMeetsOrbitGuidelines(tester);
    await tapText(tester, 'Example');
    await expectMeetsOrbitGuidelines(tester);
    nav.key.currentState!.pop();
    await flush(tester);
    await open(tester, 'investments/setup');
    await expectMeetsOrbitGuidelines(tester);
    await tapText(tester, 'Platform settings');
    await expectMeetsOrbitGuidelines(tester);
    handle.dispose();
  });

  testWidgets('home and Record trade fit a 360 dp phone at font scale 1.3 with large amounts', (tester) async {
    await boot(tester);
    await tester.runAsync(
      () => repo.recordTrade(Fixture.units(TradeSide.buy, now, '123456', '9876.54', fee: 999999)),
    );
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await flush(tester);
    expect(find.text('Example'), findsOneWidget);
    await open(tester, 'investments/new?instrument=x&side=SELL');
    await type(tester, 'Shares', '100000');
    await type(tester, 'Price per share', '99999.99');
    await tapText(tester, 'Review');
    await seen(tester, find.text('Entries Orbit will add'));
    expect(tester.takeException(), isNull);
  });

  group('0.6 F5 B1/B2', () {
    const day = 86400000;

    /// Two platforms, each with a stock and an amount-only fund (synthetic).
    InvestmentSnapshot twoPlatforms() => Fixture().empty.copyWith(
      platforms: [
        Fixture.platform,
        const Platform(
          id: 'p2',
          name: 'Second broker',
          fundingAccountId: 'bank',
          stocksAccountId: 'other',
          mfAccountId: 'mf',
          ipoAccountId: 'ipo',
        ),
      ],
      instruments: const [
        Fixture.stock,
        Instrument(id: 'f', platformId: 'p', name: 'Alpha fund', kind: AssetKind.mf, mode: HoldingMode.amount),
        Instrument(id: 'y', platformId: 'p2', name: 'Second stock', kind: AssetKind.stock, mode: HoldingMode.units),
        Instrument(id: 'f2', platformId: 'p2', name: 'Second fund', kind: AssetKind.mf, mode: HoldingMode.amount),
      ],
    );

    Future<void> choosePlatform(WidgetTester tester, String name) async {
      await tester.tap(find.text('All platforms'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await flush(tester);
    }

    testWidgets('Edit trade: Trade page → Details prefilled → Review lists the later sale → Save, then Undo', (
      tester,
    ) async {
      await boot(tester);
      final b = await buy(tester);
      await tester.runAsync(() => repo.recordTrade(Fixture.units(TradeSide.sell, now + day, '5', '120')));
      await flush(tester);
      await open(tester, tradeRoute(b.id));
      await tester.ensureVisible(find.text('Edit trade'));
      await tester.tap(find.text('Edit trade'));
      await waitForRoute(tester, editTradeRoute(b.id));
      expect(find.text('Editing a recorded trade'), findsOneWidget);
      expect(draft(tester, 'Shares'), '10');
      expect(draft(tester, 'Price per share'), '100');
      await answers(tester);
      expect(find.bySemanticsLabel('Change Buy or sell: Buy'), findsNothing, reason: 'steps 1–4 are locked');
      expect(find.text('To move this trade to another holding, delete it and record it again.'), findsOneWidget);
      await type(tester, 'Price per share', '130');
      await tapText(tester, 'Review');
      await seen(tester, find.text('Entries after the edit'));
      await seen(tester, find.text('Also updates'));
      await seen(tester, find.textContaining('Sale of 5'));
      expect(find.textContaining('profit ${money(10000)} → loss ${money(5000)}'), findsOneWidget);
      await saveTrade(tester);
      expect(find.byType(TradeWizardScreen), findsNothing);
      expect(find.text('Trade updated, with 1 later sale'), findsOneWidget);
      var s = (await tester.runAsync(repo.snapshot))!;
      expect(s.trades.firstWhere((t) => t.id == b.id).grossPaise, 130000);
      expect(
        s.trades.firstWhere((t) => t.side == TradeSide.sell).legs.map((l) => l.role.code),
        contains('REALISED_LOSS'),
      );
      await tester.runAsync(() => tester.tap(find.text('Undo')));
      await flush(tester);
      s = (await tester.runAsync(repo.snapshot))!;
      expect(s.trades.firstWhere((t) => t.id == b.id), b);
    });

    testWidgets('Edit trade: Back from Details closes; an imported trade says why it cannot be edited', (
      tester,
    ) async {
      await boot(tester);
      final b = await buy(tester);
      await open(tester, editTradeRoute(b.id));
      tester.testTextInput.hide();
      await tester.tap(find.byTooltip('Back'));
      await flush(tester);
      expect(find.byType(TradeWizardScreen), findsNothing);
      final s = (await tester.runAsync(repo.snapshot))!;
      expect(s.trades.single, b);
      expect(InvestmentLedger.editIssue(s, b.copyWith(origin: TradeOrigin.sip)), 'Edit the instalment from SIPs');
    });

    testWidgets('Record trade from a selected platform skips the Platform step (the reported broker mix)', (
      tester,
    ) async {
      await boot(tester, snapshot: twoPlatforms());
      await choosePlatform(tester, 'Second broker');
      await tester.tap(find.text('Record trade'));
      await waitForRoute(tester, 'investments/new?platform=p2');
      await tapText(tester, 'Buy');
      await tapText(tester, 'Stock');
      expect(find.text('Which holding?'), findsOneWidget);
      expect(find.text('Second stock'), findsOneWidget);
      expect(find.text('Example'), findsNothing, reason: "the other platform's holding is not offered");
    });

    testWidgets("SIPs & IPOs show only the selected platform's SIPs, IPOs and pending count", (tester) async {
      await boot(tester, snapshot: twoPlatforms());
      await tester.runAsync(() async {
        final today = LocalDate.today();
        await repo.saveSip(
          SipSchedule(
            id: 's1',
            instrumentId: 'f',
            frequency: SipFrequency.monthly,
            start: today.toString(),
            amountPaise: 1000,
          ),
          today,
        );
        await repo.saveSip(
          const SipSchedule(
            id: 's2',
            instrumentId: 'f2',
            frequency: SipFrequency.monthly,
            start: '2099-01-01',
            amountPaise: 2000,
          ),
          today,
        );
        await repo.ipoApply('x', 'wallet', 10000, now);
        await repo.ipoApply('y', 'bank', 20000, now);
      });
      await flush(tester);
      expect(find.text('SIPs & IPOs (1)'), findsOneWidget);
      await choosePlatform(tester, 'Second broker');
      expect(find.text('SIPs & IPOs'), findsOneWidget, reason: "the pending instalment is the other platform's");
      await tab(tester, 'SIPs & IPOs');
      expect(find.text('Second fund'), findsOneWidget);
      expect(find.text('Alpha fund'), findsNothing);
      await tab(tester, 'IPOs');
      expect(find.text('Second stock'), findsOneWidget);
      expect(find.text('Example'), findsNothing);
      await tab(tester, 'SIPs');
      await tester.tap(find.text('New SIP'));
      await waitForRoute(tester, 'investments/sip/new?platform=p2');
    });

    testWidgets("New SIP asks for the platform first and lists only that platform's funds", (tester) async {
      await boot(tester, snapshot: twoPlatforms(), route: 'investments/sip/new?platform=p2');
      expect(picked(tester, 'Platform'), 'Second broker');
      expect(picked(tester, 'Fund'), 'Second fund');
      await tester.ensureVisible(picker('Fund'));
      await tester.tap(picker('Fund'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.byType(OrbitListRow)), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Alpha fund')), findsNothing);
      expect(find.descendant(of: sheet, matching: find.text('Second broker')), findsOneWidget);
      await tester.tap(find.descendant(of: sheet, matching: find.text('Second fund')));
      await flush(tester);
      await pick(tester, 'Platform', 'Broker');
      expect(picked(tester, 'Fund'), 'Alpha fund');
    });
  });

  group('0.6 F5 design overhaul step 3a', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
    }

    /// Two platforms (synthetic), the stock bought and partly sold so rows carry a realised P/L line.
    InvestmentSnapshot twoBrokers() => Fixture().empty.copyWith(
      platforms: [
        Fixture.platform,
        const Platform(id: 'p2', name: 'Second broker', fundingAccountId: 'bank', stocksAccountId: 'stocks'),
      ],
    );

    Future<void> buyAndSell(WidgetTester tester) async {
      await buy(tester);
      await tester.runAsync(() => repo.recordTrade(Fixture.units(TradeSide.sell, now + 1, '4', '150')));
      await flush(tester);
    }

    Finder summary() => find.byKey(const Key('investments-summary'));
    Finder controls() => find.byKey(const Key('investments-controls'));

    testWidgets('home: one summary card above the tabs, then one chip line with sort; no segmented control', (
      tester,
    ) async {
      await boot(tester, snapshot: twoBrokers());
      await buyAndSell(tester);
      expect(find.byType(OrbitCard), findsOneWidget);
      expect(find.descendant(of: summary(), matching: find.text('Invested at cost')), findsOneWidget);
      expect(find.descendant(of: summary(), matching: find.text('Realised P/L')), findsOneWidget);
      expect(
        tester.getRect(summary()).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(OrbitTabStrip)).top),
        reason: 'the card sits above the tabs',
      );
      expect(find.byType(OrbitSegmentedControl<HoldingsView>), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      for (final label in ['All platforms', 'Current', 'Sold']) {
        expect(find.descendant(of: controls(), matching: find.widgetWithText(ChoiceChip, label)), findsOneWidget);
      }
      expect(find.descendant(of: controls(), matching: find.byTooltip('Sort: Invested amount')), findsOneWidget);
      // One line: every chip and the sort action share a row.
      final y = tester.getCenter(find.widgetWithText(ChoiceChip, 'Current')).dy;
      expect(tester.getCenter(find.byTooltip('Sort: Invested amount')).dy, moreOrLessEquals(y, epsilon: 1));
      expect(tester.getCenter(find.widgetWithText(ChoiceChip, 'All platforms')).dy, moreOrLessEquals(y, epsilon: 1));
      await tab(tester, 'SIPs & IPOs');
      for (final label in ['SIPs', 'IPOs']) {
        expect(find.descendant(of: controls(), matching: find.widgetWithText(ChoiceChip, label)), findsOneWidget);
      }
      expect(find.byKey(const Key('investments-sort')), findsNothing);
      await tab(tester, 'Activity');
      expect(find.descendant(of: controls(), matching: find.byType(ChoiceChip)), findsOneWidget);
    });

    testWidgets('holding row: no icon, "Platform · quantity", value with a signed P/L line', (tester) async {
      await boot(tester);
      await buyAndSell(tester);
      final row = find.ancestor(of: find.text('Example'), matching: find.byType(OrbitListRow)).first;
      expect(find.descendant(of: row, matching: find.byType(Icon)), findsNothing);
      expect(find.descendant(of: row, matching: find.text('Broker · 6 shares')), findsOneWidget);
      final pnl = tester.widget<Text>(find.descendant(of: row, matching: find.text('+₹200.00')));
      expect(pnl.style?.fontSize, 12);
      expect(tester.widget<Text>(find.descendant(of: row, matching: find.text('Example'))).style?.fontSize, 14);
      await tab(tester, 'Sold');
      final sold = find.ancestor(of: find.text('Example'), matching: find.byType(OrbitListRow)).first;
      expect(find.descendant(of: sold, matching: find.byType(Icon)), findsNothing);
    });

    testWidgets('platform chip opens the two-level picker and filters; Current/Sold chips switch the list', (
      tester,
    ) async {
      await boot(tester, snapshot: twoBrokers());
      await buy(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'All platforms'));
      await tester.pumpAndSettle();
      expect(find.byType(OrbitTwoLevelPicker<String>), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Second broker')));
      await flush(tester);
      expect(find.widgetWithText(ChoiceChip, 'Second broker'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Second broker')).selected, isTrue);
      expect(find.text('Example'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Second broker'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('All platforms')));
      await flush(tester);
      expect(find.text('Example'), findsOneWidget);
      await tab(tester, 'Sold');
      expect(find.byType(HistoryList), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Sold')).selected, isTrue);
    });

    testWidgets('SIP rows show "amount • frequency • status" and a day-over-month date chip; IPO rows too', (
      tester,
    ) async {
      await boot(tester);
      await tester.runAsync(() async {
        await repo.saveSip(
          const SipSchedule(
            id: 'later',
            instrumentId: 'f',
            frequency: SipFrequency.monthly,
            start: '2099-01-05',
            amountPaise: 500000,
          ),
          LocalDate.today(),
        );
        await repo.ipoApply('x', 'wallet', 15000, now);
      });
      await flush(tester);
      await tab(tester, 'SIPs & IPOs');
      final row = find.byKey(const ValueKey('sip-later'));
      expect(
        find.descendant(of: row, matching: find.textContaining('${money(500000)} • Monthly • due in')),
        findsOneWidget,
      );
      final chip = find.descendant(of: row, matching: find.byType(DateChip));
      expect(tester.getSize(chip).width, DateChip.width);
      expect(find.descendant(of: chip, matching: find.text('5')), findsOneWidget);
      expect(find.descendant(of: chip, matching: find.text('Jan')), findsOneWidget);
      expect(
        tester.getCenter(find.descendant(of: chip, matching: find.text('5'))).dy,
        lessThan(tester.getCenter(find.descendant(of: chip, matching: find.text('Jan'))).dy),
      );
      await tab(tester, 'IPOs');
      expect(find.byType(DateChip), findsOneWidget);
      expect(find.textContaining('${money(15000)} blocked • awaiting'), findsOneWidget);
    });

    testWidgets('home header and chip line fit 360 dp at text scale 1.3 with two platforms and large amounts', (
      tester,
    ) async {
      await boot(tester, snapshot: twoBrokers());
      await tester.runAsync(
        () => repo.recordTrade(Fixture.units(TradeSide.buy, now, '123456', '9876.54', fee: 999999)),
      );
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(1080, 2340);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await flush(tester);
      final card = tester.getRect(find.descendant(of: summary(), matching: find.byType(Material)).first);
      expect(card.left, OrbitSpacing.gutter);
      expect(card.right, 360 - OrbitSpacing.gutter);
      for (final text in tester.widgetList<Text>(find.descendant(of: summary(), matching: find.byType(Text)))) {
        expect(text.maxLines ?? 1, lessThanOrEqualTo(2));
      }
      final figure = find.descendant(of: summary(), matching: find.byType(MoneyText)).first;
      expect(tester.getRect(figure).right, lessThanOrEqualTo(360 - OrbitSpacing.gutter));
      // Chips keep one line and 48 dp targets; the line scrolls sideways rather than wrapping.
      final chips = tester.widgetList<ChoiceChip>(find.descendant(of: controls(), matching: find.byType(ChoiceChip)));
      expect(chips, hasLength(3));
      for (final chip in find.descendant(of: controls(), matching: find.byType(ChoiceChip)).evaluate()) {
        expect(tester.getSize(find.byWidget(chip.widget)).height, greaterThanOrEqualTo(OrbitDimensions.touchTarget));
      }
      expect(tester.getSize(controls()).height, lessThan(OrbitDimensions.touchTarget * 1.3 + 2 * OrbitSpacing.xs + 1));
      final row = find.ancestor(of: find.text('Example'), matching: find.byType(OrbitListRow)).first;
      expect(tester.getRect(row).right, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('sort stays fully visible and tappable at 360 dp, text scale $scale, without scrolling', (
        tester,
      ) async {
        await boot(tester, snapshot: twoBrokers());
        await buyAndSell(tester);
        tester.view.devicePixelRatio = 3;
        tester.view.physicalSize = const Size(1080, 2340);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        await flush(tester);
        final sort = find.byKey(const Key('investments-sort'));
        final rect = tester.getRect(sort);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(360 - OrbitSpacing.s));
        expect(rect.width, greaterThanOrEqualTo(OrbitDimensions.touchTarget));
        expect(rect.height, greaterThanOrEqualTo(OrbitDimensions.touchTarget));
        expect(find.byTooltip('Sort: Invested amount'), findsOneWidget);
        // The sort sits on the chip line, outside the sideways-scrolling chips.
        final chips = find.byKey(const Key('investments-chips'));
        expect(find.descendant(of: chips, matching: sort), findsNothing);
        expect(rect.center.dy, moreOrLessEquals(tester.getCenter(chips).dy, epsilon: 1));
        expect(tester.getRect(chips).right, lessThanOrEqualTo(rect.left));
        await tester.tap(sort);
        await tester.pumpAndSettle();
        expect(find.byWidgetPredicate((w) => w is CheckedPopupMenuItem), findsNWidgets(3));
        await tester.tap(
          find.ancestor(of: find.text('Name').last, matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem)),
        );
        await flush(tester);
        expect(find.byTooltip('Sort: Name'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('summary card right-aligns the holdings count with the realised P/L value', (tester) async {
      await boot(tester, snapshot: twoBrokers());
      await buyAndSell(tester);
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(1080, 2340);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await flush(tester);
      Finder value(String label) => find
          .descendant(
            of: find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is Flex)).first,
            matching: find.byType(Text),
          )
          .last;
      final count = tester.getRect(value('Current holdings'));
      final pnl = tester.getRect(value('Realised P/L'));
      expect(tester.widget<Text>(value('Current holdings')).data, '1');
      expect(count.right, moreOrLessEquals(pnl.right, epsilon: 0.5));
      final card = tester.getRect(find.descendant(of: summary(), matching: find.byType(Material)).first);
      expect(count.right, moreOrLessEquals(card.right - OrbitSpacing.cardPadding, epsilon: 0.5));
    });

    for (final brightness in Brightness.values) {
      testWidgets('summary, chips, rows and P/L meet 4.5:1 in the ${brightness.name} theme', (tester) async {
        final theme = orbitTheme(brightness: brightness);
        final scheme = theme.colorScheme;
        final tokens = theme.extension<OrbitTokens>()!;
        await boot(tester, snapshot: twoBrokers(), brightness: brightness);
        await buyAndSell(tester);
        final card = OrbitCard.fill(scheme);
        for (final text in tester.widgetList<Text>(find.descendant(of: summary(), matching: find.byType(Text)))) {
          final color = text.style?.color ?? scheme.onSurface;
          expect(contrast(color, card), greaterThanOrEqualTo(4.5), reason: 'card: ${text.data}');
        }
        final row = find.ancestor(of: find.text('Example'), matching: find.byType(OrbitListRow)).first;
        for (final text in tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))) {
          final color = text.style?.color ?? scheme.onSurface;
          expect(contrast(color, scheme.surface), greaterThanOrEqualTo(4.5), reason: 'row: ${text.data}');
        }
        final pnl = tester.widget<Text>(find.descendant(of: row, matching: find.text('+₹200.00')));
        expect(pnl.style?.color, tokens.income);
        final sort = tester.widget<Icon>(
          find.descendant(of: find.byKey(const Key('investments-sort')), matching: find.byType(Icon)),
        );
        expect(contrast(sort.color!, scheme.surface), greaterThanOrEqualTo(4.5));
        for (final (label, selected) in [('All platforms', false), ('Current', true)]) {
          final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));
          final fill = selected
              ? (theme.chipTheme.selectedColor ?? scheme.secondaryContainer)
              : (theme.chipTheme.backgroundColor ?? scheme.surfaceContainerLow);
          expect(contrast(chip.labelStyle!.color!, fill), greaterThanOrEqualTo(4.5), reason: 'chip $label');
        }
      });
    }

    testWidgets('Record trade with more than six holdings: Find a holding opens grouped search', (tester) async {
      final many = [
        for (var n = 1; n <= 8; n++)
          Instrument(
            id: 's$n',
            platformId: 'p',
            name: 'Sample stock $n',
            kind: AssetKind.stock,
            mode: HoldingMode.units,
          ),
      ];
      await boot(tester, snapshot: Fixture().empty.copyWith(instruments: many));
      await tester.runAsync(
        () => repo.recordTrade(
          TradeDraft(
            instrumentId: 's2',
            side: TradeSide.buy,
            at: now,
            quantity: ExactDecimal.parse('3'),
            price: ExactDecimal.parse('10'),
          ),
        ),
      );
      await flush(tester);
      await open(tester, 'investments/new');
      await tapText(tester, 'Buy');
      await tapText(tester, 'Stock');
      await tapText(tester, 'Broker');
      expect(find.text('Which holding?'), findsOneWidget);
      expect(find.text('Sample stock 5'), findsNothing, reason: 'the long list is not one page');
      await tapText(tester, 'Find a holding');
      final sheet = find.byType(OrbitTwoLevelPicker<String>);
      expect(sheet, findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.widgetWithText(ChoiceChip, 'Held now')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.widgetWithText(ChoiceChip, 'Previously held')), findsOneWidget);
      // Short enough for "All"; the Held now chip shows only what is held.
      await tester.tap(find.descendant(of: sheet, matching: find.widgetWithText(ChoiceChip, 'Held now')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheet, matching: find.text('Sample stock 2')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Sample stock 7')), findsNothing);
      await tester.tap(find.descendant(of: sheet, matching: find.widgetWithText(ChoiceChip, 'Previously held')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheet, matching: find.text('Sample stock 1')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Sample stock 2')), findsNothing);
      // Typing searches across both groups; the keyboard was not opened by the sheet itself.
      await tester.enterText(find.descendant(of: sheet, matching: find.byType(TextField)), 'stock 7');
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheet, matching: find.byType(OrbitListRow)), findsOneWidget);
      await tester.tap(find.descendant(of: sheet, matching: find.byType(OrbitListRow)));
      await flush(tester);
      expect(find.text('Details'), findsWidgets);
      expect(find.text('Find a holding'), findsNothing);
    });

    testWidgets('Record trade with six or fewer holdings keeps the inline rows', (tester) async {
      await boot(tester);
      await open(tester, 'investments/new');
      await tapText(tester, 'Buy');
      await tapText(tester, 'Stock');
      await tapText(tester, 'Broker');
      expect(find.text('Find a holding'), findsNothing);
      expect(find.text('Example'), findsOneWidget);
    });

    testWidgets('New SIP: more than six funds open the fund picker with search on that platform', (tester) async {
      final funds = [
        for (var n = 1; n <= 8; n++)
          Instrument(id: 'mf$n', platformId: 'p', name: 'Sample fund $n', kind: AssetKind.mf, mode: HoldingMode.amount),
      ];
      await boot(
        tester,
        snapshot: Fixture().empty.copyWith(instruments: funds),
        route: 'investments/sip/new',
      );
      await tester.ensureVisible(picker('Fund'));
      await tester.tap(picker('Fund'));
      await tester.pumpAndSettle();
      final sheet = find.byType(OrbitTwoLevelPicker<String>);
      expect(sheet, findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.widgetWithText(ChoiceChip, 'Broker')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byType(TextField)), findsOneWidget);
      await tester.enterText(find.descendant(of: sheet, matching: find.byType(TextField)), 'fund 6');
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: sheet, matching: find.byType(OrbitListRow)));
      await flush(tester);
      expect(picked(tester, 'Fund'), 'Sample fund 6');
    });

    testWidgets('setup category rows open the two-level category picker', (tester) async {
      await boot(tester, route: 'investments/setup');
      await tapText(tester, 'Platform settings');
      // The fixture platform has categories, so the optional group may already be open.
      Future<void> tapAnywhere(String text) async {
        final target = find.text(text, skipOffstage: false).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      if (find.text('Charges', skipOffstage: false).evaluate().isEmpty) await tapAnywhere('Categories (optional)');
      await tapAnywhere('Charges');
      expect(find.byType(OrbitTwoLevelPicker<String>), findsOneWidget);
    });

    testWidgets('IPO "Money blocked from" and the trade\'s "Paid from" use the account picker with balances', (
      tester,
    ) async {
      await boot(tester);
      final t = await buy(tester);
      Future<void> expectAccountPicker(String label) async {
        await tester.ensureVisible(picker(label));
        await tester.pumpAndSettle();
        await tester.tap(picker(label));
        await tester.pumpAndSettle();
        final sheet = find.byType(OrbitTwoLevelPicker<String>);
        expect(sheet, findsOneWidget);
        expect(tester.widget<OrbitTwoLevelPicker<String>>(sheet).title, label);
        final wallet = find.ancestor(
          of: find.descendant(of: sheet, matching: find.text('wallet')),
          matching: find.byType(OrbitListRow),
        );
        expect(find.descendant(of: wallet, matching: find.byType(MoneyText)), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }

      await open(tester, tradeRoute(t.id));
      await expectAccountPicker('Paid from');
      expect(find.text('Change account?'), findsNothing, reason: 'closing the picker changes nothing');
      expect(find.byType(Picker<String>), findsNothing);
      nav.key.currentState!.pop();
      await flush(tester);
      await open(tester, 'investments/ipo/new');
      await expectAccountPicker('Money blocked from');
    });
  });

  group('0.6 F5 investments rework', () {
    /// ₹500.00 moved straight into the stocks account, outside any trade (synthetic).
    final direct = Tx(
      id: 'direct',
      type: TxType.transfer,
      date: now,
      accountId: 'wallet',
      toAccountId: 'stocks',
      amount: 50000,
      createdAt: now,
      updatedAt: now,
    );
    OrbitData withDirect() => Fixture().data.copyWith(txs: [direct]);

    tearDown(() => AccountMigrationScreen.backupOverride = null);

    testWidgets('Platforms and accounts shows each type account with invested and Unaccounted', (tester) async {
      await boot(tester, data: withDirect());
      await buy(tester); // ₹1,000 of shares from wallet, ₹0.50 charges
      await open(tester, 'investments/setup');
      expect(find.text('Platforms and accounts'), findsOneWidget);
      final stocks = find.byKey(const ValueKey('type-account-stocks'));
      for (final text in ['Invested ${money(100000)}', 'Unaccounted ${money(50000)}']) {
        expect(find.descendant(of: stocks, matching: find.text(text)), findsOneWidget);
      }
      expect(
        find.descendant(of: stocks, matching: find.byType(MoneyText)),
        findsOneWidget,
        reason: 'the balance',
      );
      expect(find.byKey(const Key('investments-update-row')), findsOneWidget, reason: 'fixture accounts predate it');
      await tester.tap(stocks);
      await flush(tester);
      expect(nav.current, unaccountedRoute('stocks'));
      expect(find.byKey(const Key('unaccounted-summary')), findsOneWidget);
      expect(find.text('+${money(50000)}'), findsOneWidget, reason: 'the direct transfer, as its effect');
      expect(find.text('From wallet'), findsOneWidget);
      expect(find.text('Moved to holdings'), findsNothing);
    });

    testWidgets('Move to a holding records a buy from Unaccounted with no money entries', (tester) async {
      await boot(tester, data: withDirect());
      await open(tester, unaccountedRoute('stocks'));
      final before = ledger.state.txs.length;
      await tapText(tester, 'Move to a holding');
      expect(nav.current, startsWith('investments/new'));
      await tapText(tester, 'Example');
      await type(tester, 'Shares', '2');
      await type(tester, 'Price per share', '100');
      await seen(tester, find.byKey(const Key('trade-cash-unaccounted')));
      expect(find.text('Charges'), findsNothing);
      await tapText(tester, 'Review');
      await seen(tester, find.byKey(const Key('trade-unaccounted-note')));
      expect(find.text('No money moves. ${money(20000)} leaves Unaccounted.'), findsOneWidget);
      await saveTrade(tester);
      final trade = (await tester.runAsync(repo.snapshot))!.trades.single;
      expect(
        (trade.origin, trade.cashAccountId, trade.chargesPaise, trade.grossPaise),
        (
          TradeOrigin.unaccounted,
          'stocks',
          0,
          20000,
        ),
      );
      expect(ledger.state.txs.length, before, reason: 'no money moves');
      await open(tester, unaccountedRoute('stocks'));
      expect(find.text('Moved to holdings'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const Key('unaccounted-summary')), matching: find.text(money(30000))),
        findsOneWidget,
      );
    });

    testWidgets('the update banner opens the preview; apply backs up first, renames, and Undo restores', (
      tester,
    ) async {
      var backups = 0;
      AccountMigrationScreen.backupOverride = () async => backups++;
      await boot(tester, offerUpdate: true);
      expect(find.byKey(const Key('investments-update-banner')), findsOneWidget);
      await tester.tap(find.text('Update investment accounts'));
      await flush(tester);
      expect(nav.current, migrationRoute);
      expect(find.text('Broker · Stocks'), findsOneWidget);
      expect(find.text('Was stocks'), findsOneWidget);
      expect(find.text('Broker · Mutual funds'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.byKey(const Key('migration-apply'))));
      await flush(tester);
      await flush(tester);
      expect(backups, 1);
      expect(nav.current, 'investments');
      final names = {for (final a in ledger.state.accounts) a.id: a.name};
      expect((names['stocks'], names['mf'], names['wallet']), ('Broker · Stocks', 'Broker · Mutual funds', 'wallet'));
      expect(find.byKey(const Key('investments-update-banner')), findsNothing, reason: 'nothing left to update');
      await tester.runAsync(() => tester.tap(find.text('Undo')));
      await flush(tester);
      await flush(tester);
      final restored = {for (final a in ledger.state.accounts) a.id: a.name};
      expect((restored['stocks'], restored['mf']), ('stocks', 'mf'));
    });

    testWidgets('Trades from offers neither Shared accounts nor the platform\'s own accounts', (tester) async {
      final base = Fixture().data;
      await boot(
        tester,
        data: base.copyWith(
          groups: [
            ...base.groups,
            const AccountGroup(id: 'gs', name: 'Shared', kind: GroupKind.shared, sortOrder: 1),
          ],
          accounts: [
            ...base.accounts,
            const Account(id: 'split', name: 'Split app', groupId: 'gs', currency: 'INR', hidden: false, sortOrder: 9),
          ],
        ),
        route: 'investments/setup',
      );
      await tapText(tester, 'Platform settings');
      await tester.scrollUntilVisible(
        picker('Trades from'),
        80,
        scrollable: find.descendant(of: find.byType(PlatformForm), matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(picker('Trades from'));
      await tester.pumpAndSettle();
      final sheet = find.byType(OrbitTwoLevelPicker<String>);
      Finder option(String name) => find.descendant(of: sheet, matching: find.text(name), skipOffstage: false);
      for (final ok in ['wallet', 'bank']) {
        expect(option(ok), findsWidgets, reason: ok);
      }
      for (final no in ['Split app', 'stocks', 'mf', 'ipo']) {
        expect(option(no), findsNothing, reason: no);
      }
    });

    testWidgets('Undo is refused once investments changed after the update', (tester) async {
      await boot(tester);
      final (undo, failed) = (await tester.runAsync(() => repo.applyAccountMigration(() async {})))!;
      expect((undo != null, failed), (true, null));
      await buy(tester);
      final problem = await tester.runAsync(() => repo.undoAccountMigration(undo!));
      expect(problem, 'Investments changed since the update. Restore the backup instead.');
      await flush(tester);
      expect(ledger.state.accounts.singleWhere((a) => a.id == 'stocks').name, 'Broker · Stocks');
    });

    testWidgets('a failed backup stops the update and changes nothing', (tester) async {
      AccountMigrationScreen.backupOverride = () async => throw StateError('disk full');
      await boot(tester, route: migrationRoute);
      await tester.runAsync(() => tester.tap(find.byKey(const Key('migration-apply'))));
      await flush(tester);
      await flush(tester);
      expect(nav.current, migrationRoute);
      expect(find.textContaining('Backup failed, so nothing was changed.'), findsOneWidget);
      expect(ledger.state.accounts.singleWhere((a) => a.id == 'stocks').name, 'stocks');
    });

    // R.12: each new or changed screen at 360 dp × text scale 1.0/1.3 × light/dark.
    for (final scale in [1.0, 1.3]) {
      for (final brightness in Brightness.values) {
        testWidgets('rework screens fit 360 dp at ${scale}x in ${brightness.name}', (tester) async {
          final handle = tester.ensureSemantics();
          await boot(tester, data: withDirect(), brightness: brightness, offerUpdate: true);
          await tester.runAsync(
            () => repo.recordTrade(Fixture.units(TradeSide.buy, now, '123456', '9876.54', fee: 999999)),
          );
          tester.view.devicePixelRatio = 3;
          tester.view.physicalSize = const Size(1080, 2340);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          });
          await flush(tester);

          void fits(String screen) {
            expect(tester.takeException(), isNull, reason: screen);
            for (final row in find.byType(OrbitListRow).evaluate()) {
              final r = tester.getRect(find.byWidget(row.widget));
              expect(r.left >= 0 && r.right <= 360.01, isTrue, reason: '$screen: row inside the viewport ($r)');
            }
          }

          void alignedTrailing(String screen, Finder rows) {
            final edges = {
              for (final row in rows.evaluate())
                for (final m
                    in find.descendant(of: find.byWidget(row.widget), matching: find.byType(MoneyText)).evaluate())
                  tester.getRect(find.byWidget(m.widget)).right.roundToDouble(),
            };
            expect(edges.length, lessThanOrEqualTo(1), reason: '$screen: trailing amounts share one right edge');
          }

          void fullyVisible(Finder label) {
            expect(label.hitTestable(), findsOneWidget);
            expect(tester.renderObject<RenderParagraph>(label).didExceedMaxLines, isFalse);
          }

          // Home: summary card with the Unaccounted line and the update banner.
          expect(find.byKey(const Key('investments-unaccounted-line')), findsOneWidget);
          expect(
            tester.getSize(find.byKey(const Key('investments-unaccounted-line'))).height,
            greaterThanOrEqualTo(48),
          );
          expect(find.byKey(const Key('investments-update-banner')), findsOneWidget);
          fits('home');
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

          await open(tester, 'investments/setup');
          fits('Platforms and accounts');
          final stocks = find.byKey(const ValueKey('type-account-stocks'));
          for (final start in ['Invested ', 'Unaccounted ']) {
            fullyVisible(find.descendant(of: stocks, matching: find.textContaining(start)));
          }
          alignedTrailing(
            'Platforms and accounts',
            find.byWidgetPredicate(
              (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('type-account-'),
            ),
          );
          await expectMeetsOrbitGuidelines(tester);

          await tapText(tester, 'Platform settings');
          expect(find.text('Edit platform'), findsOneWidget);
          fits('Edit platform');
          final categories = find.text('Categories (optional)');
          await tester.scrollUntilVisible(
            categories,
            80,
            scrollable: find.descendant(of: find.byType(PlatformForm), matching: find.byType(Scrollable)).first,
          );
          await tester.pumpAndSettle();
          fullyVisible(categories);
          await expectMeetsOrbitGuidelines(tester);
          await tester.tap(find.byTooltip('Back'));
          await flush(tester);

          await open(tester, unaccountedRoute('stocks'));
          fits('Unaccounted');
          fullyVisible(find.text('Move to a holding'));
          fullyVisible(find.text('Record a sale'));
          final card = find.byKey(const Key('unaccounted-summary'));
          final cardRight = tester.getRect(card).right;
          for (final k in ['unaccounted-balance', 'unaccounted-invested']) {
            final amount = find.descendant(of: find.byKey(Key(k)), matching: find.byType(MoneyText));
            // The card's rect includes its gutter margin; the amount ends at the padding inside it.
            expect(
              cardRight - tester.getRect(amount).right,
              closeTo(OrbitSpacing.gutter + OrbitSpacing.cardPadding, 1),
              reason: k,
            );
          }
          await expectMeetsOrbitGuidelines(tester);

          await open(tester, migrationRoute);
          fits('Update investment accounts');
          fullyVisible(find.text('Back up and update'));
          fullyVisible(find.text('Not now'));
          await expectMeetsOrbitGuidelines(tester);

          await open(tester, newTradeRoute(null, TradeSide.buy, null, 'stocks'));
          await tapText(tester, 'Example');
          await type(tester, 'Shares', '100000');
          await type(tester, 'Price per share', '99999.99');
          await seen(tester, find.byKey(const Key('trade-cash-unaccounted')));
          fits('Record trade from Unaccounted');
          await tapText(tester, 'Review');
          await seen(tester, find.byKey(const Key('trade-unaccounted-note')));
          fits('Review from Unaccounted');
          handle.dispose();
        });
      }
    }
  });
}
