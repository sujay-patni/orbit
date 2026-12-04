/// Compare equal-length strings without regard to case.
bool equalsIgnoreCase(String a, String b) => a.length == b.length && a.toLowerCase() == b.toLowerCase();

final _decimalInteger = RegExp(r'^[+-]?[0-9]+$');

/// Parse signed decimal digits and return null for invalid input or overflow.
/// Only ASCII digits are accepted.
int? parseIntOrNull(String s) => _decimalInteger.hasMatch(s) ? int.tryParse(s) : null;

/// Parse a signed 32-bit integer with the same syntax as [parseIntOrNull].
int? parseInt32OrNull(String s) {
  final v = parseIntOrNull(s);
  return v != null && v >= -0x80000000 && v <= 0x7fffffff ? v : null;
}

/// Whether trimming whitespace leaves an empty string.
bool isBlank(String s) => s.trim().isEmpty;
