import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/backup_crypto.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/domain/csv_export.dart';
import 'package:orbit/features/backup/presentation/restore_review.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

enum _Page { main, auto }

/// A read backup before review.
typedef PendingImport = ({
  OrbitData data,
  List<String> warnings,
  List<Finding> findings,
  List<RestoreModuleSnapshot> modules,
});

/// Every replacement, including restore and undo, goes through the
/// review flow and the runtime's restore gateway; nothing here writes the ledger directly.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, this.openAutomatic = false});
  final bool openAutomatic;
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  late _Page page = widget.openAutomatic ? _Page.auto : _Page.main;
  RestoreReviewController? _review;
  StreamSubscription<AutoBackupStatus>? _statusSub;
  StreamSubscription<int>? _revisionSub;
  AutoBackupStatus? _status;
  String? message, busy;
  bool passphraseSetup = false, confirmOff = false, wrongPassphrase = false;
  Future<void> Function(String passphrase)? askPassphrase;

  /// The pre-import copy being restored by "Undo the last import"; removed once that restore succeeds.
  File? undoTarget;

  LedgerStore get _store => LedgerScope.read(context);
  AutoBackup get backups => _store.runtime.backups;
  RestoreReviewController get review => _review!;
  AutoBackupStatus get status => _status ?? backups.status;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_review != null) return;
    final runtime = _store.runtime;
    _review = RestoreReviewController(runtime.gateway)..addListener(_reviewChanged);
    _statusSub = runtime.backups.statusChanges.listen((s) {
      if (mounted) setState(() => _status = s);
    });
    // Any committed write while a preview is open marks it stale; commit re-checks regardless.
    _revisionSub = runtime.boundary.revisions.listen(
      (_) => _review?.markStale(),
    );
  }

  @override
  void dispose() {
    unawaited(_statusSub?.cancel());
    unawaited(_revisionSub?.cancel());
    _review?.removeListener(_reviewChanged);
    _review?.dispose();
    super.dispose();
  }

  void _reviewChanged() {
    final state = review.value;
    if (state is ReviewComplete) {
      try {
        undoTarget?.deleteSync();
      } catch (_) {}
      undoTarget = null;
      review.cancel();
      setState(
        () => message = "Done. The reviewed data replaced Orbit's data. You can undo this from Backup.",
      );
    } else if (state is ReviewIdle) {
      undoTarget = null;
      setState(() {});
    } else {
      setState(() {});
    }
  }

  String _errorText(Object e) => switch (e) {
    final StateError e => e.message,
    final ArgumentError e => '${e.message ?? 'ArgumentError'}',
    final FormatException e => e.message,
    final PlatformException e => e.message ?? e.code,
    final FileSystemException e => e.message,
    _ => '$e',
  };

  Future<void> run(
    String label,
    Future<void> Function() block, {
    String? working,
  }) async {
    setState(() => busy = working);
    try {
      await block();
    } catch (e) {
      if (mounted) setState(() => message = '$label failed: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  RestoreCandidate candidate(PendingImport p, String label, bool comparable) => RestoreCandidate(
    label,
    RestoreSnapshot(
      p.data.copyWith(settings: null),
      p.data.settings ?? _store.runtime.settings.value,
      0,
      modules: p.modules,
      findings: p.findings,
    ),
    comparable,
    warnings: p.warnings,
  );

  void startReview(PendingImport p, String label, bool comparable) =>
      review.load(() async => candidate(p, label, comparable));

  Future<PendingImport> readOrbitBytes(
    List<int> bytes,
    String? passphrase,
  ) async {
    final backup = await backups.readForRestore(
      bytes,
      passphrase: passphrase,
    );
    return (
      data: backup.data,
      warnings: backup.warnings,
      findings: backup.findings,
      modules: [
        for (final e in backup.modules.entries) PortableModules.fromBackup(e.key, e.value),
      ],
    );
  }

  /// Reads a backup, asking for its passphrase if this phone can't open it on its own.
  Future<void> readBackup(
    String label,
    Future<PendingImport> Function(String? passphrase) read,
  ) => run('Reading the backup', working: 'Reading the backup…', () async {
    // A wrong passphrase asks again rather than making the user pick the file again.
    void ask() => setState(
      () => askPassphrase = (p) async {
        try {
          startReview(await read(p), label, true);
          wrongPassphrase = false;
        } on WrongPassphrase {
          wrongPassphrase = true;
          ask();
        }
      },
    );
    try {
      startReview(await read(null), label, true);
    } on NeedsPassphrase {
      ask();
    }
  });

  String get today => LocalDate.today().toString();

  Future<void> pickOrbit() async {
    final OrbitDocument? doc;
    try {
      doc = await OrbitPlatform.openDocument(
        mimeTypes: const [
          'application/json',
          'application/octet-stream',
          '*/*',
        ],
      );
    } catch (e) {
      setState(() => message = 'Reading the backup failed: ${_errorText(e)}');
      return;
    }
    if (doc != null) {
      await readBackup('Orbit backup', (p) => readOrbitBytes(doc!.bytes, p));
    }
  }

  Future<void> exportBackup() => run('Backup', () async {
    final runtime = _store.runtime;
    final json = await runtime.boundary.read(
      () async => Backup.toJson(
        Backup.portableData(await OrbitDao(runtime.db).snapshot()),
        await runtime.settingsStore.load(),
        modules: await PortableModules.backupRows(runtime.portableModules),
      ),
    );
    final saved = await OrbitPlatform.createDocument(
      'orbit-$today.json',
      Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
    );
    if (saved && mounted) setState(() => message = 'Backup saved.');
  });

  Future<void> exportCsv() => run('Export', () async {
    final s = _store.state;
    final saved = await OrbitPlatform.createDocument(
      'orbit-$today.csv',
      Uint8List.fromList(
        utf8.encode(transactionsCsv(s.txs, s.accounts, s.categories)),
      ),
      mimeType: 'text/csv',
    );
    if (saved && mounted) setState(() => message = 'Exported.');
  });

  Future<void> pickFolder() async {
    final String? tree;
    try {
      tree = await OrbitPlatform.pickBackupFolder();
    } catch (e) {
      setState(() => message = 'Choosing the folder failed: ${_errorText(e)}');
      return;
    }
    if (tree == null) return;
    await run('Choosing the folder', working: 'Backing up…', () async {
      await backups.setFolder(tree);
      if (backups.status.configured) {
        await backups.runNow();
        message = backups.status.lastError ?? 'Folder set, and a backup was saved to it.';
      }
    });
  }

  List<File> localBackups() {
    try {
      return backups.localBackups();
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    if (review.value is! ReviewIdle) {
      final privacy = AmountPrivacy.of(context);
      return RestoreReviewScreen(
        controller: review,
        amountLabel: (minor, code) => privacy.show(money(minor, code)),
      );
    }
    final store = LedgerScope.of(context);
    final nav = OrbitShell.of(context).nav;
    final files = localBackups();
    final preImport = files.where((f) => f.uri.pathSegments.last.startsWith(AutoBackup.preImport)).firstOrNull;
    final automatic = page == _Page.auto;
    void back() => setState(() => page = _Page.main);
    Widget row(String label, VoidCallback onTap, {String? value}) => OrbitListRow(
      headline: label,
      trailing: value == null ? null : Text(value),
      chevron: true,
      onTap: onTap,
    );
    Widget backupFile(File file) => row(
      backupLabel(file),
      () => unawaited(
        readBackup(backupLabel(file), (passphrase) async => readOrbitBytes(await file.readAsBytes(), passphrase)),
      ),
      value: '${(file.lengthSync() / 1024).toStringAsFixed(0)} KB',
    );
    final rows = automatic
        ? [
            OrbitSection(
              children: [
                _StatusBlock(status),
                if (status.configured) ...[
                  row(
                    'Back up now',
                    () => unawaited(
                      run('Backup', working: 'Backing up…', () async {
                        await backups.runNow();
                        message = backups.status.lastError ?? 'Backup saved and checked.';
                      }),
                    ),
                  ),
                  row('Backup folder', pickFolder, value: status.folderName ?? 'Not chosen'),
                  if (status.folderName != null)
                    row(
                      'Stop using the folder',
                      () => unawaited(
                        run('Stop using the folder', () => backups.setFolder(null)),
                      ),
                    ),
                  row('Change passphrase', () => setState(() => passphraseSetup = true)),
                  row('Turn off automatic backups', () => setState(() => confirmOff = true)),
                ] else
                  row('Set a passphrase and turn on', () => setState(() => passphraseSetup = true)),
              ],
            ),
            if (files.isNotEmpty)
              OrbitSection(title: 'Saved on this phone', children: [for (final file in files) backupFile(file)]),
          ]
        : [
            OrbitSection(
              title: 'Automatic backup',
              children: [
                row(
                  'Automatic backup settings',
                  () => setState(() => page = _Page.auto),
                  value: status.configured ? 'On' : 'Off',
                ),
              ],
            ),
            OrbitSection(
              title: 'Restore',
              children: [
                row('Restore an Orbit backup', pickOrbit, value: '.json / .orbk'),
                for (final file in files) backupFile(file),
              ],
            ),
            OrbitSection(
              title: 'Export',
              children: [
                row('Back up Orbit', exportBackup, value: 'JSON'),
                row('Export CSV', exportCsv),
              ],
            ),
            OrbitSection(
              title: 'Data',
              children: [
                row(
                  'Recycle bin',
                  () => unawaited(nav.push<void>('trash')),
                  value: store.trash.isEmpty ? 'Empty' : '${store.trash.length}',
                ),
                if (preImport != null)
                  row('Undo the last restore or import', () {
                    final file = backups.latestPreImport();
                    if (file == null) return;
                    undoTarget = file;
                    unawaited(
                      readBackup(
                        'Undo the last restore or import (data from ${_afterDot(backupLabel(file))})',
                        (passphrase) async => readOrbitBytes(await file.readAsBytes(), passphrase),
                      ),
                    );
                  }),
                row('Check data integrity', review.inspectCurrent),
              ],
            ),
          ];
    final content = Column(
      children: [
        OrbitHeader(
          title: automatic ? 'Automatic backup' : 'Backup & restore',
          leading: OrbitLeading.back,
          onLeading: automatic ? back : null,
          actions: [
            OrbitHeaderAction(
              icon: Icons.help_outline,
              label: 'Backup help',
              onPressed: () => unawaited(nav.push<void>('help/backup-auto')),
            ),
          ],
        ),
        Expanded(
          child: ListView(
            key: PageStorageKey('backup-${page.name}'),
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: rows,
          ),
        ),
      ],
    );
    final dialog = _dialog();
    return PageFrame(
      route: 'backup',
      onBack: page == _Page.main ? null : back,
      child: dialog == null
          ? content
          : Stack(
              children: [
                content,
                Positioned.fill(
                  child: ModalBarrier(
                    color: Colors.black54,
                    dismissible: busy == null,
                    onDismiss: _dismissTop,
                  ),
                ),
                Center(child: SingleChildScrollView(child: dialog)),
              ],
            ),
    );
  }

  /// Draw these in declaration order so the last item is on top.
  void _dismissTop() => setState(() {
    if (message != null) {
      message = null;
    } else if (busy != null) {
      // Progress cannot be dismissed.
    } else if (askPassphrase != null) {
      askPassphrase = null;
      wrongPassphrase = false;
    } else if (passphraseSetup) {
      passphraseSetup = false;
    } else {
      confirmOff = false;
    }
  });

  Widget? _dialog() {
    if (message != null) {
      return AlertDialog(
        content: Text(message!),
        actions: [
          TextButton(
            onPressed: () => setState(() => message = null),
            child: const Text('OK'),
          ),
        ],
      );
    }
    if (busy != null) {
      return AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 16),
            Flexible(child: Text(busy!)),
          ],
        ),
      );
    }
    if (askPassphrase case final onEntered?) {
      return PassphraseEntryDialog(
        wrong: wrongPassphrase,
        onDismiss: () => setState(() {
          askPassphrase = null;
          wrongPassphrase = false;
        }),
        onEnter: (pass) {
          setState(() => askPassphrase = null);
          run(
            'Reading the backup',
            working: 'Decrypting…',
            () => onEntered(pass),
          );
        },
      );
    }
    if (passphraseSetup) {
      return PassphraseSetupDialog(
        changing: status.configured,
        onDismiss: () => setState(() => passphraseSetup = false),
        onSet: (pass) {
          final changing = status.configured;
          setState(() => passphraseSetup = false);
          run('Setting the passphrase', working: 'Encrypting and backing up…', () async {
            await backups.setPassphrase(pass);
            await backups.runNow();
            message = changing
                ? 'Passphrase changed and a new backup saved. Older backups still open only with the passphrase they were made with.'
                : 'Automatic backups are on and the first backup is saved.${backups.status.folderName == null ? ' Choose a backup folder to keep a copy off this phone.' : ''}';
          });
        },
      );
    }
    if (confirmOff) {
      return AlertDialog(
        title: const Text('Turn off automatic backups?'),
        content: const Text(
          'Backups already saved stay where they are. You can turn this on again with a new passphrase.',
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() => confirmOff = false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              setState(() => confirmOff = false);
              unawaited(backups.turnOff());
            },
            child: Text('Turn off', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ],
      );
    }
    return null;
  }
}

String _afterDot(String s) => s.contains('· ') ? s.substring(s.indexOf('· ') + 2) : s;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
String _two(int v) => v.toString().padLeft(2, '0');

/// "Automatic · 29 Oct 2026, 18:05:12" from a backup file name; seconds tell apart backups made in
/// the same minute. Newer pre-import names add a unique suffix after the stamp.
String backupLabel(File f) {
  final name = f.uri.pathSegments.last;
  final kind = name.startsWith(AutoBackup.preImport) ? 'Before import' : 'Automatic';
  var stamp = name;
  if (stamp.startsWith(AutoBackup.preImport)) {
    stamp = stamp.substring(AutoBackup.preImport.length);
  }
  if (stamp.startsWith(AutoBackup.auto)) {
    stamp = stamp.substring(AutoBackup.auto.length);
  }
  stamp = stamp.split('.').first;
  if (stamp.length > 15) stamp = stamp.substring(0, 15);
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$').firstMatch(stamp);
  String time = stamp;
  if (m != null) {
    final month = int.parse(m[2]!), day = int.parse(m[3]!), hour = int.parse(m[4]!);
    final minute = int.parse(m[5]!), second = int.parse(m[6]!);
    if (month >= 1 && month <= 12 && day >= 1 && day <= 31 && hour < 24 && minute < 60 && second < 60) {
      time = '$day ${_months[month - 1]} ${m[1]}, ${m[4]}:${m[5]}:${m[6]}';
    }
  }
  return '$kind · $time';
}

String _lastBackup(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day} ${_months[d.month - 1]} ${d.year}, ${_two(d.hour)}:${_two(d.minute)}';
}

class _StatusBlock extends StatelessWidget {
  const _StatusBlock(this.st);
  final AutoBackupStatus st;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          st.running
              ? 'Backing up…'
              : st.configured
              ? (st.lastSuccessAt == null
                    ? 'No automatic backup yet'
                    : 'Last backup: ${_lastBackup(st.lastSuccessAt!)}')
              : 'Automatic backups are off',
          style: const TextStyle(fontSize: 14, height: 19 / 14),
        ),
        if (st.lastError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              st.lastError!,
              style: TextStyle(
                fontSize: 12,
                height: 17 / 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    ),
  );
}

class PassphraseSetupDialog extends StatefulWidget {
  const PassphraseSetupDialog({
    super.key,
    required this.changing,
    required this.onDismiss,
    required this.onSet,
  });
  final bool changing;
  final VoidCallback onDismiss;
  final ValueChanged<String> onSet;
  @override
  State<PassphraseSetupDialog> createState() => _PassphraseSetupDialogState();
}

class _PassphraseSetupDialogState extends State<PassphraseSetupDialog> {
  String first = '', second = '';
  @override
  Widget build(BuildContext context) {
    final tooShort = first.length < BackupCrypto.minPassphrase;
    final mismatch = second.isNotEmpty && second != first;
    return AlertDialog(
      title: Text(
        widget.changing ? 'Change backup passphrase' : 'Backup passphrase',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "Backups are encrypted with this passphrase. Write it down somewhere safe: without it, the backups can't be "
            "restored, and Orbit can't recover it."
            '${widget.changing ? '\n\nBackups made before the change still need the old passphrase.' : ''}',
            style: const TextStyle(fontSize: 13, height: 18 / 13),
          ),
          const SizedBox(height: 12),
          TextField(
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            decoration: const InputDecoration(
              labelText: 'Passphrase',
              helperText: 'At least ${BackupCrypto.minPassphrase} characters',
            ),
            onChanged: (v) => setState(() => first = v),
          ),
          TextField(
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              labelText: 'Repeat passphrase',
              errorText: mismatch ? "The passphrases don't match" : null,
            ),
            onChanged: (v) => setState(() => second = v),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: widget.onDismiss, child: const Text('Cancel')),
        TextButton(
          onPressed: !tooShort && second == first ? () => widget.onSet(first) : null,
          child: Text(widget.changing ? 'Change' : 'Turn on'),
        ),
      ],
    );
  }
}

class PassphraseEntryDialog extends StatefulWidget {
  const PassphraseEntryDialog({
    super.key,
    required this.wrong,
    required this.onDismiss,
    required this.onEnter,
  });
  final bool wrong;
  final VoidCallback onDismiss;
  final ValueChanged<String> onEnter;
  @override
  State<PassphraseEntryDialog> createState() => _PassphraseEntryDialogState();
}

class _PassphraseEntryDialogState extends State<PassphraseEntryDialog> {
  String text = '';
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Encrypted backup'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Enter the passphrase this backup was made with.',
          style: TextStyle(fontSize: 13, height: 18 / 13),
        ),
        const SizedBox(height: 12),
        TextField(
          obscureText: true,
          keyboardType: TextInputType.visiblePassword,
          decoration: InputDecoration(
            labelText: 'Passphrase',
            errorText: widget.wrong ? 'Wrong passphrase. Try again.' : null,
          ),
          onChanged: (v) => setState(() => text = v),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: widget.onDismiss, child: const Text('Cancel')),
      TextButton(
        onPressed: text.isEmpty ? null : () => widget.onEnter(text),
        child: const Text('Open'),
      ),
    ],
  );
}
