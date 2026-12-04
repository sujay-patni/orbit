import 'dart:convert';

/// One `monthly_review` row (PLAN.md 5.2): the user's note for a labelled month and the "reviewed" marker.
class ReviewNote {
  const ReviewNote({
    required this.month,
    this.note = '',
    this.reviewedAt,
    this.fingerprint,
    required this.updatedAt,
  });

  /// Labelled month as `YYYY-MM`.
  final String month;
  final String note;
  final int? reviewedAt;
  final ReviewFingerprint? fingerprint;
  final int updatedAt;

  static final monthPattern = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

  /// Notes are plain text; a cap keeps one row from bloating backups.
  static const maxNoteLength = 4000;

  bool get isEmpty => note.isEmpty && reviewedAt == null;

  @override
  bool operator ==(Object other) =>
      other is ReviewNote &&
      other.month == month &&
      other.note == note &&
      other.reviewedAt == reviewedAt &&
      other.fingerprint == fingerprint &&
      other.updatedAt == updatedAt;
  @override
  int get hashCode => Object.hash(month, note, reviewedAt, fingerprint, updatedAt);
}

/// The totals shown when the user tapped "Mark as reviewed" (D3-B). Kept small: no entry ids, no titles.
class ReviewFingerprint {
  const ReviewFingerprint({
    required this.monthStartDay,
    required this.monthStartWeekend,
    required this.income,
    required this.spending,
    required this.entryCount,
    required this.categories,
  });
  final int monthStartDay, income, spending, entryCount;
  final String monthStartWeekend;

  /// Spending per top category key ('' = no category).
  final Map<String, int> categories;

  static const _version = 1;

  String encode() => jsonEncode({
    'v': _version,
    'startDay': monthStartDay,
    'weekend': monthStartWeekend,
    'income': income,
    'spending': spending,
    'count': entryCount,
    'categories': {for (final k in (categories.keys.toList()..sort())) k: categories[k]},
  });

  /// Throws [FormatException] on anything that is not a fingerprint this version wrote.
  static ReviewFingerprint decode(String text) {
    final Object? raw;
    try {
      raw = jsonDecode(text);
    } catch (_) {
      throw const FormatException('Review fingerprint is not valid JSON');
    }
    if (raw is! Map<String, Object?> || raw['v'] != _version) {
      throw const FormatException('Unknown review fingerprint');
    }
    final map = raw;
    int whole(String key) {
      final v = map[key];
      if (v is! int) throw FormatException('Review fingerprint $key is not a whole number');
      return v;
    }

    final cats = raw['categories'];
    if (cats is! Map<String, Object?> || cats.values.any((v) => v is! int)) {
      throw const FormatException('Review fingerprint categories are invalid');
    }
    return ReviewFingerprint(
      monthStartDay: whole('startDay'),
      monthStartWeekend: switch (raw['weekend']) {
        final String w => w,
        _ => throw const FormatException('Review fingerprint weekend rule is invalid'),
      },
      income: whole('income'),
      spending: whole('spending'),
      entryCount: whole('count'),
      categories: {for (final e in cats.entries) e.key: e.value as int},
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReviewFingerprint &&
      other.monthStartDay == monthStartDay &&
      other.monthStartWeekend == monthStartWeekend &&
      other.income == income &&
      other.spending == spending &&
      other.entryCount == entryCount &&
      other.categories.length == categories.length &&
      categories.entries.every((e) => other.categories[e.key] == e.value);
  @override
  int get hashCode => Object.hash(
    monthStartDay,
    monthStartWeekend,
    income,
    spending,
    entryCount,
    Object.hashAllUnordered(categories.entries.map((e) => Object.hash(e.key, e.value))),
  );
}
