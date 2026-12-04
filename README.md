# Orbit

Orbit is a local-first personal finance app for Android. Track accounts and
transactions, review budgets and goals, and back up your ledger to a folder
you control. Start with Sample mode to explore without entering real data.

![Account selection example with synthetic balances](mobile/test/goldens/design_system/scaffold_section_rows_light.png)

## Build from source

Install Flutter 3.47.9 with Dart 3.13.7, JDK 21, and the Android SDK for API 36.
Set up Flutter's Android toolchain with `flutter doctor`. Orbit runs on
Android 8 or later.

From the repository root:

```sh
cd mobile
flutter pub get --enforce-lockfile
flutter analyze --fatal-infos
flutter test --no-pub
flutter build apk --debug --no-pub -Porbit.isolatedAudit=true
```

Flutter bootstraps the Gradle wrapper version declared in
`mobile/android/gradle/wrapper/gradle-wrapper.properties`. A first build needs
access to the Flutter, Dart, and Android dependency repositories. Orbit's
checked-in Dart SDK dependency resolves from local relative paths.

The isolated debug app uses the package `app.orbit.audit` and the Android
debug key. Install this variant for testing alongside an existing Orbit
installation.

## Release builds

Create or choose a signing key you control. Keep the keystore and its
properties outside this checkout. In the properties file, set `storeFile`,
`storePassword`, `keyAlias`, and `keyPassword`. The keystore path can be
absolute or relative to the properties file.

```sh
cd mobile
ORBIT_SIGNING_PROPERTIES=/absolute/path/to/signing.properties flutter build apk --release --no-pub
```

A release build requires signing input. Builds signed with a different
certificate cannot update an installed copy of `app.orbit`. Before choosing
a different signing lineage, export your data and verify the backup.

Verify a shared APK against its published SHA-256 and certificate fingerprint
with `shasum -a 256` and Android SDK `apksigner verify --print-certs`.
Check the package name and version with `aapt dump badging`.

## Learn more

- [Privacy policy](PRIVACY.md)
- [Architecture](ARCHITECTURE.md)
- [Contributing](CONTRIBUTING.md)
- [Third-party notices](THIRD_PARTY_NOTICES.md)
- [Licence](LICENSE)
