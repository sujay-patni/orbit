import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';

void main() {
  test('the 0.4.2 modules keep their order with the 0.5 modules appended', () {
    expect(PortableModules.restoreOrder, [
      'entry_sources',
      'savedSearches',
      'goals',
      'categorisationRules',
      'sharedExpenses',
      'investments',
      'review_notes',
      'sharedSources',
      'agent_history', // F11, 0.5
      'paper',
      'budgetSettings',
      'capture',
      'trading',
    ]);
    expect(Backup.moduleNames, PortableModules.names);
  });

  group('restore order', () {
    test('keeps the listed order when nothing is declared', () {
      expect(PortableModules.restoreOrderOf({'a': {}, 'b': {}, 'c': {}}), ['a', 'b', 'c']);
    });

    test('moves a module after the modules it names, otherwise stable', () {
      expect(
        PortableModules.restoreOrderOf({
          'trading': {'investments'},
          'goals': {},
          'investments': {},
          'paper': {},
        }),
        ['goals', 'investments', 'trading', 'paper'],
      );
    });

    test('an unknown name or a cycle fails', () {
      expect(
        () => PortableModules.restoreOrderOf({
          'a': {'missing'},
        }),
        throwsStateError,
      );
      expect(
        () => PortableModules.restoreOrderOf({
          'a': {'b'},
          'b': {'a'},
        }),
        throwsStateError,
      );
    });
  });
}
