/// Sort the items while preserving input order for equal keys.
List<T> sortedStable<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final indexed = [for (final (i, v) in items.indexed) (i, v)];
  indexed.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

List<T> sortedByStable<T, K extends Comparable<Object>>(
  Iterable<T> items,
  K Function(T) key, {
  bool descending = false,
}) => sortedStable(items, (a, b) => descending ? key(b).compareTo(key(a)) : key(a).compareTo(key(b)));

/// Keep the first item for each key, in input order.
List<T> distinctBy<T, K>(Iterable<T> items, K Function(T) key) {
  final seen = <K>{};
  return [
    for (final v in items)
      if (seen.add(key(v))) v,
  ];
}

/// Return the first element with the greatest key.
T maxByFirst<T>(Iterable<T> items, num Function(T) key) {
  final it = items.iterator;
  if (!it.moveNext()) throw StateError('empty');
  var best = it.current;
  var bestKey = key(best);
  while (it.moveNext()) {
    final k = key(it.current);
    if (k > bestKey) {
      best = it.current;
      bestKey = k;
    }
  }
  return best;
}

/// Return the only match or throw if the number of matches differs from one.
T singleWhere<T>(Iterable<T> items, bool Function(T) test) {
  T? found;
  var count = 0;
  for (final v in items) {
    if (test(v)) {
      found = v;
      count++;
    }
  }
  if (count != 1) throw StateError(count == 0 ? 'No element matches' : 'More than one element matches');
  return found as T;
}

/// Group items by first-seen key and preserve input order within each group.
Map<K, List<T>> groupByOrdered<T, K>(Iterable<T> items, K Function(T) key) {
  final out = <K, List<T>>{};
  for (final v in items) {
    out.putIfAbsent(key(v), () => []).add(v);
  }
  return out;
}
