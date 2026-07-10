import 'dart:io';

import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/spirit_stroke.dart';
import 'package:moling_app/core/models/stroke.dart';

/// 一页记忆。
class MemoryPage {
  /// 创建页。
  const MemoryPage({
    required this.id,
    required this.createdAt,
    required this.transcript,
    required this.reply,
    required this.strokes,
    this.spirit,
  });

  /// 唯一标识。
  final String id;

  /// 创建时间。
  final DateTime createdAt;

  /// 用户手写转写。
  final String transcript;

  /// 精灵完整回复。
  final String reply;

  /// 用户笔迹。
  final List<Stroke> strokes;

  /// 精灵回复笔迹（可选）。
  final List<SpiritStroke>? spirit;

  /// 70 字以内的摘要。
  String get replySummary {
    if (reply.length <= 70) return reply;
    return '${reply.substring(0, 67)}...';
  }
}

/// 记忆目录项。
class MemoryCatalogItem {
  /// 创建目录项。
  const MemoryCatalogItem({
    required this.number,
    required this.dateGist,
    required this.summary,
    required this.pageId,
  });

  /// 编号（1-based newest-first）。
  final int number;

  /// 日期概要。
  final String dateGist;

  /// 内容摘要（70 字以内）。
  final String summary;

  /// 对应 page id。
  final String pageId;
}

/// 一致性校验报告（[MemoryRepository.validate] 返回）。
class MemoryValidationReport {
  /// 创建报告。
  const MemoryValidationReport({
    required this.missingStrokeFiles,
    required this.orphanFiles,
    required this.loadErrors,
  });

  /// 在 index 中登记但 .strokes 文件缺失的 pageId。
  final List<String> missingStrokeFiles;

  /// 磁盘上存在但 index 未登记的记忆相关文件（孤儿文件）。
  final List<String> orphanFiles;

  /// 加载 index 时记录的错误（畸形行 / 缺失文件等）。
  final List<({String id, String error})> loadErrors;

  /// 是否存在任何不一致。
  bool get isClean =>
      missingStrokeFiles.isEmpty && orphanFiles.isEmpty && loadErrors.isEmpty;
}

/// 本地记忆仓库。
///
/// 存储布局（对齐 Riddle `memory.rs`，且 replySummary 已入索引，完整 reply
/// 落在独立 `<id>.reply` 文件）：
///   index.tsv       `id\t createdAt\t transcript\t replySummary\t id`
///   `<id>.strokes`  用户笔迹（Stroke v1 schema）
///   `<id>.reply`    精灵完整回复文本
///   `<id>.spirit`   精灵回复笔迹（可为空）
class MemoryRepository {
  /// 创建仓库。
  MemoryRepository({required this._directory});

  /// LRU 容量上限：超过此页数时 prune 最旧页（方案 T1.6 §4）。
  static const int capacity = 500;

  /// 抽稀：与上一个保留点欧氏距离的平方 < 9（即 3px）的点丢弃。
  /// 移植自 Riddle `memory.rs` 的 `MIN_POINT_DIST2 = 9`。
  static const int _minPointDist2 = 9;

  /// 抽稀：压力变化 ≥ 此阈值（0.0–1.0 归一化）的点始终保留。
  static const double _minPressureDelta = 0.1;

  final Directory _directory;
  final List<_IndexRow> _rows = [];
  bool _rowsLoaded = false;
  final List<({String id, String error})> _lastLoadErrors = [];

  /// 当前页数（已加载后的内存视图，见 [ensureLoaded]）。
  int get length => _rows.length;

  /// 最近一次加载时跳过的错误。
  List<({String id, String error})> get lastLoadErrors =>
      List.unmodifiable(_lastLoadErrors);

  File _strokesFile(String id) => File('${_directory.path}/$id.strokes');
  File _replyFile(String id) => File('${_directory.path}/$id.reply');
  File _spiritFile(String id) => File('${_directory.path}/$id.spirit');
  File get _indexFile => File('${_directory.path}/index.tsv');

  /// 确保索引已加载到内存（幂等）。
  ///
  /// 加载时做损坏容错：畸形行跳过并记录、index 中但 .strokes 缺失的条目
  /// 从索引剔除并重写 index，截断的最后一行（列数不足）被忽略并记录。
  Future<void> ensureLoaded() async {
    if (_rowsLoaded) return;
    _lastLoadErrors.clear();
    _rows.clear();
    var removedMissing = false;
    if (_indexFile.existsSync()) {
      final lines = await _indexFile.readAsLines();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trim().isEmpty) continue;
        final parts = line.split('\t');
        if (parts.length != 5) {
          _lastLoadErrors.add((
            id: 'index:$i',
            error: 'malformed row (${parts.length} columns)',
          ));
          continue;
        }
        _IndexRow row;
        try {
          row = _IndexRow(
            id: parts[0],
            createdAt: DateTime.parse(parts[1]),
            transcript: _unescape(parts[2]),
            replySummary: _unescape(parts[3]),
          );
        } on Exception catch (e) {
          _lastLoadErrors.add((id: 'index:$i', error: e.toString()));
          continue;
        }
        if (!_strokesFile(row.id).existsSync()) {
          _lastLoadErrors.add((
            id: row.id,
            error: 'index entry missing .strokes file',
          ));
          removedMissing = true;
          continue;
        }
        _rows.add(row);
      }
    }
    _rowsLoaded = true;
    if (removedMissing) {
      // 把缺失 .strokes 的条目从索引物理剔除。
      await _writeIndex(_rows);
    }
  }

  /// 追加一页记忆。
  ///
  /// 原子写入顺序：strokes(decimated) -> reply -> spirit -> index.tsv。
  /// 写入后若超出 [capacity] 则 prune 最旧页。
  Future<void> append(MemoryPage page) async {
    await ensureLoaded();
    if (!_directory.existsSync()) {
      await _directory.create(recursive: true);
    }
    await _writeStrokes(page.id, _decimate(page.strokes));
    await _writeReply(page.id, page.reply);
    await _writeSpirit(page.id, page.spirit);
    _rows.insert(
      0,
      _IndexRow(
        id: page.id,
        createdAt: page.createdAt,
        transcript: page.transcript,
        replySummary: page.replySummary,
      ),
    );
    await _writeIndex(_rows);
    await _prune();
  }

  /// 读取一页。
  Future<MemoryPage?> get(String id) async {
    await ensureLoaded();
    _IndexRow? row;
    for (final r in _rows) {
      if (r.id == id) {
        row = r;
        break;
      }
    }
    if (row == null) return null;

    final strokes = await _readStrokes(id);
    if (strokes == null) {
      await _removeFromIndex(id);
      return null;
    }
    final reply = await _readReply(id);
    final spirit = await _readSpirit(id);
    return MemoryPage(
      id: id,
      createdAt: row.createdAt,
      transcript: row.transcript,
      reply: reply ?? '',
      strokes: strokes,
      spirit: spirit,
    );
  }

  /// 本地关键词检索（匹配 transcript 或 replySummary）。
  ///
  /// 返回按时间倒序（newest-first）的匹配页列表，供 presentation 层取 top1
  /// 回灌状态机（memory_hint 联调，对齐 T1.5 ShowEvent → T1.3）。
  Future<List<MemoryPage>> search(String hint) async {
    await ensureLoaded();
    final lowerHint = hint.toLowerCase();
    final matches = _rows.where((r) {
      final summary = r.replySummary.toLowerCase();
      return r.transcript.toLowerCase().contains(lowerHint) ||
          summary.contains(lowerHint);
    });
    final pages = <MemoryPage>[];
    for (final row in matches) {
      final page = await get(row.id);
      if (page != null) pages.add(page);
    }
    return pages;
  }

  /// 最近 [n] 页对话（newest-first）。
  Future<List<MemoryPage>> recentDialogue(int n) async {
    await ensureLoaded();
    final pages = <MemoryPage>[];
    for (final row in _rows.take(n)) {
      final page = await get(row.id);
      if (page != null) pages.add(page);
    }
    return pages;
  }

  /// 返回目录（newest-first 编号）。
  Future<List<MemoryCatalogItem>> catalog(int max) async {
    await ensureLoaded();
    final items = <MemoryCatalogItem>[];
    for (var i = 0; i < _rows.length && i < max; i++) {
      items.add(MemoryCatalogItem(
        number: i + 1,
        dateGist: _dateGist(_rows[i].createdAt),
        summary: _rows[i].replySummary,
        pageId: _rows[i].id,
      ));
    }
    return items;
  }

  /// 遗忘一页（删文件 + 从索引移除）。
  Future<void> delete(String id) async {
    await ensureLoaded();
    await _deleteFiles(id);
    _rows.removeWhere((r) => r.id == id);
    await _writeIndex(_rows);
  }

  /// 一键遗忘。
  Future<void> forgetAll() async {
    if (_directory.existsSync()) {
      await _directory.delete(recursive: true);
      await _directory.create();
    }
    _rows.clear();
    _rowsLoaded = true;
    _lastLoadErrors.clear();
  }

  /// 校验 index.tsv 与磁盘文件一致性，返回孤儿/缺失报告。
  Future<MemoryValidationReport> validate() async {
    await ensureLoaded();
    final ids = _rows.map((r) => r.id).toSet();
    final missing = <String>[];
    for (final r in _rows) {
      if (!_strokesFile(r.id).existsSync()) missing.add(r.id);
    }
    final orphans = <String>[];
    if (_directory.existsSync()) {
      for (final f in _directory.listSync().whereType<File>()) {
        final name = f.path.split('/').last;
        if (name == 'index.tsv' || name.endsWith('.tmp')) continue;
        final id = name.replaceAll(RegExp(r'\.(strokes|reply|spirit)$'), '');
        if (!ids.contains(id)) orphans.add(name);
      }
    }
    return MemoryValidationReport(
      missingStrokeFiles: missing,
      orphanFiles: orphans,
      loadErrors: lastLoadErrors,
    );
  }

  /// 导出所有记忆到子目录，返回导出目录路径。
  Future<String> exportAll() async {
    final exportDir = Directory(
      '${_directory.path}/export-${DateTime.now().millisecondsSinceEpoch}',
    );
    await exportDir.create(recursive: true);
    if (_indexFile.existsSync()) {
      await _indexFile.copy('${exportDir.path}/index.tsv');
    }
    if (_directory.existsSync()) {
      for (final file in _directory.listSync().whereType<File>()) {
        final name = file.path.split('/').last;
        if (name == 'index.tsv' ||
            name.startsWith('export-') ||
            name.endsWith('.tmp')) {
          continue;
        }
        await file.copy('${exportDir.path}/$name');
      }
    }
    return exportDir.path;
  }

  /// 关闭（清空加载错误缓存）。
  Future<void> close() async {
    _lastLoadErrors.clear();
  }

  /// LRU prune：超出 [capacity] 时丢弃最旧页（_rows 末尾）。
  Future<void> _prune() async {
    if (_rows.length <= capacity) return;
    final dropN = _rows.length - capacity;
    final removed = _rows.sublist(_rows.length - dropN);
    for (final row in removed) {
      await _deleteFiles(row.id);
    }
    _rows.removeRange(_rows.length - dropN, _rows.length);
    await _writeIndex(_rows);
  }

  /// 抽稀：丢弃与上一个保留点欧氏距离 < 3px 的点，始终保留每笔首尾点与
  /// 压力显著变化点（移植并扩展 Riddle `decimate`）。
  List<Stroke> _decimate(List<Stroke> strokes) {
    final out = <Stroke>[];
    for (final stroke in strokes) {
      final pts = stroke.points;
      if (pts.length <= 2) {
        out.add(stroke);
        continue;
      }
      final kept = <StrokePoint>[pts.first];
      var last = pts.first;
      for (var i = 1; i < pts.length - 1; i++) {
        final p = pts[i];
        final dx = p.x - last.x;
        final dy = p.y - last.y;
        final far = dx * dx + dy * dy >= _minPointDist2;
        final pressureShift =
            (p.pressure - last.pressure).abs() >= _minPressureDelta;
        if (far || pressureShift) {
          kept.add(p);
          last = p;
        }
      }
      kept.add(pts.last);
      out.add(Stroke(points: kept));
    }
    return out;
  }

  Future<void> _writeStrokes(String id, List<Stroke> strokes) async {
    final buffer = StringBuffer();
    for (final stroke in strokes) {
      for (final point in stroke.points) {
        final x = point.x.toStringAsFixed(2);
        final y = point.y.toStringAsFixed(2);
        final p = point.pressure.toStringAsFixed(2);
        final w = point.width.toStringAsFixed(2);
        buffer.write('$x,$y,${point.timestampUs},$p,$w,${point.tool.name};');
      }
      buffer.write('\n');
    }
    await _atomicWrite(_strokesFile(id), buffer.toString());
  }

  Future<List<Stroke>?> _readStrokes(String id) async {
    final file = _strokesFile(id);
    if (!file.existsSync()) return null;
    final lines = await file.readAsLines();
    final strokes = <Stroke>[];
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final pointParts = line.split(';');
      final points = <StrokePoint>[];
      for (final part in pointParts) {
        if (part.trim().isEmpty) continue;
        final values = part.split(',');
        if (values.length != 6) continue;
        points.add(
          StrokePoint(
            x: double.parse(values[0]),
            y: double.parse(values[1]),
            timestampUs: int.parse(values[2]),
            pressure: double.parse(values[3]),
            width: double.parse(values[4]),
            tool: InputTool.values.byName(values[5]),
          ),
        );
      }
      if (points.isNotEmpty) strokes.add(Stroke(points: points));
    }
    return strokes;
  }

  Future<void> _writeReply(String id, String reply) async {
    await _atomicWrite(_replyFile(id), reply);
  }

  Future<String?> _readReply(String id) async {
    final file = _replyFile(id);
    if (!file.existsSync()) return null;
    return file.readAsString();
  }

  Future<void> _writeSpirit(String id, List<SpiritStroke>? spirit) async {
    if (spirit == null || spirit.isEmpty) return;
    final buffer = StringBuffer();
    for (final stroke in spirit) {
      for (final point in stroke.points) {
        final x = point.x.toStringAsFixed(2);
        final y = point.y.toStringAsFixed(2);
        final w = stroke.width.toStringAsFixed(2);
        buffer.write('$x,$y,$w;');
      }
      buffer.write('\n');
    }
    await _atomicWrite(_spiritFile(id), buffer.toString());
  }

  Future<List<SpiritStroke>?> _readSpirit(String id) async {
    final file = _spiritFile(id);
    if (!file.existsSync()) return null;
    final lines = await file.readAsLines();
    final strokes = <SpiritStroke>[];
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final parts = line.split(';');
      final points = <SpiritPoint>[];
      var width = 3.0;
      for (final part in parts) {
        if (part.trim().isEmpty) continue;
        final values = part.split(',');
        if (values.length != 3) continue;
        final x = double.parse(values[0]);
        final y = double.parse(values[1]);
        points.add(SpiritPoint(x, y));
        width = double.parse(values[2]);
      }
      if (points.isNotEmpty) {
        strokes.add(SpiritStroke(points: points, width: width));
      }
    }
    return strokes;
  }

  Future<void> _writeIndex(List<_IndexRow> rows) async {
    final buffer = StringBuffer();
    for (final row in rows) {
      final id = row.id;
      final createdAt = row.createdAt.toIso8601String();
      final transcript = _escape(row.transcript);
      final summary = _escape(row.replySummary);
      buffer.write('$id\t$createdAt\t$transcript\t$summary\t$id\n');
    }
    await _atomicWrite(_indexFile, buffer.toString());
  }

  Future<void> _removeFromIndex(String id) async {
    await ensureLoaded();
    final before = _rows.length;
    _rows.removeWhere((r) => r.id == id);
    await _deleteFiles(id);
    if (_rows.length != before) await _writeIndex(_rows);
  }

  Future<void> _deleteFiles(String id) async {
    for (final file in [_strokesFile(id), _replyFile(id), _spiritFile(id)]) {
      if (file.existsSync()) await file.delete();
    }
  }

  Future<void> _atomicWrite(File file, String content) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(file.path);
  }

  String _dateGist(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
  }

  String _escape(String value) {
    return value
        .replaceAll(r'\', r'\\')
        .replaceAll('\t', r'\t')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r');
  }

  String _unescape(String value) {
    return value
        .replaceAll(r'\t', '\t')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\r', '\r')
        .replaceAll(r'\\', r'\');
  }
}

class _IndexRow {
  const _IndexRow({
    required this.id,
    required this.createdAt,
    required this.transcript,
    required this.replySummary,
  });

  final String id;
  final DateTime createdAt;
  final String transcript;
  final String replySummary;
}
