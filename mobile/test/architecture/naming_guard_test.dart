import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_sources.dart';

final _obsoleteNames = RegExp(
  r'\bMm[A-Z]\w*|\b[Mm]oney\s+[Mm]anager\b|[Kk]otlin',
);
final _inrLiteral = RegExp(r'''['"]INR['"]''');

void main() {
  test('application sources and tests use Orbit names', () {
    final violations = [
      for (final root in ['lib', 'test'])
        for (final file in dartSources(root))
          if (_obsoleteNames.hasMatch(file.path) || _obsoleteNames.hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(violations, isEmpty);
  });

  test('no new hard-coded INR literals', () {
    final baseline = <String, int>{
      for (final line in File('test/architecture/inr_baseline.tsv').readAsLinesSync())
        if (line.isNotEmpty && !line.startsWith('#')) line.split('\t').first: int.parse(line.split('\t').last),
    };
    final violations = [
      for (final file in dartSources('lib'))
        if (_inrLiteral.allMatches(file.readAsStringSync()).length >
            (baseline[file.path.replaceAll(Platform.pathSeparator, '/')] ?? 0))
          file.path,
    ];
    expect(violations, isEmpty);
  });
}
