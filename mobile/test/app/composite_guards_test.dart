import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_app.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';

/// Refuses everything with its own name and records startup calls.
class _Fake extends LedgerGuards {
  _Fake(this.name, this.log);
  final String name;
  final List<String> log;
  @override
  Future<String?> trashIssue(List<String> ids) async => name;
  @override
  Future<String?> tagIssue(String tagId) async => name;
  @override
  Future<void> onStartupLocked() async => log.add(name);
}

void main() {
  test('app guards: shared (More) refusal wins, investments catch-up runs before Goals ready', () async {
    final log = <String>[];
    final guards = appLedgerGuards(investments: _Fake('investments', log), more: _Fake('more', log));
    expect(await guards.trashIssue(['t']), 'more');
    expect(await guards.tagIssue('x'), 'more');
    await guards.onStartupLocked();
    expect(log, ['investments', 'more']);
  });

  test('without startupOrder, startup follows the guard list', () async {
    final log = <String>[];
    await CompositeGuards([_Fake('a', log), _Fake('b', log)]).onStartupLocked();
    expect(log, ['a', 'b']);
  });
}
