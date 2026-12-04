import 'dart:io';

Iterable<File> dartSources(String root) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where(
      (file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'),
    );
