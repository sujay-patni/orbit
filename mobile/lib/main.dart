import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/app/orbit_app.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/app/sample_startup.dart';
import 'package:orbit/core/database/open_database.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/platform/orbit_licences.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/security_host.dart';

/// Startup (main activity startup): secure window first (native), edge-to-edge, open orbit.db
/// where Room left it, start restore recovery, then the app behind the lock and recovery gates.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerOrbitLicences();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(orbitSystemBars);
  final OrbitRuntime runtime;
  final SampleLauncher launcher;
  try {
    final files = Directory(await OrbitPlatform.filesDir());
    launcher = await createSampleLauncher(files);
    final sample = await launcher.resolve();
    final db = await openOrbitDatabase(databaseFile: sample == null ? null : launcher.sampleDatabase);
    try {
      await openChecked(db);
      final settings = sample == null ? null : SharedPrefsFile(SampleLauncher.settingsName);
      if (sample != null) {
        await seedSample(
          db,
          sample,
          initializeSettings: (s) => OrbitPlatform.initializeSampleSettings(s.digitGrouping, s.modules),
        );
      }
      runtime = await OrbitRuntime.create(
        db,
        sample == null ? files : launcher.sampleFiles,
        sampleMode: sample != null,
        settingsFile: settings,
        captureBridge: sample == null ? platformCaptureBridge() : null,
      );
    } catch (_) {
      await db.close();
      rethrow;
    }
  } on UnsupportedDatabase catch (e) {
    runApp(_Fatal(message: e.message));
    return;
  } catch (_) {
    runApp(const _Fatal(message: 'Close and reopen Orbit to try again.'));
    return;
  }
  unawaited(runtime.start());
  runApp(
    OrbitApp(
      runtime: runtime,
      securityPreferences: SecurityPreferences(
        runtime.sampleMode ? MemoryKeyValueStore() : SharedPrefsFile(SecurityPreferences.fileName),
      ),
      sampleLauncher: launcher,
      privacy: AndroidWindowPrivacy(),
      authenticator: SystemAuthenticator(),
      offerSetup: true,
    ),
  );
}

/// Shown when orbit.db is not the layout this build can open; nothing was changed.
class _Fatal extends StatelessWidget {
  const _Fatal({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: orbitTheme(),
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Orbit could not open its data.\n\n$message',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Palette.textDim),
          ),
        ),
      ),
    ),
  );
}
