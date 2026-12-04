# Doorbell SDK (vendored)

Orbit includes the runtime source of the Doorbell Dart SDK (`doorbell`) and its Flutter
plugin (`doorbell_flutter`), Apache License 2.0. See LICENSE and NOTICE. Upstream:
https://github.com/sujay-patni/doorbell-gateway

## Version

This snapshot was taken from Doorbell commit `7d27f6a50855816bbe205dfcfaab3d5576187428`
(SDK version 0.1.0-dev.1, `sdks/dart` tree `8b0e6531727d05366bc5728d1e8ddd2381d75bb5`). That
commit predates Doorbell's public history. The public repository starts at the Doorbell 0.1.0
commit `56bf6aaa04d24317cd7f8bfbe1928ba2f7f14a46`, which contains later SDK changes. This
snapshot is therefore **Doorbell 0.1.0 without its push-wake and push-target additions**.

| Path in Doorbell | Tree at `7d27f6a` (this snapshot's source) | Tree at public `56bf6aaa` | Same |
| --- | --- | --- | --- |
| `sdks/dart/doorbell/lib` | `9302d66980cf65eaf675fdfbe497650c388e846d` | `b88b584925a4b74fe81e963f06408c338a30c622` | no |
| `sdks/dart/doorbell_flutter/lib` | `ef0b95a3bab4e5ff18406b46f78c9cc631c7007b` | `c06cea665d8c3d2c43765105ce46fdf5c0de8c91` | no |
| `sdks/dart/doorbell_flutter/android` | `d63e8e3ca59aa91b3572f899baac33d605b1f23a` | `ca55db75567948daa63d7ec69eedaae7f3e96948` | no |
| `spec` (protocol, not vendored) | `ae6b80a829533f0df45984674aa3d8041ff7d455` | `ae6b80a829533f0df45984674aa3d8041ff7d455` | yes |

The snapshot's `doorbell_flutter/lib` tree equals the `7d27f6a` tree. Every vendored file
except the Dart core `pubspec.yaml` is byte-identical to `7d27f6a`.

## Differences from public Doorbell 0.1.0 (`56bf6aaa`)

Of this snapshot's 22 files, 14 are byte-identical to the public commit.

Files that differ (the public version adds the push features below):

- `doorbell/lib/doorbell.dart`: the public version also exports `push.dart`.
- `doorbell/lib/src/grants.dart`: in the public version, `signGrant` calls the shared helper below;
  its output is unchanged.
- `doorbell/lib/src/keys.dart`: the public version adds `signInstallJws`, an install-signed JWS helper
  used for grants and push-target updates.
- `doorbell/lib/src/tunnel.dart`: the public version lets an admitted wake label the first connection
  with reason `push`.
- `doorbell_flutter/lib/doorbell_flutter.dart`: the public version also exports the Android
  wake API.
- `doorbell_flutter/android/src/main/java/dev/doorbell/flutter/DoorbellPlugin.java`: the public version
  registers the `dev.doorbell/android/wake` event channel.
- `doorbell/pubspec.yaml`: this snapshot omits `resolution: workspace` so it builds outside the
  Doorbell workspace. Public metadata adds `repository` and `issue_tracker`.
- `doorbell_flutter/pubspec.yaml`: public metadata adds `repository` and `issue_tracker`.

Public runtime files not in this snapshot: `doorbell/lib/src/push.dart`,
`doorbell_flutter/lib/src/android_wake.dart`, `DoorbellWakeSignal.java`, `WakeInbox.java`
(push wake and push-target enrollment, which Orbit 0.6 does not use). Also not included: the
development CLI `doorbell/lib/dev_cli.dart`, tests, examples and package READMEs.

## Local modifications

Only the `resolution: workspace` removal noted above. The Flutter plugin keeps its relative
path to the sibling `doorbell` package.
