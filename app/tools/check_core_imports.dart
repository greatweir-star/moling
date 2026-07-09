import 'dart:io';

/// 检查 lib/core/ 下是否存在 Flutter 包导入。
void main() {
  const coreDir = 'lib/core';
  final directory = Directory(coreDir);
  if (!directory.existsSync()) {
    stderr.writeln('Directory $coreDir not found.');
    exit(2);
  }

  var violations = 0;
  for (final file in directory.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart')) continue;
    final content = file.readAsLinesSync();
    for (var i = 0; i < content.length; i++) {
      final line = content[i].trim();
      if (line.startsWith("import 'package:flutter/")) {
        stderr.writeln('${file.path}:${i + 1}: $line');
        violations++;
      }
    }
  }

  if (violations > 0) {
    stderr.writeln('Found $violations Flutter import(s) in core/');
    exit(1);
  }
  stdout.writeln('No Flutter imports found in core/.');
}
