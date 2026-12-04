import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/routing/navigation.dart';

void main() {
  test('nothing chosen: modules follow the data (fresh install all off, upgrade keeps used ones on)', () {
    expect(OrbitModule.values.where(const ModuleState().isOn), isEmpty);
    final upgraded = ModuleState.fromSetting('', usage: const ModuleUsage({OrbitModule.investments}));
    expect(upgraded.isOn(OrbitModule.investments), isTrue);
    expect(upgraded.isOn(OrbitModule.capture), isFalse);
  });

  test('a choice beats the data, both ways', () {
    final s = ModuleState.fromSetting(
      'investments:off,capture:on',
      usage: const ModuleUsage({OrbitModule.investments}),
    );
    expect(s.isOn(OrbitModule.investments), isFalse);
    expect(s.isOn(OrbitModule.capture), isTrue);
  });

  test('encoding is stable, keeps unknown ids and drops junk', () {
    final s = ModuleSelection.decode('capture:on,future_mod:off,investments:on,bad,x:maybe');
    expect(s.encode(), 'investments:on,capture:on,future_mod:off');
    expect(ModuleSelection.decode(s.encode()), s);
    expect(const ModuleState().settingWith(OrbitModule.agents, true), 'agents:on');
  });

  test('routes map to modules; the Investments tab drops out when off', () {
    expect(moduleForRoute('investments/setup'), OrbitModule.investments);
    expect(moduleForRoute('people/new/person'), OrbitModule.shared);
    expect(moduleForRoute('capture'), OrbitModule.capture);
    expect(moduleForRoute('goals'), isNull);
    expect(visibleTabs(ModuleState.allOn).length, 4);
    expect(visibleTabs(const ModuleState()).map((t) => t.route), ['home', 'money', 'more']);
  });
}
