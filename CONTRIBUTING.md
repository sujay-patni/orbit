# Contributing to Orbit

Use synthetic data in issue reports, screenshots, tests and example backups.
Describe the action you took, its expected result and the behavior you saw.
Include the app version, Android version and relevant checks.

Use Flutter 3.47.9 and Dart 3.13.7. From `mobile/` run:

```sh
find lib test -type f -name '*.dart' ! -name '*.g.dart' -print0 |
  xargs -0 dart format --output=none --set-exit-if-changed
dart run build_runner build
flutter analyze --no-pub --fatal-infos
flutter test --no-pub
```

Commit generated Drift sources when the schema changes. The image goldens run
on Linux with the bundled test font. Follow the
[build instructions](README.md) for an isolated audit APK.
