# Third-party notices

Files in this repository that come from other projects, with their licences.

## Roboto (test font)

- Files: `mobile/test/goldens/fonts/Roboto-Regular.ttf`, `Roboto-Medium.ttf`, `Roboto-Bold.ttf`
- Source: the Roboto font distributed with the Flutter SDK 3.47.9 (`bin/cache/artifacts/material_fonts`),
  originally by Google (Christian Robertson).
- Licence: Apache License 2.0. The full text is in `mobile/test/goldens/fonts/Roboto_LICENSE.txt`.
- Use: renders the image goldens on CI Linux only. It is not bundled in the app.

## Doorbell Dart and Android SDK

- Files: `mobile/third_party/doorbell/` contains the Dart core and Flutter
  Android plugin.
- Source: reviewed Doorbell revision
  `7d27f6a50855816bbe205dfcfaab3d5576187428`.
- Licence: Apache License 2.0. The SDK's LICENSE, NOTICE and source provenance
  are retained alongside the two packages.
