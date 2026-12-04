/// A rule violation whose [message] is shown to the user.
class RuleViolation implements Exception {
  RuleViolation(this.message);
  final String message;
  @override
  String toString() => message;
}

void require(bool condition, String message) {
  if (!condition) throw RuleViolation(message);
}
