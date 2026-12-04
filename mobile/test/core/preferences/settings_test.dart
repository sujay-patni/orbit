import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';

void main() {
  test('empty file returns the default settings', () async {
    expect(await SettingsStore(MemoryKeyValueStore()).load(), const Settings());
  });

  test('reads the keys from earlier Orbit releases, including "swipe"', () async {
    final kv = MemoryKeyValueStore({
      'monthStartDay': 25,
      'monthStartWeekend': 'prevFriday',
      'weekStart': 7,
      'carryOver': true,
      'cardDisplay': 'lumpSum',
      'repeatTiming': 'firstOfMonth',
      'autocomplete': false,
      'showDescription': false,
      'swipe': false,
      'inputFromAmount': true,
      'subcategories': false,
      'startInCalendar': true,
      'accountPickerGrouped': false,
    });
    final s = await SettingsStore(kv).load();
    expect(s.monthStartDay, 25);
    expect(s.monthStartWeekend, Settings.weekendPrevFriday);
    expect(s.weekStart, DateTime.sunday);
    expect(s.swipeChangesPeriod, isFalse);
    expect(s.accountPickerGrouped, isFalse);
    expect(s.toPrefs(), kv.values, reason: 'writes back the same keys and values');
  });

  test('Home layout is stored when set and removed when reset to default', () async {
    final kv = MemoryKeyValueStore();
    const layout = '{"v":1,"cards":["shortcuts"]}';
    await SettingsStore(kv).saveChecked(const Settings(homeLayout: layout));
    expect(kv.values['homeLayout'], layout);
    await SettingsStore(kv).saveChecked(const Settings());
    expect(kv.values.containsKey('homeLayout'), isFalse);
    expect((await SettingsStore(kv).load()).homeLayout, '');
  });

  test('saveChecked round trip', () async {
    final kv = MemoryKeyValueStore();
    final s = const Settings().copyWith(monthStartDay: 5, inputFromAmount: true);
    await SettingsStore(kv).saveChecked(s);
    expect(await SettingsStore(kv).load(), s);
  });
}
