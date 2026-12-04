import 'dart:collection';

import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';

enum AgentAdmission { allowed, callLimit, mutatingLimit, capacity }

/// Pure per-authenticated-ID sliding-window admission; see RATE-LIMIT-CONTRACT.md.
/// Reuse one instance across reconnects. No authentication, scope grant or runtime wiring.
/// Synchronous calls are atomic in one isolate; this is not a cross-isolate limiter.
class AgentRateLimiter {
  AgentRateLimiter({int Function()? elapsedMilliseconds, this.maxConnections = 1024})
    : _readTime = elapsedMilliseconds ?? _stopwatchClock() {
    if (maxConnections < 1) throw ArgumentError.value(maxConnections, 'maxConnections');
  }

  static const callWindowMs = 60000, mutatingWindowMs = 3600000;
  final int maxConnections;
  final int Function() _readTime;
  final _states = <String, _Budget>{};
  int _lastTime = 0;
  int get trackedConnections => _states.length;

  static int Function() _stopwatchClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsedMilliseconds;
  }

  int _now() {
    final time = _readTime();
    if (time > _lastTime) _lastTime = time;
    return _lastTime;
  }

  /// Operation comes from a trusted dispatcher, not request arguments. Writes and Trash share quota.
  /// An hourly refusal still consumes a total-call slot; total/capacity refusals consume nothing.
  AgentAdmission tryAcquire(AgentCaller caller, {AgentScope operation = AgentScope.read}) {
    final id = caller.connectionId;
    if (id.trim().isEmpty) throw ArgumentError('Authenticated connection ID is required.');
    final now = _now();
    _prune(now);
    var state = _states[id];
    if (state == null) {
      if (_states.length >= maxConnections) return AgentAdmission.capacity;
      state = _Budget();
      _states[id] = state;
    }
    if (state.calls.length >= 60) return AgentAdmission.callLimit;
    state.calls.add(now);
    if (operation != AgentScope.read) {
      if (state.mutations.length >= 30) return AgentAdmission.mutatingLimit;
      state.mutations.add(now);
    }
    return AgentAdmission.allowed;
  }

  /// Write admission for a request whose total-call slot was already taken by [tryAcquire] (the endpoint
  /// admits every authenticated request as a read first). Takes one hourly write+Trash slot and returns its time,
  /// or null when over the budget or the ID is untracked (pruned or never admitted); a refusal consumes nothing.
  /// Give the slot back with [releaseWrite] when the write did not happen, so only real writes count.
  int? reserveWrite(AgentCaller caller) {
    final id = caller.connectionId;
    if (id.trim().isEmpty) throw ArgumentError('Authenticated connection ID is required.');
    _prune(_now());
    final state = _states[id];
    if (state == null || state.mutations.length >= 30) return null;
    state.mutations.add(_lastTime);
    return _lastTime;
  }

  /// Returns a slot from [reserveWrite]. Slots with one time are interchangeable, so removing the first equal
  /// one restores the exact budget.
  void releaseWrite(AgentCaller caller, int slot) => _states[caller.connectionId]?.mutations.remove(slot);

  /// Removes idle states only after BOTH windows expire; no active budget is evicted.
  int pruneIdle() {
    final before = _states.length;
    _prune(_now());
    return before - _states.length;
  }

  void _prune(int now) {
    _states.removeWhere((_, state) {
      while (state.calls.isNotEmpty && state.calls.first <= now - callWindowMs) {
        state.calls.removeFirst();
      }
      while (state.mutations.isNotEmpty && state.mutations.first <= now - mutatingWindowMs) {
        state.mutations.removeFirst();
      }
      return state.calls.isEmpty && state.mutations.isEmpty;
    });
  }
}

class _Budget {
  final calls = ListQueue<int>(), mutations = ListQueue<int>();
}
