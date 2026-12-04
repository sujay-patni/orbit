/// What a connection may do (F11 PLAN, "How you would use it").
enum AgentScope { read, write, trash }

/// Thrown by a tool when Orbit refuses the call. The message is plain language and goes back to the agent as
/// a tool error (`isError: true`) so it can correct itself; nothing else about the failure leaves the phone.
class AgentRefusal implements Exception {
  const AgentRefusal(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The authenticated connection making a request. Built by the key check, never from request content.
class AgentCaller {
  const AgentCaller({
    required this.connectionId,
    required this.name,
    required this.scopes,
    this.hiddenAccountIds = const {},
    this.allowedAccountIds,
    this.hideNotes = false,
  });
  final String connectionId;
  final String name;
  final Set<AgentScope> scopes;
  final Set<String> hiddenAccountIds;

  /// Gateway approvals cover only explicitly selected accounts. USB callers use their existing exclusions.
  final Set<String>? allowedAccountIds;

  /// Notes and descriptions are returned empty.
  final bool hideNotes;

  bool may(AgentScope s) => scopes.contains(s);
}
