/// 调试探针：用真实 KimiOracleClient 提交一张小 PNG，打印全部事件。
///
/// 用法：`dart run tool/kimi_probe.dart`（需本地 kimi_key_dev.dart 有 key）。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:moling_app/data/oracle_client/kimi_oracle_client.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';

Future<void> main() async {
  final config = kimiConfigFromDefine();
  if (config == null) {
    stderr.writeln('no kimi key');
    exit(1);
  }
  stdout.writeln('model=${config.model} base=${config.baseUrl}');
  final client = KimiOracleClient(config: config);

  // 真实 PNG：命令行第一个参数为图片路径（默认用手写页样张）。
  final path = Platform.script.resolve('../..').toFilePath();
  final file = File(
    '$path/spike/t01_stroke_data/assets/preview/sentence-01.svg.png',
  );
  final Uint8List bytes;
  if (file.existsSync()) {
    bytes = await file.readAsBytes();
  } else {
    stderr.writeln('sample png not found: ${file.path}');
    exit(1);
  }
  final png = base64Encode(bytes);

  final sw = Stopwatch()..start();
  await for (final e in client.commit(
    pngBase64: png,
    recentPages: const [],
    catalog: const [],
    locale: 'zh',
  )) {
    switch (e) {
      case ErrorEvent(:final code, :final reason):
        stdout.writeln('[${sw.elapsedMilliseconds}ms] ERROR $code: $reason');
      case InkEvent(:final text):
        stdout.writeln('[${sw.elapsedMilliseconds}ms] INK: $text');
      case TranscriptEvent(:final text):
        stdout.writeln('[${sw.elapsedMilliseconds}ms] TRANSCRIPT: $text');
      default:
        stdout.writeln('[${sw.elapsedMilliseconds}ms] $e');
    }
  }
  stdout.writeln('stream closed at ${sw.elapsedMilliseconds}ms');
}
