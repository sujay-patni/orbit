import 'package:orbit/core/utils/dates.dart';

/// Automatic SIP instalments: each due instalment is recorded at the
/// scheduled amount, in MF amount mode, marked schedule-generated until reconciled. Every occurrence has a
/// stable key (schedule id + scheduled date), so retries, catch-up and restarts never record it twice.
enum SipFrequency {
  daily('DAILY'),
  weekly('WEEKLY'),
  monthly('MONTHLY'),
  quarterly('QUARTERLY');

  const SipFrequency(this.code);
  final String code;
  static SipFrequency fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown frequency $c'));
}

enum SipStatus {
  /// Recorded from the schedule; not yet checked against the broker.
  scheduled,

  /// User confirmed or corrected the actual debit/date/charges against this same occurrence.
  reconciled,

  /// Failed or skipped: its money entries are removed, the key stays so it isn't recreated.
  reversed,
}

class SipPlan {
  const SipPlan({
    required this.id,
    required this.start,
    required this.frequency,
    required this.amountPaise,
    this.end,
    this.active = true,
  });
  final String id;
  final LocalDate start;
  final SipFrequency frequency;
  final int amountPaise;
  final LocalDate? end;
  final bool active;
}

class SipOccurrence {
  const SipOccurrence(this.key, this.scheduleId, this.date, this.amountPaise);
  final String key, scheduleId;
  final LocalDate date;
  final int amountPaise;
  @override
  bool operator ==(Object other) =>
      other is SipOccurrence &&
      other.key == key &&
      other.scheduleId == scheduleId &&
      other.date == date &&
      other.amountPaise == amountPaise;
  @override
  int get hashCode => Object.hash(key, scheduleId, date, amountPaise);
}

abstract final class Sip {
  /// Safety cap, as for ordinary recurring entries.
  static const maxPerRun = 400;

  static String key(String scheduleId, LocalDate date) => '$scheduleId/$date';

  /// The n-th scheduled date (n = 0 is the start). Counted from the start date, so month-end dates don't drift.
  static LocalDate dateAt(SipPlan schedule, int n) => switch (schedule.frequency) {
    SipFrequency.daily => schedule.start.plusDays(n),
    SipFrequency.weekly => schedule.start.plusWeeks(n),
    SipFrequency.monthly => schedule.start.plusMonths(n),
    SipFrequency.quarterly => schedule.start.plusMonths(3 * n),
  };

  /// Instalments due on or before [today] that have no recorded occurrence yet. [existingKeys] holds
  /// every recorded key whatever its status, including reversed ones.
  static List<SipOccurrence> due(SipPlan schedule, Set<String> existingKeys, LocalDate today) {
    if (!schedule.active || schedule.amountPaise <= 0) return const [];
    final out = <SipOccurrence>[];
    var n = 0;
    while (out.length < maxPerRun) {
      final date = dateAt(schedule, n++);
      if (date.isAfter(today)) break;
      if (schedule.end != null && date.isAfter(schedule.end!)) break;
      final k = key(schedule.id, date);
      if (!existingKeys.contains(k)) out.add(SipOccurrence(k, schedule.id, date, schedule.amountPaise));
    }
    return out;
  }
}
