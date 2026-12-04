// Synthetic settings; in-memory database and a fake bridge. No device or Android permission.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_setup_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

class _Bridge extends NoCaptureBridge {
  Set<String>? sources;
  var opened = 0;
  @override
  Future<CaptureStatus> status() async => const CaptureStatus(listenerAccess: false, waiting: 3);
  @override
  Future<Set<String>> installedSources(Set<String> packages) async => {'com.hdfcbank.android.now'};
  @override
  Future<void> setSources(Set<String> packages) async => sources = packages;
  @override
  Future<void> openAccessSettings() async => opened++;
}

const _account = Account(id: 'bank', name: 'Example Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);

void main() {
  late OrbitDatabase db;
  late CaptureRepository repo;
  late _Bridge bridge;
  setUp(() {
    db = OrbitDatabase(NativeDatabase.memory());
    repo = CaptureRepository(db, RestoreMutationBoundary(), ValueNotifier(0));
    bridge = _Bridge();
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
  }

  Future<void> pump(WidgetTester tester, {List<Account> Function()? accounts}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: false,
          enabled: true,
          toggle: () {},
          child: Scaffold(
            body: CaptureSetup(repository: repo, bridge: bridge, generation: 0, accounts: accounts),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('off by default; sources locked until capture is on; health shows counts', (tester) async {
    await pump(tester);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value, isFalse);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile).first).onChanged, isNull);
    expect(find.text('Installed'), findsOneWidget);
    await tester.tap(find.text('Allow'));
    expect(bridge.opened, 1);
    // Health is below the fold of the lazy list: scroll to it, then read the row's own count.
    final waiting = find.widgetWithText(ListTile, 'Waiting to be read');
    await tester.scrollUntilVisible(waiting, 200, scrollable: find.byType(Scrollable).last);
    expect(find.descendant(of: waiting, matching: find.text('3')), findsOneWidget);
  });

  testWidgets('a stale mapping can be opened and cleared from setup', (tester) async {
    const hint = AccountHint(issuer: 'hsbc', kind: AccountKind.bank, last4: '5678');
    await tester.runAsync(() async {
      final dao = OrbitDao(db);
      await dao.upsertGroup(const AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0));
      await dao.upsertAccount(_account);
      await repo.mapAccount(hint, _account.id, expectedGeneration: 0);
      await dao.upsertAccount(_account.copyWith(deleted: true));
    });
    await pump(tester, accounts: () => [_account.copyWith(deleted: true)]);
    final mapping = find.widgetWithText(ListTile, 'HSBC account ending 5678');
    await tester.scrollUntilVisible(mapping, 200);
    expect(find.descendant(of: mapping, matching: find.text('Account unavailable')), findsOneWidget);
    await tester.tap(mapping);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear mapping'));
    await tester.pumpAndSettle();
    await settle(tester);
    expect((await tester.runAsync(repo.config))!.mappings, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester);
    expect(mapping, findsNothing);
  });

  testWidgets('turning capture on and ticking HDFC tells the listener exactly that package', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(SwitchListTile).first);
    await settle(tester);
    expect(bridge.sources, isEmpty);
    await tester.tap(find.byType(CheckboxListTile).first);
    await settle(tester);
    expect(bridge.sources, {'com.hdfcbank.android.now', 'com.hdfcbank.payzapp'});
    expect((await tester.runAsync(repo.config))!.settings, const CaptureSettings(enabled: true, sources: {'hdfc'}));
    await tester.tap(find.byType(SwitchListTile).first);
    await settle(tester);
    expect(bridge.sources, isEmpty, reason: 'capture off stores nothing');
  });
}
