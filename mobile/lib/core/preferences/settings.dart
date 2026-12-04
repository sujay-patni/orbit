import 'package:orbit/core/preferences/key_value_store.dart';

/// App-wide preferences, available under Configuration.
/// Stored in `orbit_settings` with the same keys and defaults. Portable: also travels in backups.
class Settings {
  const Settings({
    this.monthStartDay = 1,
    this.monthStartWeekend = weekendNone,
    this.weekStart = DateTime.monday,
    this.carryOver = false,
    this.cardDisplay = cardAtTime,
    this.repeatTiming = repeatOnDate,
    this.autocomplete = true,
    this.showDescription = true,
    this.swipeChangesPeriod = true,
    this.inputFromAmount = false,
    this.subcategories = true,
    this.startInCalendar = false,
    this.accountPickerGrouped = true,
    this.homeLayout = '',
    this.digitGrouping = groupingAuto,
    this.modules = '',
  });

  static const weekendNone = 'none', weekendPrevFriday = 'prevFriday', weekendNextMonday = 'nextMonday';
  static const cardAtTime = 'atTime', cardLumpSum = 'lumpSum';
  static const repeatOnDate = 'onDate', repeatFirstOfMonth = 'firstOfMonth';
  static const groupingAuto = 'auto', groupingThousands = 'thousands', groupingIndian = 'indian';
  static const groupingChoices = {groupingAuto, groupingThousands, groupingIndian};

  /// Day of month a "month" starts on.
  final int monthStartDay;

  /// When the start day falls on a weekend: none, prevFriday or nextMonday.
  final String monthStartWeekend;

  /// ISO day number, 1 = Monday ... 7 = Sunday (same as Dart's DateTime.monday...sunday).
  final int weekStart;

  /// Carry the previous period's running total into this period's Total.
  final bool carryOver;

  /// Card spending counted when used (atTime) or as one sum on the payment date (lumpSum).
  final String cardDisplay;

  /// Recurring entries are added on their date (onDate) or all on the 1st of the month (firstOfMonth).
  final String repeatTiming;
  final bool autocomplete;
  final bool showDescription;
  final bool swipeChangesPeriod;

  /// Expense/income entry goes amount → category → account (true) or account → category → amount (false).
  final bool inputFromAmount;
  final bool subcategories;
  final bool startInCalendar;

  /// Account picker layout last chosen in the entry form.
  final bool accountPickerGrouped;

  /// Home's layout (F7): compact JSON read by `HomeLayout.decode`; '' = default layout. Travels in backups.
  final String homeLayout;

  /// Digit grouping (F8): 'auto' follows the main currency (INR → Indian, others → thousands),
  /// 'thousands' (1,234,567.00) or 'indian' (12,34,567.00). Portable; absent from storage while 'auto'.
  final String digitGrouping;

  /// Optional modules that are on (F8), encoded by `ModuleSelection`; '' = not chosen yet, so Orbit
  /// derives them from the data. Portable; absent from storage while ''.
  final String modules;

  Settings copyWith({
    int? monthStartDay,
    String? monthStartWeekend,
    int? weekStart,
    bool? carryOver,
    String? cardDisplay,
    String? repeatTiming,
    bool? autocomplete,
    bool? showDescription,
    bool? swipeChangesPeriod,
    bool? inputFromAmount,
    bool? subcategories,
    bool? startInCalendar,
    bool? accountPickerGrouped,
    String? homeLayout,
    String? digitGrouping,
    String? modules,
  }) => Settings(
    monthStartDay: monthStartDay ?? this.monthStartDay,
    monthStartWeekend: monthStartWeekend ?? this.monthStartWeekend,
    weekStart: weekStart ?? this.weekStart,
    carryOver: carryOver ?? this.carryOver,
    cardDisplay: cardDisplay ?? this.cardDisplay,
    repeatTiming: repeatTiming ?? this.repeatTiming,
    autocomplete: autocomplete ?? this.autocomplete,
    showDescription: showDescription ?? this.showDescription,
    swipeChangesPeriod: swipeChangesPeriod ?? this.swipeChangesPeriod,
    inputFromAmount: inputFromAmount ?? this.inputFromAmount,
    subcategories: subcategories ?? this.subcategories,
    startInCalendar: startInCalendar ?? this.startInCalendar,
    accountPickerGrouped: accountPickerGrouped ?? this.accountPickerGrouped,
    homeLayout: homeLayout ?? this.homeLayout,
    digitGrouping: digitGrouping ?? this.digitGrouping,
    modules: modules ?? this.modules,
  );

  Map<String, Object> toPrefs() => {
    'monthStartDay': monthStartDay,
    'monthStartWeekend': monthStartWeekend,
    'weekStart': weekStart,
    'carryOver': carryOver,
    'cardDisplay': cardDisplay,
    'repeatTiming': repeatTiming,
    'autocomplete': autocomplete,
    'showDescription': showDescription,
    'swipe': swipeChangesPeriod,
    'inputFromAmount': inputFromAmount,
    'subcategories': subcategories,
    'startInCalendar': startInCalendar,
    'accountPickerGrouped': accountPickerGrouped,
    // Absent while default, so the keys the previous Orbit release wrote read back unchanged.
    if (homeLayout.isNotEmpty) 'homeLayout': homeLayout,
    if (digitGrouping != groupingAuto) 'digitGrouping': digitGrouping,
    if (modules.isNotEmpty) 'modules': modules,
  };

  @override
  bool operator ==(Object other) => other is Settings && _mapEquals(toPrefs(), other.toPrefs());
  @override
  int get hashCode => Object.hashAll(toPrefs().values);
}

bool _mapEquals(Map<String, Object> a, Map<String, Object> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

/// `orbit_settings`.
class SettingsStore {
  SettingsStore(this._store);
  final KeyValueStore _store;

  static const fileName = 'orbit_settings';

  Future<Settings> load() async {
    const d = Settings();
    return Settings(
      monthStartDay: await _store.getInt('monthStartDay') ?? d.monthStartDay,
      monthStartWeekend: await _store.getString('monthStartWeekend') ?? d.monthStartWeekend,
      weekStart: await _store.getInt('weekStart') ?? d.weekStart,
      carryOver: await _store.getBool('carryOver') ?? d.carryOver,
      cardDisplay: await _store.getString('cardDisplay') ?? d.cardDisplay,
      repeatTiming: await _store.getString('repeatTiming') ?? d.repeatTiming,
      autocomplete: await _store.getBool('autocomplete') ?? d.autocomplete,
      showDescription: await _store.getBool('showDescription') ?? d.showDescription,
      swipeChangesPeriod: await _store.getBool('swipe') ?? d.swipeChangesPeriod,
      inputFromAmount: await _store.getBool('inputFromAmount') ?? d.inputFromAmount,
      subcategories: await _store.getBool('subcategories') ?? d.subcategories,
      startInCalendar: await _store.getBool('startInCalendar') ?? d.startInCalendar,
      accountPickerGrouped: await _store.getBool('accountPickerGrouped') ?? d.accountPickerGrouped,
      homeLayout: await _store.getString('homeLayout') ?? d.homeLayout,
      digitGrouping: _grouping(await _store.getString('digitGrouping')),
      modules: await _store.getString('modules') ?? d.modules,
    );
  }

  /// Unknown values (a newer Orbit's choice) read as 'auto'.
  static String _grouping(String? v) => Settings.groupingChoices.contains(v) ? v! : Settings.groupingAuto;

  // Default values remove their stored keys ("Restore default layout", grouping back to automatic).
  Future<void> save(Settings s) => _store.write({
    ...s.toPrefs(),
    if (s.homeLayout.isEmpty) 'homeLayout': null,
    if (s.digitGrouping == Settings.groupingAuto) 'digitGrouping': null,
    if (s.modules.isEmpty) 'modules': null,
  });

  /// First-run setup has finished or was skipped (F8). Local to this phone: never in [Settings] or backups.
  static const setupDoneKey = 'setupDone';

  Future<bool> setupDone() async => await _store.getBool(setupDoneKey) ?? false;
  static const setupProgressKey = 'setupProgress';

  Future<String?> setupProgress() => _store.getString(setupProgressKey);
  Future<void> saveSetupProgress(String value) => _store.write({setupProgressKey: value});
  Future<void> markSetupDone() => _store.write({setupDoneKey: true, setupProgressKey: null});

  /// Home's "Get started" checklist (F8, slot 5): 'active' once setup was offered on this phone, then
  /// 'dismissed'. Absent on upgrades, which never see the checklist. Local, like [setupDoneKey].
  static const checklistKey = 'setupChecklist';
  static const checklistActive = 'active', checklistDismissed = 'dismissed';

  Future<String?> checklist() => _store.getString(checklistKey);
  Future<void> setChecklist(String value) => _store.write({checklistKey: value});

  /// Durable write for restore/recovery: writes, then reads back. Throws on mismatch.
  Future<void> saveChecked(Settings s) async {
    await save(s);
    if (await load() != s) throw StateError('Settings did not read back correctly.');
  }
}
