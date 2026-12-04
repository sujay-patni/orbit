import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/accounts/presentation/accounts_routes.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/home/presentation/home_routes.dart';
import 'package:orbit/features/more/presentation/more_guards.dart';
import 'package:orbit/features/search/presentation/search_routes.dart';
import 'package:orbit/features/stats/presentation/stats_routes.dart';
import 'package:orbit/features/transactions/presentation/transactions_routes.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart' as model;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:sqlite3/sqlite3.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed;
  @override
  Future<Uint8List> seal(Uint8List plain) async => plain;
}

const cash = model.Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const bank = model.Account(
  id: 'bank',
  name: 'Bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
const food = model.Category(
  id: 'food',
  name: 'Food',
  type: model.TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);

const salary = model.Category(
  id: 'salary',
  name: 'Salary',
  type: model.TxType.income,
  parentId: null,
  sortOrder: 0,
  archived: false,
);

class MoneyHarness {
  bool _closed = false;
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late LedgerStore store;
  late OrbitNavigator nav;
  final backup = ValueNotifier(const AutoBackupStatus());
  final hidden = ValueNotifier(false);

  Future<void> boot(
    WidgetTester t,
    String route, {
    model.OrbitData data = const model.OrbitData(
      groups: [],
      accounts: [],
      categories: [],
      recurring: [],
      currencies: [],
      txs: [],
    ),
    String? previous,
    Widget? preview,
    Settings settings = const Settings(),
    LedgerGuards? guards,
    double textScale = 1,
    EditorExtensions extensions = const EditorExtensions(),
    Map<String, OrbitPageBuilder> extraRoutes = const {},
    List<model.Category> categories = const [food],
    ThemeData? theme,
    HelpTopicResolver? helpTopics,
  }) async {
    await t.runAsync(() async {
      tmp = Directory.systemTemp.createTempSync('orbit_money');
      final raw = sqlite3.open('${tmp.path}/orbit.db');
      final sql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();
      for (final line in sql.split('\n')) {
        if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
          raw.execute(line);
        }
      }
      raw.execute('PRAGMA user_version = 13');
      raw.close();
      db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
      await OrbitDao(db).replaceAll(
        data.copyWith(
          accounts: const [cash, bank],
          categories: categories,
          groups: const [
            model.AccountGroup(
              id: 'g',
              name: 'Bank',
              kind: model.GroupKind.bank,
              sortOrder: 0,
            ),
          ],
          currencies: const [
            model.Currency(
              code: 'INR',
              name: 'Rupee',
              symbol: '₹',
              rate: 1,
              main: true,
            ),
          ],
        ),
      );
      runtime = await OrbitRuntime.create(
        db,
        tmp,
        settingsFile: MemoryKeyValueStore(settings.toPrefs()),
        backupPrefs: MemoryKeyValueStore(),
        cipher: _Cipher(),
      );
      await runtime.start();
      store = LedgerStore(
        runtime,
        guards: CompositeGuards([
          moreGuards(runtime),
          ?guards,
        ], accountSaver: moreAccountSaver(runtime)),
      )..editorExtensions = extensions;
      await store.start();
    });
    nav = OrbitNavigator((context, settings) {
      if (settings.name == 'preview' && preview != null) return preview;
      final match =
          RouteTable.matchIn({
            ...homeRootRoutes,
            ...transactionsRoutes,
            ...accountsRoutes,
            ...statsRoutes,
            ...searchRoutes,
          }, settings) ??
          RouteTable.matchIn(extraRoutes, settings);
      return match == null ? Scaffold(body: Text(settings.name ?? 'home')) : match.$1(context, match.$2);
    });
    await t.pumpWidget(
      MaterialApp(
        theme: theme ?? orbitTheme(),
        navigatorKey: nav.key,
        navigatorObservers: [nav.observer],
        onGenerateRoute: nav.route,
        initialRoute: 'home',
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: ValueListenableBuilder<bool>(
            valueListenable: hidden,
            builder: (context, value, _) => LedgerScope(
              store: store,
              child: AmountPrivacy(
                hidden: value,
                enabled: true,
                toggle: () => hidden.value = !value,
                child: OrbitShell(
                  nav: nav,
                  helpTopicForRoute: helpTopics,
                  backupStatus: backup,
                  openBackup: () {},
                  hideBackupBanner: () {},
                  leaveApp: () {},
                  child: child!,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (previous != null) unawaited(nav.push<void>(previous));
    unawaited(nav.push<void>(route));
    await t.pumpAndSettle();
    await _completeGoals(t, GoalsRepository.of(runtime).refresh());
    // The final Goals notification lands after the last drain pump; render it
    // so ready-gated controls are enabled before the first interaction.
    await t.pumpAndSettle();
    addTearDown(() async {
      if (!_closed) await close(t);
    });
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.runAsync(() async {
      await t.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pumpAndSettle();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
    await t.pumpAndSettle();
  }

  Future<void> _completeGoals(WidgetTester t, Future<void> work) async {
    var done = false;
    final completion = work.whenComplete(() => done = true);
    for (var i = 0; !done && i < 100; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      // Advance fake time too: stream-query cleanup may wait on a timer.
      await t.pump(const Duration(milliseconds: 10));
    }
    expect(done, isTrue, reason: 'Pending work must drain in the widget zone');
    await completion;
  }

  Future<void> close(WidgetTester t) async {
    if (_closed) return;
    _closed = true;
    await t.pumpWidget(const SizedBox());
    store.dispose();
    // Route consumers start asynchronous Goals reads in the fake widget zone.
    // Keep pumping that zone while SQLite completes; awaiting the pending read
    // from runAsync alone would prevent its fake-zone continuations from running.
    await _completeGoals(t, GoalsRepository.of(runtime).dispose());
    // Unmounted pages may still owe watched-query cancellations (e.g. saved
    // searches); closing from the widget zone lets those continuations run.
    await _completeGoals(t, db.close());
    await t.runAsync(() async => tmp.deleteSync(recursive: true));
    nav.dispose();
    backup.dispose();
    hidden.dispose();
  }
}
