# Orbit mobile architecture

Orbit stores its ledger locally. The Flutter app is in `mobile/`, with the Android
host and platform services in `mobile/android/`.

| Path under `mobile/lib/` | Responsibility |
| --- | --- |
| `main.dart`, `app/` | Startup, runtime wiring, app shell, and route registration |
| `core/` | Drift database, preferences, platform adapters, routing, theme, design system, and utilities |
| `shared/ledger/` | Ledger models and calculations, mutation boundary, and the scope used by screens |
| `features/<feature>/domain/` | Pure Dart rules, types, and calculations |
| `features/<feature>/data/` | Repositories, persistence, platform clients, and codecs |
| `features/<feature>/presentation/` | Screens, widgets, routes, and screen controllers |

Each feature has a public Dart library at `features/<feature>/<feature>.dart`.
Expose the symbols other features need there and use `package:orbit/…` imports for
application code. A feature's domain layer can depend on its own domain, shared
ledger domain, and core utilities. Its data layer can use core, shared, and its
own data and domain layers. Presentation can use all layers of its own feature.

Core is independent of features and shared. Shared builds on core. The app
composition root wires feature and shared libraries together. The architecture
tests enforce these boundaries and track existing exceptions so they can be
removed as the owning features are revised.

## State and writes

`main.dart` opens the database and constructs `OrbitRuntime`. The runtime
coordinates settings, backup storage, and startup recovery. Once recovery is
ready, the shell starts `LedgerStore`. The store reads ledger snapshots through
`OrbitDao` and publishes its read model through `LedgerScope`. Use
`LedgerScope.of(context)` to observe changes and `LedgerScope.read(context)`
for event handlers.

Screen controllers use `ChangeNotifier` or `ValueNotifier` with a listenable
builder. Use `setState` for ephemeral widget state. Put durable reads and writes in
stores or repositories and business rules in the domain layer. Ledger mutations
go through the shared write boundary so saves and restore operations remain atomic.

## Money, schema, and backups

Store money as integer minor units. Orbit 0.6 uses two decimal places per currency.
Use `ExactDecimal` for decimal quantities and rates, and compare money as
integers or exact decimals. Keep persisted IDs and backup keys stable.

Coordinate schema versions and backup module changes with R1. Change Drift
definitions at their source and regenerate `orbit_database.g.dart` with
`dart run build_runner build --delete-conflicting-outputs`. Cover migration,
restore, and financial calculations with synthetic tests. Use the approved audit
package for device checks.

## Adding a feature

Place rules, persistence, and UI in the feature's corresponding layers. Add
feature routes to its presentation registry and wire the registry into the app
route table. Put tests under the corresponding path in `mobile/test/` and keep
shared fixtures under `test/support/` or `test/golden/`.
