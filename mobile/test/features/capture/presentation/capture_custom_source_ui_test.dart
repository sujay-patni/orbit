// Synthetic senders, apps and messages; in-memory database and fake bridges. No device or permission.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_reads.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_account_picker.dart' show describeHint;
import 'package:orbit/features/capture/presentation/capture_find_sources_screen.dart';
import 'package:orbit/features/capture/presentation/capture_setup_screen.dart';
import 'package:orbit/features/capture/presentation/capture_teach_screen.dart';
import 'package:orbit/features/capture/presentation/capture_unread_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Recent, so the 30-day retention window used by the unread list keeps these messages.
final _t = DateTime.now().millisecondsSinceEpoch - 60 * 60000;
const _odd = 'XYZ Bank: INR 250.00 moved out of acct ending 1234 towards shop@ybl. Code ABC12345';
const _readable = 'Rs.250.00 debited from A/c XX1234 to VPA shop@ybl on 02-01-26. UPI Ref 612345678901';

CaptureMessage _sms(String body, {String sender = 'VM-XYZBNK', String key = 's1'}) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: sender,
  body: body,
  receivedAt: _t,
  deliveryKey: key,
);

class _Bridge extends NoCaptureBridge implements CaptureDiscoveryBridge {
  Set<String>? senders, packages;
  var permissionRequests = 0;
  List<CaptureMessage> inbox = const [];
  @override
  Future<void> requestSmsPermission() async => permissionRequests++;
  @override
  Future<CaptureStatus> status() async => const CaptureStatus(smsPermission: true);
  @override
  Future<void> setSmsSenders(Set<String> codes) async => senders = codes;
  @override
  Future<void> setSources(Set<String> packages) async => this.packages = packages;
  @override
  Future<List<CaptureMessage>> scanSmsAll(int from, int to) async => inbox;
  @override
  Future<List<LaunchableCaptureApp>> launchableApps() async => const [
    (package: 'com.example.notes', label: 'Notes'),
    (package: 'com.example.zbank', label: 'Zed Bank'),
  ];
}

void main() {
  late OrbitDatabase db;
  late CaptureRepository repo;
  late _Bridge bridge;
  var n = 0;

  setUp(() async {
    db = OrbitDatabase(NativeDatabase.memory());
    n = 0;
    repo = CaptureRepository(db, RestoreMutationBoundary(), ValueNotifier(0), clock: () => _t, ids: () => 'id${n++}');
    bridge = _Bridge();
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: false,
          enabled: true,
          toggle: () {},
          child: Scaffold(body: child),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> enable(WidgetTester tester) => tester.runAsync(() async {
    await OrbitDao(db).upsertCurrency(const Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true));
    await repo.saveSettings(const CaptureSettings(enabled: true, smsEnabled: true), expectedGeneration: 0);
  });

  testWidgets('Find my bank\'s messages lists payment senders; ticking adds them to the SMS allowlist', (tester) async {
    await enable(tester);
    bridge.inbox = [
      _sms(_readable),
      _sms(_readable.replaceFirst('250.00', '80.00'), key: 's2'),
      _sms('Your OTP is 445566 for login', sender: 'AD-OTPSVC', key: 's3'),
    ];
    var done = 0;
    await pump(
      tester,
      CaptureFindSenders(
        repository: repo,
        bridge: bridge,
        discovery: bridge,
        generation: 0,
        baseCurrency: 'INR',
        configuredCurrencies: const {'INR'},
        onDone: () => done++,
        clock: () => _t,
      ),
    );
    expect(find.text('XYZBNK'), findsOneWidget);
    expect(find.textContaining('2 payment messages'), findsOneWidget);
    expect(find.text('OTPSVC'), findsNothing);
    await tester.tap(find.text('XYZBNK'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('capture.find.add')));
    await settle(tester);
    expect(done, 1);
    final config = (await tester.runAsync(repo.config))!;
    expect(config.customSources.values.single.code, 'XYZBNK');
    expect(bridge.senders, contains('XYZBNK'));
  });

  testWidgets('Add an app adds the tapped app to the notification allowlist', (tester) async {
    await enable(tester);
    var done = 0;
    await pump(
      tester,
      CaptureAddApp(repository: repo, bridge: bridge, discovery: bridge, generation: 0, onDone: () => done++),
    );
    expect(tester.getTopLeft(find.text('Zed Bank')).dy, lessThan(tester.getTopLeft(find.text('Notes')).dy));
    await tester.tap(find.text('Zed Bank'));
    await settle(tester);
    expect(done, 1);
    expect(bridge.packages, contains('com.example.zbank'));
  });

  testWidgets('setup lists own sources and removes one after confirmation', (tester) async {
    await enable(tester);
    await tester.runAsync(
      () => repo.saveSource(
        const CaptureSource(id: 'xyz', kind: CaptureSourceKind.sms, code: 'XYZBNK', label: 'XYZ Bank', createdAt: 1),
        expectedGeneration: 0,
      ),
    );
    await pump(
      tester,
      CaptureSetup(repository: repo, bridge: bridge, generation: 0, onFindSenders: () async {}, onAddApp: () async {}),
    );
    final row = find.byKey(const ValueKey('capture.custom.xyz'));
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('SMS from XYZBNK · general reader'), findsOneWidget);
    expect(find.text("Find my bank's messages"), findsOneWidget);
    await tester.tap(find.descendant(of: row, matching: find.byType(PopupMenuButton<OrbitRowAction>)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove source'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('capture.source.confirm')));
    await settle(tester);
    expect((await tester.runAsync(repo.config))!.customSources, isEmpty);
  });

  testWidgets('Teach Orbit: tap amount and parts, preview, save, and the message is read', (tester) async {
    await enable(tester);
    final eventId = await tester.runAsync(() async {
      await repo.saveSource(
        const CaptureSource(id: 'xyz', kind: CaptureSourceKind.sms, code: 'XYZBNK', label: 'XYZ Bank', createdAt: 1),
        expectedGeneration: 0,
      );
      await repo.intake([_sms(_odd)], expectedGeneration: 0);
      return (await CaptureReads(db).unreadMessages()).single.id;
    });
    var done = 0;
    await pump(
      tester,
      CaptureTeach(
        repository: repo,
        eventId: eventId!,
        generation: 0,
        baseCurrency: 'INR',
        configuredCurrencies: const {'INR'},
        onDone: () => done++,
        ids: () => 'p1',
        clock: () => _t,
      ),
    );
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pump();
    Finder token(String text) => find.byKey(ValueKey('capture.teach.token.${_odd.indexOf(text)}'));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    // Words flow on lines like the message, not one word per full-width line (emulator finding).
    expect(tester.getTopLeft(token('INR')).dy, tester.getTopLeft(token('250.00')).dy);
    expect(tester.getSize(token('INR')).width, lessThan(200));
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await tester.pump();
    }

    await tap(token('250.00'));
    await tap(find.text('Account'));
    await tap(token('1234'));
    await tap(find.text('With'));
    await tap(token('shop@ybl.'));
    await tester.ensureVisible(find.byKey(const ValueKey('capture.teach.preview')));
    await tester.pump();
    expect(find.byKey(const ValueKey('capture.teach.result')), findsOneWidget);
    expect(find.textContaining('a/c 1234 · shop@ybl'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('capture.teach.preview'))).data, isNot(contains('250')));
    await tester.tap(find.byKey(const ValueKey('capture.teach.save')));
    await settle(tester);
    expect(done, 1);
    final items = (await tester.runAsync(repo.openItems))!;
    expect(items.single.payment.amount, 25000);
    expect((await tester.runAsync(repo.config))!.patternsFor('xyz'), hasLength(1));
  });

  testWidgets('Couldn\'t read: a custom-source message offers Teach; Not a payment removes it', (tester) async {
    await enable(tester);
    await tester.runAsync(() async {
      await repo.saveSource(
        const CaptureSource(id: 'xyz', kind: CaptureSourceKind.sms, code: 'XYZBNK', label: 'XYZ Bank', createdAt: 1),
        expectedGeneration: 0,
      );
      await repo.intake([_sms(_odd)], expectedGeneration: 0);
    });
    final taught = <String>[];
    await pump(
      tester,
      CaptureUnreadList(
        reads: CaptureReads(db),
        repository: repo,
        generation: 0,
        onTeach: (id) async => taught.add(id),
      ),
    );
    expect(find.text('XYZ Bank'), findsOneWidget);
    await tester.tap(find.text('XYZ Bank'));
    await settle(tester);
    expect(taught, hasLength(1));
    await settle(tester);
    await tester.tap(find.byType(PopupMenuButton<OrbitRowAction>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not a payment'));
    await settle(tester);
    await settle(tester);
    expect(await tester.runAsync(() => CaptureReads(db).unreadMessages()), isEmpty);
    expect(find.text('No unread messages'), findsOneWidget);
  });

  test('a custom-source account hint reads with the source label, never the internal id', () {
    const source = CaptureSource(
      id: 'xyz',
      kind: CaptureSourceKind.sms,
      code: 'XYZBNK',
      label: 'XYZ Bank',
      createdAt: 1,
    );
    const hint = AccountHint(issuer: 'custom.xyz', kind: AccountKind.bank, last4: '1234');
    expect(describeHint(hint, custom: {'xyz': source}), 'XYZ Bank account ending 1234');
    expect(describeHint(hint), 'Your source account ending 1234');
    expect(
      describeHint(const AccountHint(issuer: 'hsbc', kind: AccountKind.card, last4: '4321')),
      'HSBC card ending 4321',
    );
  });
}
