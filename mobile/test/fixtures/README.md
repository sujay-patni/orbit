# Test fixtures

- `legacy-schema-v13.sql` contains schema DDL and fixed schema identity
  metadata for in-place upgrade tests. Individual tests generate their own
  ledger rows.
- `route-examples.json` contains synthetic arguments for route matching and
  contextual Help tests.
- `../golden/restore_preview.json` contains synthetic current and replacement
  backup bodies and their expected preview results. Warning labels are
  neutral. The cases cover reordered records, invalid data, overflow and
  unmatchable identities.
