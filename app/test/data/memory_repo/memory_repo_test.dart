import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';

MemoryPage _page(
  String id, {
  String transcript = '',
  String reply = '',
  List<Stroke> strokes = const [],
}) =>
    MemoryPage(
      id: id,
      createdAt: DateTime.utc(2024),
      transcript: transcript,
      reply: reply,
      strokes: strokes,
    );

Stroke _denseStroke(int n, {double pressure = 1.0}) => Stroke(
      points: [
        for (var i = 0; i < n; i++)
          StrokePoint(
            x: i.toDouble(),
            y: 0,
            timestampUs: i,
            pressure: pressure,
            width: 4,
            tool: InputTool.finger,
          ),
      ],
    );

void main() {
  group('MemoryRepository contract', () {
    late Directory dir;
    late MemoryRepository repo;

    setUp(() {
      dir = Directory.systemTemp.createTempSync();
      repo = MemoryRepository(directory: dir);
    });

    tearDown(() async {
      await repo.close();
      dir.deleteSync(recursive: true);
    });

    test('round-trips a page with T1.2 stroke format', () async {
      const point = StrokePoint(
        x: 10,
        y: 20,
        timestampUs: 1234567890,
        pressure: 0.8,
        width: 4.5,
        tool: InputTool.stylus,
      );
      final page = _page('p1', transcript: 'hello', reply: 'world',
          strokes: const [Stroke(points: [point])]);
      await repo.append(page);
      final got = await repo.get('p1');
      expect(got, isNotNull);
      expect(got!.reply, 'world');
      expect(got.strokes.first.points.first.tool, InputTool.stylus);
      expect(got.strokes.first.points.first.pressure, 0.8);
    });

    test('search matches transcript', () async {
      await repo.append(_page('p2', transcript: 'garden', reply: 'ok'));
      final results = await repo.search('garden');
      expect(results.length, 1);
      expect(results.first.id, 'p2');
    });

    test('delete removes files and index entry', () async {
      await repo.append(_page('p3', transcript: 't', reply: 'r'));
      await repo.delete('p3');
      expect(await repo.get('p3'), isNull);
      expect(File('${dir.path}/p3.strokes').existsSync(), isFalse);
      expect(File('${dir.path}/p3.reply').existsSync(), isFalse);
    });

    test('exportAll creates a directory copy', () async {
      await repo.append(_page('p4', transcript: 't', reply: 'r'));
      final exportPath = await repo.exportAll();
      expect(Directory(exportPath).existsSync(), isTrue);
      expect(File('$exportPath/index.tsv').existsSync(), isTrue);
      expect(File('$exportPath/p4.reply').existsSync(), isTrue);
    });
  });

  group('LRU 500 语义', () {
    late Directory dir;
    late MemoryRepository repo;

    setUp(() {
      dir = Directory.systemTemp.createTempSync();
      repo = MemoryRepository(directory: dir);
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('capacity 常量 = 500', () {
      expect(MemoryRepository.capacity, 500);
    });

    test('写 505 页后最旧 5 页被删除且其文件不存在', () async {
      for (var i = 0; i < 505; i++) {
        await repo.append(_page('p$i', transcript: 't$i', reply: 'r$i',
            strokes: [_denseStroke(1)]));
      }
      expect(repo.length, 500);
      // 最旧 5 页（p0..p4）已被 prune，文件应不存在。
      for (var i = 0; i < 5; i++) {
        expect(File('${dir.path}/p$i.strokes').existsSync(), isFalse);
        expect(await repo.get('p$i'), isNull);
      }
      // p5 及以后仍存在。
      expect(File('${dir.path}/p5.strokes').existsSync(), isTrue);
      expect(await repo.get('p5'), isNotNull);
      // index.tsv 仅保留 500 行。
      final lines = File('${dir.path}/index.tsv').readAsLinesSync();
      expect(lines.where((l) => l.trim().isNotEmpty).length, 500);
    });

    test('未超容量时不 prune', () async {
      for (var i = 0; i < 10; i++) {
        await repo.append(_page('q$i', strokes: [_denseStroke(1)]));
      }
      expect(repo.length, 10);
      expect(File('${dir.path}/q0.strokes').existsSync(), isTrue);
    });
  });

  group('写入抽稀', () {
    late Directory dir;
    late MemoryRepository repo;

    setUp(() {
      dir = Directory.systemTemp.createTempSync();
      repo = MemoryRepository(directory: dir);
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('密集点减少但保留首尾点', () async {
      await repo.append(_page('d', strokes: [_denseStroke(100)]));
      final got = await repo.get('d');
      final pts = got!.strokes.first.points;
      expect(pts.length, lessThan(40)); // 远少于 100
      expect(pts.first.x, 0.0); // 首点保留
      expect(pts.last.x, 99.0); // 尾点保留
    });

    test('始终保留每笔的首尾点（即使几乎重合）', () async {
      final stroke = Stroke(
        points: List.generate(
          5,
          (i) => StrokePoint(
            x: 0,
            y: 0,
            timestampUs: i,
            pressure: 1,
            width: 4,
            tool: InputTool.finger,
          ),
        ),
      );
      await repo.append(_page('e', strokes: [stroke]));
      final got = await repo.get('e');
      expect(got!.strokes.first.points.length, 2);
    });

    test('压力显著变化的点被保留', () async {
      final stroke = Stroke(
        points: [
          for (var i = 0; i < 5; i++)
            StrokePoint(
              x: 0,
              y: 0,
              timestampUs: i,
              pressure: i.isEven ? 0.0 : 1.0,
              width: 4,
              tool: InputTool.finger,
            ),
        ],
      );
      await repo.append(_page('p', strokes: [stroke]));
      final got = await repo.get('p');
      // 所有点压力都在 0 与 1 间跳变，全部保留。
      expect(got!.strokes.first.points.length, 5);
    });
  });

  group('损坏容错', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync();
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('截断的 index.tsv：保留已解析行并记录错误', () async {
      final index = File('${dir.path}/index.tsv');
      // 两行完整记录（含 strokes 文件）。
      for (final id in ['a', 'b']) {
        File('${dir.path}/$id.strokes').writeAsStringSync('');
      }
      index.writeAsStringSync(
        'a\t2024-01-01T00:00:00.000Z\taaa\t\ta\n'
        'b\t2024-01-01T00:00:00.000Z\tbbb\t\tb\n'
        'c\t2024-01-01T00:00:00.000Z\tccc\n', // 最后一行被切断（仅 3 列）
      );
      // c 没有 .strokes 文件，也会被剔除；这里只验证 a/b 与错误记录。
      final repo = MemoryRepository(directory: dir);
      final items = await repo.catalog(10);
      expect(items.length, 2);
      expect(repo.lastLoadErrors, isNotEmpty);
      expect(
        repo.lastLoadErrors.any((e) => e.error.contains('malformed')),
        isTrue,
      );
    });

    test('index 中存在但 .strokes 缺失的页：从 index 物理剔除', () async {
      final index = File('${dir.path}/index.tsv');
      File('${dir.path}/a.strokes').writeAsStringSync(''); // 仅 a 有 strokes
      index.writeAsStringSync(
        'a\t2024-01-01T00:00:00.000Z\taaa\t\ta\n'
        'b\t2024-01-01T00:00:00.000Z\tbbb\t\tb\n',
      );
      final repo = MemoryRepository(directory: dir);
      await repo.catalog(10); // 触发加载
      expect(repo.length, 1);
      // 磁盘 index.tsv 应只剩 a 一行。
      final lines = index.readAsLinesSync().where((l) => l.trim().isNotEmpty);
      expect(lines.length, 1);
      final report = await repo.validate();
      expect(report.missingStrokeFiles, isEmpty);
    });

    test('畸形 index 行：跳过并继续解析其余行', () async {
      final index = File('${dir.path}/index.tsv');
      File('${dir.path}/x.strokes').writeAsStringSync('');
      index.writeAsStringSync(
        'garbage-line-without-tabs\n' // 畸形
        'x\t2024-01-01T00:00:00.000Z\txxx\t\tx\n',
      );
      final repo = MemoryRepository(directory: dir);
      final items = await repo.catalog(10);
      expect(items.length, 1);
      expect(items.first.pageId, 'x');
    });
  });

  group('原子写入 kill 模拟', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync();
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('写 .tmp 未 rename：重开时忽略 tmp，读取完整 index', () async {
      final repo = MemoryRepository(directory: dir);
      await repo.append(_page('good', transcript: 'kept', reply: 'r'));

      // 模拟崩溃：留下一个未 rename 的 index.tsv.tmp。
      File('${dir.path}/index.tsv.tmp')
          .writeAsStringSync('corrupted\tpartial\n');

      final repo2 = MemoryRepository(directory: dir);
      final got = await repo2.get('good');
      expect(got, isNotNull);
      expect(got!.transcript, 'kept');
      // tmp 被忽略（未被当作索引读取）。
      expect(File('${dir.path}/index.tsv.tmp').existsSync(), isTrue);
    });

    test('rename 后恢复：完整 index 可被正确加载', () async {
      final repo = MemoryRepository(directory: dir);
      await repo.append(_page('r1', transcript: 'one', reply: 'a'));
      await repo.append(_page('r2', transcript: 'two', reply: 'b'));
      final repo2 = MemoryRepository(directory: dir);
      final items = await repo2.catalog(10);
      expect(items.length, 2);
      expect(items.first.pageId, 'r2'); // newest-first
    });
  });

  group('memory_hint 联调', () {
    late Directory dir;
    late MemoryRepository repo;

    setUp(() {
      dir = Directory.systemTemp.createTempSync();
      repo = MemoryRepository(directory: dir);
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('search 命中 transcript', () async {
      await repo.append(
        _page('t1', transcript: 'about the garden', reply: 'x'),
      );
      final res = await repo.search('garden');
      expect(res.map((p) => p.id), contains('t1'));
    });

    test('search 命中 replySummary（transcript 不含关键词）', () async {
      final page = _page('t2',
          transcript: 'unrelated text',
          reply: 'we talked about the garden and the blooming roses');
      await repo.append(page);
      final res = await repo.search('garden');
      expect(res.map((p) => p.id), contains('t2'));
    });

    test('presentation 取 top1（newest-first 首条）', () async {
      await repo.append(_page('old', transcript: 'garden', reply: 'a'));
      await repo.append(_page('new', transcript: 'garden', reply: 'b'));
      final res = await repo.search('garden');
      expect(res.length, 2);
      expect(res.first.id, 'new'); // top1 = newest
    });
  });
}
