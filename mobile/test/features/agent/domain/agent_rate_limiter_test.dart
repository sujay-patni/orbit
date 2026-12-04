import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';

AgentCaller caller(String id, {String name = 'Synthetic'}) =>
    AgentCaller(connectionId: id, name: name, scopes: {AgentScope.read, AgentScope.write, AgentScope.trash});

void main() {
  late int now;
  late AgentRateLimiter limiter;
  setUp(() {
    now = 0;
    limiter = AgentRateLimiter(elapsedMilliseconds: () => now);
  });
  AgentAdmission call({String id = 'a', AgentScope operation = AgentScope.read}) =>
      limiter.tryAcquire(caller(id), operation: operation);

  test('60/61 total and exact minute boundary; rejection does not extend window', () {
    for (var i = 0; i < 60; i++) {
      expect(call(), AgentAdmission.allowed);
    }
    now = 59999;
    expect(call(), AgentAdmission.callLimit);
    now = 60000;
    expect(call(), AgentAdmission.allowed);
  });

  test('30/31 writes+Trash share hour and both count toward total', () {
    for (var i = 0; i < 30; i++) {
      expect(call(operation: i.isEven ? AgentScope.write : AgentScope.trash), AgentAdmission.allowed);
    }
    expect(call(operation: AgentScope.write), AgentAdmission.mutatingLimit);
    for (var i = 0; i < 29; i++) {
      expect(call(), AgentAdmission.allowed);
    }
    expect(call(), AgentAdmission.callLimit);
    now = 3599999;
    expect(call(operation: AgentScope.trash), AgentAdmission.mutatingLimit);
    now = 3600000;
    expect(call(operation: AgentScope.write), AgentAdmission.allowed);
  });

  test('sliding expiry removes each event only at its own edge', () {
    for (var i = 0; i < 30; i++) {
      expect(call(), AgentAdmission.allowed);
    }
    now = 1000;
    for (var i = 0; i < 30; i++) {
      expect(call(), AgentAdmission.allowed);
    }
    now = 60000;
    for (var i = 0; i < 30; i++) {
      expect(call(), AgentAdmission.allowed);
    }
    expect(call(), AgentAdmission.callLimit);
    now = 61000;
    expect(call(), AgentAdmission.allowed);
  });

  test('stable IDs survive new objects/renames; different IDs independent', () {
    for (var i = 0; i < 60; i++) {
      call();
    }
    expect(limiter.tryAcquire(caller('a', name: 'Renamed')), AgentAdmission.callLimit);
    expect(call(id: 'b'), AgentAdmission.allowed);
  });

  test('concurrent scheduled callers admit exactly one shared total budget', () async {
    final results = await Future.wait(List.generate(100, (_) => Future(call)));
    expect(results.where((r) => r == AgentAdmission.allowed), hasLength(60));
    expect(results.where((r) => r == AgentAdmission.callLimit), hasLength(40));
  });

  test('concurrent mutating admissions share both budgets atomically', () async {
    final results = await Future.wait(
      List.generate(60, (i) => Future(() => call(operation: i.isEven ? AgentScope.write : AgentScope.trash))),
    );
    expect(results.where((r) => r == AgentAdmission.allowed), hasLength(30));
    expect(results.where((r) => r == AgentAdmission.mutatingLimit), hasLength(30));
    expect(call(), AgentAdmission.callLimit);
  });

  test('hourly expiry is sliding rather than resetting all mutations at the oldest edge', () {
    for (var i = 0; i < 15; i++) {
      call(operation: AgentScope.write);
    }
    now = 1000;
    for (var i = 0; i < 15; i++) {
      call(operation: AgentScope.trash);
    }
    now = 3600000;
    for (var i = 0; i < 15; i++) {
      expect(call(operation: AgentScope.write), AgentAdmission.allowed);
    }
    expect(call(operation: AgentScope.trash), AgentAdmission.mutatingLimit);
    now = 3601000;
    expect(call(operation: AgentScope.trash), AgentAdmission.allowed);
  });

  test('clock rollback, including cleanup, never reopens budgets', () {
    now = 100000;
    for (var i = 0; i < 30; i++) {
      call(operation: AgentScope.write);
    }
    now = -100;
    expect(limiter.pruneIdle(), 0);
    expect(call(operation: AgentScope.write), AgentAdmission.mutatingLimit);
    for (var i = 0; i < 29; i++) {
      expect(call(), AgentAdmission.allowed);
    }
    expect(call(), AgentAdmission.callLimit);
    now = 100000 + 3600000;
    expect(call(operation: AgentScope.write), AgentAdmission.allowed);
  });

  test('idle cleanup and capacity never evict active hourly budgets', () {
    limiter = AgentRateLimiter(elapsedMilliseconds: () => now, maxConnections: 1);
    expect(call(operation: AgentScope.write), AgentAdmission.allowed);
    now = 60000;
    expect(limiter.pruneIdle(), 0);
    expect(call(id: 'b'), AgentAdmission.capacity);
    expect(call(operation: AgentScope.write), AgentAdmission.allowed);
    now = 3660000;
    expect(limiter.pruneIdle(), 1);
    expect(limiter.trackedConnections, 0);
    expect(call(id: 'b'), AgentAdmission.allowed);
    now += 60000;
    expect(call(id: 'c'), AgentAdmission.allowed); // automatic idle cleanup
    expect(limiter.trackedConnections, 1);
  });

  test('blank IDs and invalid capacity are refused', () {
    expect(() => call(id: ' '), throwsArgumentError);
    expect(() => AgentRateLimiter(maxConnections: 0), throwsArgumentError);
  });

  test('reserveWrite takes only the hourly write budget and releaseWrite gives the slot back', () {
    var t = 0;
    final limiter = AgentRateLimiter(elapsedMilliseconds: () => t);
    const caller = AgentCaller(connectionId: 'c', name: 'n', scopes: {AgentScope.read, AgentScope.write});
    expect(limiter.reserveWrite(caller), isNull); // untracked: no request admitted yet
    final slots = <int>[];
    for (var i = 0; i < 30; i++) {
      t += 1000;
      expect(limiter.tryAcquire(caller), AgentAdmission.allowed);
      slots.add(limiter.reserveWrite(caller)!);
    }
    t += 1000;
    expect(limiter.tryAcquire(caller), AgentAdmission.allowed);
    expect(limiter.reserveWrite(caller), isNull);
    limiter.releaseWrite(caller, slots.last);
    expect(limiter.reserveWrite(caller), isNotNull);
    expect(limiter.reserveWrite(caller), isNull);
    limiter.releaseWrite(const AgentCaller(connectionId: 'other', name: 'n', scopes: {}), 1); // no-op
  });
}
