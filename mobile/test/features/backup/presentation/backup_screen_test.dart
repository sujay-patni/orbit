import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/backup_crypto.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

/// All data here is synthetic. No real backup is read or restored.
class FakeKeyWrap implements BackupKeyWrap {
  final _aes = AesGcm.with256bits();
  final _key = SecretKey(List.generate(32, (i) => 255 - i));
  @override
  Future<({Uint8List iv, Uint8List data})> wrap(Uint8List key) async {
    final box = await _aes.encrypt(key, secretKey: _key);
    return (
      iv: Uint8List.fromList(box.nonce),
      data: Uint8List.fromList([...box.cipherText, ...box.mac.bytes]),
    );
  }

  @override
  Future<Uint8List> unwrap(Uint8List iv, Uint8List wrapped) async => Uint8List.fromList(
    await _aes.decrypt(
      SecretBox(
        wrapped.sublist(0, wrapped.length - 16),
        nonce: iv,
        mac: Mac(wrapped.sublist(wrapped.length - 16)),
      ),
      secretKey: _key,
    ),
  );
}

class FakeFolder implements BackupFolder {
  final files = <String, Uint8List>{};
  @override
  Future<void> take(String tree) async {}
  @override
  Future<void> release(String tree) async {}
  @override
  Future<String?> name(String tree) async => 'Synthetic folder';
  @override
  Future<void> write(String tree, String name, Uint8List bytes) async => files[name] = bytes;
  @override
  Future<void> rotate(String tree, String prefix, int keep) async {}
}

const group = AccountGroup(
  id: 'g',
  name: 'Synthetic bank',
  kind: GroupKind.bank,
  sortOrder: 0,
);
const current = Account(
  id: 'current',
  name: 'Current wallet',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const restored = Account(
  id: 'restored',
  name: 'Restored wallet',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const inr = Currency(
  code: 'INR',
  name: 'Rupee',
  symbol: '₹',
  rate: 1,
  main: true,
);
Tx tx(String id, String account, int amount) => Tx(
  id: id,
  type: TxType.income,
  date: DateTime(2026, 10, 1).millisecondsSinceEpoch,
  accountId: account,
  amount: amount,
  createdAt: 1,
  updatedAt: 1,
);

/// A synthetic Orbit JSON backup holding only "Restored wallet" with 250.00.
String incomingJson() => jsonEncode({
  ...(jsonDecode(
    Backup.toJson(
      OrbitData(
        groups: const [group],
        accounts: const [restored],
        categories: const [],
        txs: [tx('r1', 'restored', 25000)],
        recurring: const [],
        currencies: const [inr],
      ),
      const Settings(),
    ),
  ) as Map<String, dynamic>),
  'version': 7,
});

void main() {
  late MoreTestHost host;
  late List<MethodCall> calls;
  Uint8List? nextDocument;
  setUp(() {
    host = MoreTestHost();
    calls = [];
    nextDocument = null;
  });

  Future<void> boot(WidgetTester t, {String route = 'backup'}) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(OrbitPlatform.channel, (
      call,
    ) async {
      calls.add(call);
      return switch (call.method) {
        'openDocument' => nextDocument == null ? null : {'name': 'synthetic', 'data': nextDocument},
        'createDocument' => true,
        'pickBackupFolder' => 'content://synthetic/tree',
        _ => null,
      };
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        OrbitPlatform.channel,
        null,
      ),
    );
    await host.boot(
      t,
      route: route,
      keyWrap: FakeKeyWrap(),
      folder: FakeFolder(),
      groups: const [group],
      accounts: const [current],
      txs: [tx('c1', 'current', 10000)],
      currencies: const [inr],
    );
    await host.settle(t);
  }

  /// Real file/crypto/DB work needs real async time between frames.
  /// Bounded frames: progress spinners never let pumpAndSettle finish.
  Future<void> frames(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> work(WidgetTester t, [int rounds = 20]) async {
    for (var i = 0; i < rounds; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    await frames(t);
  }

  /// Brings [text] into the current page's lazily built list, scrolling from the top.
  Future<void> see(WidgetTester t, String text) async {
    if (find.text(text).evaluate().isNotEmpty) return;
    final list = find.byType(Scrollable).last;
    await t.drag(list, const Offset(0, 5000));
    await frames(t);
    await t.scrollUntilVisible(find.text(text), 100, scrollable: list);
    await frames(t);
  }

  Future<void> tapText(WidgetTester t, String text) async {
    await see(t, text);
    final finder = find.text(text).last;
    await t.ensureVisible(finder);
    await frames(t);
    await t.tap(finder);
    await frames(t);
  }

  Future<List<String>> accountNames(WidgetTester t) async => [
    for (final a in (await t.runAsync(
      () => OrbitDao(host.db).snapshot(),
    ))!.accounts)
      a.name,
  ];

  testWidgets('backup hub groups functional rows and Back returns from automatic backup', (t) async {
    await boot(t);
    expect(find.text('Backup & restore'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Restore'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Export backup files to e-mail'), findsNothing);
    await tapText(t, 'Automatic backup settings');
    expect(find.text('Automatic backups are off'), findsOneWidget);
    await host.nav.key.currentState!.maybePop();
    await frames(t);
    await tapText(t, 'Recycle bin');
    expect(find.text('Destination: trash'), findsOneWidget);
  });

  testWidgets('the backup banner opens the Automatic page', (t) async {
    await boot(t, route: 'more');
    unawaited(host.nav.push<void>('backup', arguments: {'automatic': true}));
    await frames(t);
    expect(find.text('Automatic backups are off'), findsOneWidget);
    expect(find.text('Set a passphrase and turn on'), findsOneWidget);
  });

  testWidgets(
    'JSON backup and CSV export hand synthetic bytes to the platform',
    (t) async {
      await boot(t);
      await tapText(t, 'Back up Orbit');
      await work(t);
      expect(find.text('Backup saved.'), findsOneWidget);
      final saved = calls.singleWhere((c) => c.method == 'createDocument').arguments as Map;
      expect(saved['name'], startsWith('orbit-'));
      expect(saved['mimeType'], 'application/json');
      expect(
        Backup.fromJson(utf8.decode(saved['data'] as Uint8List)).accounts.single.name,
        'Current wallet',
      );
      await tapText(t, 'OK');
      await tapText(t, 'Export CSV');
      await work(t);
      expect(find.text('Exported.'), findsOneWidget);
      final csv = calls.lastWhere((c) => c.method == 'createDocument').arguments as Map;
      expect(csv['mimeType'], 'text/csv');
      expect(utf8.decode(csv['data'] as Uint8List), contains('Current wallet'));
    },
  );

  testWidgets(
    'restore reviews, replaces after confirmation, then Undo restores the previous data',
    (t) async {
      await boot(t);
      nextDocument = Uint8List.fromList(utf8.encode(incomingJson()));
      await tapText(t, 'Restore an Orbit backup');
      await work(t);
      expect(find.text('Review replacement'), findsOneWidget);
      expect(find.text('Orbit backup'), findsOneWidget);
      expect(find.text('Accounts: 1 → 1'), findsOneWidget);
      await see(t, 'Restored wallet');
      expect(find.text('Restored wallet'), findsOneWidget);
      expect(await accountNames(t), [
        'Current wallet',
      ]); // review changes nothing
      await tapText(t, 'Continue');
      expect(find.text('Replace all data?'), findsOneWidget);
      await tapText(t, 'Replace all data');
      await work(t, 40);
      expect(
        find.text(
          "Done. The reviewed data replaced Orbit's data. You can undo this from Backup.",
        ),
        findsOneWidget,
      );
      expect(await accountNames(t), ['Restored wallet']);
      await tapText(t, 'OK');
      await tapText(t, 'Undo the last restore or import');
      await work(t);
      expect(
        find.textContaining('Undo the last restore or import (data from'),
        findsOneWidget,
      );
      await tapText(t, 'Continue');
      await tapText(t, 'Replace all data');
      await work(t, 40);
      expect(await accountNames(t), ['Current wallet']);
    },
  );

  testWidgets(
    'cancelling a review changes nothing; a write during review marks it stale',
    (t) async {
      await boot(t);
      nextDocument = Uint8List.fromList(utf8.encode(incomingJson()));
      await tapText(t, 'Restore an Orbit backup');
      await work(t);
      await t.runAsync(
        () => host.store.saveGroup(
          const AccountGroup(
            id: 'g2',
            name: 'Late group',
            kind: GroupKind.cash,
            sortOrder: 1,
          ),
        ),
      );
      await work(t, 5);
      expect(
        find.text(
          'Data changed. Refresh and review the comparison before continuing.',
        ),
        findsOneWidget,
      );
      await tapText(t, 'Continue');
      expect(find.text('Replace all data?'), findsNothing);
      await tapText(t, 'Refresh');
      await work(t);
      expect(
        find.text(
          'Data changed. Refresh and review the comparison before continuing.',
        ),
        findsNothing,
      );
      await host.nav.key.currentState!.maybePop(); // Back cancels the review
      await t.pumpAndSettle();
      expect(find.text('Backup & restore'), findsOneWidget);
      expect(await accountNames(t), ['Current wallet']);
    },
  );

  testWidgets(
    'an encrypted backup asks for its passphrase and retries a wrong one',
    (t) async {
      await boot(t);
      nextDocument = await t.runAsync(() async {
        final salt = BackupCrypto.newSalt();
        final key = await BackupCrypto.deriveKey(
          'synthetic pass',
          salt,
          iterations: 1000,
        );
        return BackupCrypto.encrypt(incomingJson(), key, salt, 1000);
      });
      await tapText(t, 'Restore an Orbit backup');
      await work(t);
      expect(find.text('Encrypted backup'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'not the pass');
      await tapText(t, 'Open');
      await work(t);
      expect(find.text('Wrong passphrase. Try again.'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'synthetic pass');
      await t.pump();
      await tapText(t, 'Open');
      await work(t);
      expect(find.text('Review replacement'), findsOneWidget);
      await see(t, 'Restored wallet');
      expect(find.text('Restored wallet'), findsOneWidget);
    },
  );

  testWidgets('integrity check shows the report and returns', (t) async {
    await boot(t);
    await tapText(t, 'Check data integrity');
    await work(t);
    expect(find.text('Review replacement'), findsOneWidget);
    expect(find.textContaining('blocking finding'), findsOneWidget);
    await host.nav.key.currentState!.maybePop();
    await frames(t);
    expect(find.text('Check data integrity'), findsOneWidget);
  });

  testWidgets(
    'passphrase setup turns automatic backups on, folder saves a copy, then turn off',
    (t) async {
      await boot(t);
      await tapText(t, 'Automatic backup settings');
      await tapText(t, 'Set a passphrase and turn on');
      expect(find.text('Backup passphrase'), findsOneWidget);
      await t.enterText(find.byType(TextField).at(0), 'short');
      await t.enterText(find.byType(TextField).at(1), 'short');
      await t.pump();
      expect(
        t.widget<TextButton>(find.widgetWithText(TextButton, 'Turn on')).onPressed,
        isNull,
      );
      await t.enterText(find.byType(TextField).at(0), 'synthetic passphrase');
      await t.enterText(find.byType(TextField).at(1), 'synthetic passphrase');
      await t.pump();
      await tapText(t, 'Turn on');
      await work(t, 400); // one real PBKDF2 at the default iteration count
      expect(
        find.text(
          'Automatic backups are on and the first backup is saved. Choose a backup folder to keep a copy off this phone.',
        ),
        findsOneWidget,
      );
      await tapText(t, 'OK');
      expect(find.textContaining('Last backup: '), findsOneWidget);
      expect(find.textContaining('Automatic · '), findsOneWidget);
      await tapText(t, 'Backup folder');
      await work(t, 40);
      expect(
        find.text('Folder set, and a backup was saved to it.'),
        findsOneWidget,
      );
      await tapText(t, 'OK');
      expect(find.text('Synthetic folder'), findsOneWidget);
      await tapText(t, 'Turn off automatic backups');
      expect(find.text('Turn off automatic backups?'), findsOneWidget);
      await tapText(t, 'Turn off');
      await work(t, 5);
      expect(find.text('Automatic backups are off'), findsOneWidget);
    },
  );

  testWidgets(
    '360dp at 3x text with the backup banner: main page and review lay out',
    (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 3;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      host.backup.value = const AutoBackupStatus(
        configured: true,
        lastError: 'synthetic failure',
      );
      await boot(t);
      expect(t.takeException(), isNull);
      nextDocument = Uint8List.fromList(utf8.encode(incomingJson()));
      await tapText(t, 'Restore an Orbit backup');
      await work(t);
      expect(find.text('Review replacement'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
