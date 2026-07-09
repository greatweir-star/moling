import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('core/ does not import package:flutter/*', () {
    const coreDir = 'lib/core';
    final directory = Directory(coreDir);
    expect(directory.existsSync(), isTrue);

    for (final file in directory.listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final content = file.readAsStringSync();
      expect(
        content.contains("import 'package:flutter/"),
        isFalse,
        reason: '${file.path} imports Flutter package',
      );
    }
  });
}
