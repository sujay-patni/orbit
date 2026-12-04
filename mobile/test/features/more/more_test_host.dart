import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/budgets/presentation/budget_routes.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/more/presentation/more_guards.dart';
import 'package:orbit/features/more/presentation/more_routes.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/security_host.dart';
import 'package:orbit/features/shared_money/data/shared_drift_adapter.dart';
import 'package:orbit/features/shared_money/presentation/people_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:sqlite3/sqlite3.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

/// Real store/DAO fixture, with synthetic Room-v13 data and in-memory preferences.
class MoreTestHost {
  bool _closed = false;
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late LedgerStore store;
  late OrbitNavigator nav;
  final backup = ValueNotifier(const AutoBackupStatus());
  GoalsRepository? goalsRepository;
  SharedDriftAdapter? sharedAdapter;

  Future<void> boot(
    WidgetTester t, {
    List<Account> accounts = const [],
    List<AccountGroup> groups = const [],
    List<Category> categories = const [],
    List<Tx> txs = const [],
    List<Tag> tags = const [],
    List<Recurring> recurring = const [],
    List<Budget> budgets = const [],
    List<Currency>? currencies,
    SecurityPreferences? securityPreferences,
    WindowPrivacy? windowPrivacy,
    Authenticator? authenticator,
    Map<String, OrbitPageBuilder> testRoutes = const {},
    String route = 'settings',
    bool hidden = false,
    bool withGoals = false,
    bool withShared = false,
    BackupKeyWrap? keyWrap,
    BackupFolder? folder,
    Future<void> Function()? seed,
    ThemeData? theme,
    HelpTopicResolver? helpTopics,
  }) async {
    await t.runAsync(() async {
      tmp = Directory.systemTemp.createTempSync('orbit_more');
      final raw = sqlite3.open('${tmp.path}/orbit.db');
      final schema = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();
      for (final line in schema.split('\n')) {
        if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
          raw.execute(line);
        }
      }
      raw.execute('PRAGMA user_version = 13');
      raw.close();
      db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
      await OrbitDao(db).replaceAll(
        OrbitData(
          groups: groups,
          accounts: accounts,
          categories: categories,
          txs: txs,
          recurring: recurring,
          currencies:
              currencies ??
              const [
                Currency(
                  code: 'INR',
                  name: 'Rupee',
                  symbol: '₹',
                  rate: 1,
                  main: true,
                ),
                Currency(
                  code: 'USD',
                  name: 'Dollar',
                  symbol: '\$',
                  rate: 85,
                  main: false,
                ),
              ],
          tags: tags,
          budgets: budgets,
        ),
      );
      runtime = await OrbitRuntime.create(
        db,
        tmp,
        settingsFile: MemoryKeyValueStore(),
        backupPrefs: MemoryKeyValueStore(),
        cipher: _Cipher(),
        keyWrap: keyWrap,
        folder: folder,
      );
      await runtime.start();
      if (withGoals) goalsRepository = GoalsRepository.of(runtime);
      if (withShared) sharedAdapter = SharedDriftAdapter.of(runtime);
      await seed?.call();
      store = LedgerStore(
        runtime,
        guards: withGoals
            ? CompositeGuards([
                moreGuards(runtime),
              ], accountSaver: moreAccountSaver(runtime))
            : const CompositeGuards([]),
      );
      await store.start();
    });
    nav = OrbitNavigator((context, settings) {
      final match = RouteTable.matchIn({
        ...moreRoutes,
        ...budgetRoutes,
        // The 0.3 records as 0.6 shows them (read-only "Older records", F4 D4). Hub integration tests override
        // these patterns with builders resolved through the actual application RouteTable.
        'people?item={item}': (context, route) => PeopleScreen(readOnly: true, initialItemId: route.query['item']),
        ...testRoutes,
      }, settings);
      return match == null ? Scaffold(body: Text('Destination: ${settings.name}')) : match.$1(context, match.$2);
    });
    Widget privateTree(Widget child) => LedgerScope(
      store: store,
      // As the app does: amounts formatted for the base currency (F1).
      child: OrbitShell(
        nav: nav,
        helpTopicForRoute: helpTopics,
        backupStatus: backup,
        openBackup: () {},
        hideBackupBanner: () {},
        leaveApp: () {},
        child: OrbitFormat.forCurrency(baseCurrency: 'INR', child: child),
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        theme: theme ?? orbitTheme(),
        builder: (context, child) => securityPreferences == null
            ? AmountPrivacy(
                hidden: hidden,
                enabled: true,
                toggle: () {},
                child: privateTree(child!),
              )
            : SecurityHost(
                runtime: runtime,
                preferences: securityPreferences,
                privacy: windowPrivacy!,
                authenticator: authenticator!,
                builder: (_) => privateTree(child!),
              ),
        home: Navigator(
          key: nav.key,
          observers: [nav.observer],
          onGenerateInitialRoutes: (_, _) => [
            nav.route(const RouteSettings(name: 'home'), instant: true),
            nav.route(const RouteSettings(name: 'more'), instant: true),
          ],
          onGenerateRoute: nav.route,
        ),
      ),
    );
    addTearDown(() async {
      if (!_closed) {
        await t.pumpWidget(const SizedBox());
        store.dispose();
        nav.dispose();
        backup.dispose();
        await goalsRepository?.dispose();
        await sharedAdapter?.dispose();
        await db.close();
        tmp.deleteSync(recursive: true);
        _closed = true;
      }
    });
    if (securityPreferences != null) await settle(t);
    unawaited(nav.push<void>(route));
    await t.pumpAndSettle();
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 3; i++) {
      await t.pump();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
    }
    await t.pumpAndSettle();
  }

  Future<void> tapRow(WidgetTester t, String label) async {
    // Settings rows stay built within ListView's default cache only when visible.
    final finder = find.text(label);
    await t.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(t.element(finder), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(finder);
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    if (_closed) return;
    _closed = true;
    await t.pumpWidget(const SizedBox());
    await settle(t);
    store.dispose();
    nav.dispose();
    backup.dispose();
    await t.runAsync(() async {
      await goalsRepository?.dispose();
      await sharedAdapter?.dispose();
      await db.close();
      tmp.deleteSync(recursive: true);
    });
  }
}
