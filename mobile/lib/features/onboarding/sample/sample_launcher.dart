import 'dart:convert';
import 'dart:io';

import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/onboarding/domain/setup_presets.dart';

const sampleUnavailable = 'Not available with sample data';

class SampleProfile {
  const SampleProfile({
    required this.currency,
    required this.grouping,
    required this.today,
    this.investments = false,
  });

  final CurrencyChoice currency;
  final String grouping;
  final LocalDate today;
  final bool investments;

  String encode() => jsonEncode({
    'currency': currency.code,
    'grouping': grouping,
    'day': today.toString(),
    'investments': investments,
  });

  static SampleProfile decode(String value) {
    final fields = jsonDecode(value);
    if (fields case {
      'currency': final String code,
      'grouping': final String grouping,
      'day': final String day,
      'investments': final bool investments,
    }) {
      final currency = currencyChoice(code);
      if (currency != null && Settings.groupingChoices.contains(grouping)) {
        final today = LocalDate.parse(day);
        if (today.toString() == day) {
          return SampleProfile(currency: currency, grouping: grouping, today: today, investments: investments);
        }
      }
    }
    throw const FormatException('Could not read the sample dataset settings.');
  }
}

/// Resolves the launch marker before either dataset opens. Android persists writes synchronously.
/// Cleanup only runs at startup, when a prior sample connection is closed.
class SampleLauncher {
  const SampleLauncher({
    required this.sampleDatabase,
    required this.sampleFiles,
    required this.readMarker,
    required this.writeMarker,
    required this.clearSampleSettings,
    required this.resumeRealSetup,
  });

  static const databaseName = 'orbit_sample.db';
  static const settingsName = 'orbit_settings_sample';
  static const _discard = 'discard';

  final File sampleDatabase;
  final Directory sampleFiles;
  final Future<String?> Function() readMarker;
  final Future<void> Function(String? value) writeMarker;
  final Future<void> Function() clearSampleSettings;
  final Future<void> Function() resumeRealSetup;

  Future<SampleProfile?> resolve() async {
    final marker = await readMarker();
    if (marker != null && marker != _discard) return SampleProfile.decode(marker);
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final file = File('${sampleDatabase.path}$suffix');
      if (await file.exists()) await file.delete();
    }
    if (await sampleFiles.exists()) await sampleFiles.delete(recursive: true);
    await clearSampleSettings();
    if (marker == _discard) {
      await resumeRealSetup();
      await writeMarker(null);
    }
    return null;
  }

  Future<void> enter(SampleProfile profile) => writeMarker(profile.encode());
  Future<void> leave() => writeMarker(_discard);
}
