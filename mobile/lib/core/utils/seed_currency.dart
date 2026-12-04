/// The currency a fresh database is seeded with (`OrbitDatabase` onCreate, owner option A, 14 Nov 2026),
/// so Add account works before first-run setup. Setup replaces it with the person's currency while the
/// ledger is empty. Used only as the fallback when no main currency exists, which setup prevents.
abstract final class SeedCurrency {
  static const code = 'INR';
}
