import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

void registerOrbitLicences() {
  LicenseRegistry.addLicense(() async* {
    final apache = await rootBundle.loadString('third_party/doorbell/LICENSE');
    yield LicenseEntryWithLineBreaks(const ['Orbit'], apache);
    final notice = await rootBundle.loadString('third_party/doorbell/NOTICE');
    yield LicenseEntryWithLineBreaks(const ['Doorbell'], '$notice\n\n$apache');
  });
}
