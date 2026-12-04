import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_sources.dart';

const _package = 'package:orbit/';
final _directives = RegExp(r'^\s*(?:import|export)\s+([^;]+);', multiLine: true);
final _uris = RegExp(r'''['"]([^'"]+)['"]''');

bool _allowed(String source, String uri) {
  final from = source.split('/');
  final domain = from[0] == 'features' && from.length > 3 && from[2] == 'domain';
  if (uri.startsWith('dart:')) {
    return !domain || !const {'dart:ffi', 'dart:io', 'dart:ui'}.contains(uri);
  }
  if (!uri.startsWith('package:')) return false;
  if (!uri.startsWith(_package)) {
    final package = uri.split('/').first;
    return !domain ||
        !const {
          'package:drift',
          'package:flutter',
          'package:flutter_riverpod',
          'package:sqlite3',
        }.contains(package);
  }

  final target = uri.substring(_package.length);
  final to = target.split('/');
  switch (from[0]) {
    case 'app':
      return true;
    case 'main.dart':
      return to[0] == 'app' || to[0] == 'core';
    case 'core':
      return to[0] == 'core';
    case 'shared':
      return to[0] == 'core' || to[0] == 'shared';
    case 'features':
      if (domain) {
        return target.startsWith('core/utils/') ||
            target.startsWith('shared/ledger/domain/') ||
            target.startsWith('features/${from[1]}/domain/');
      }
      if (to[0] == 'core' || to[0] == 'shared') return true;
      if (to[0] != 'features') return false;
      if (from[1] != to[1]) return target == 'features/${to[1]}/${to[1]}.dart';
      return from[2] != 'data' || to[2] != 'presentation';
    default:
      return false;
  }
}

void main() {
  final allowed = <String>{
    for (final line in File('test/architecture/import_exceptions.tsv').readAsLinesSync())
      if (line.isNotEmpty && !line.startsWith('#')) line.split('\t').skip(1).join('\t'),
  };
  final violations = <String>{
    for (final file in dartSources('lib'))
      for (final directive in _directives.allMatches(file.readAsStringSync()))
        for (final uri in _uris.allMatches(directive[1]!))
          if (!_allowed(file.path.replaceAll(Platform.pathSeparator, '/').substring(4), uri[1]!))
            '${file.path.replaceAll(Platform.pathSeparator, '/').substring(4)}\t${uri[1]!}',
  };

  test('imports and exports follow the layer and public library rules', () {
    expect(violations.difference(allowed), isEmpty);
  });

  test('remove exceptions when dependencies comply with the architecture rules', () {
    expect(allowed.difference(violations), isEmpty);
  });
}
