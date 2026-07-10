/// 纯 Dart 的 SSE / 文本流解析器，把「墨灵契约」与「OpenAI 兼容流」统一成
/// [OracleEvent]。
///
/// 设计来源：[references/Riddle/riddle/src/oracle.rs] 的 `StreamParser` 语义
/// （show 指令路由、按句切分、⁂ 转写提取），并补上原生墨灵 SSE 五事件解析、
/// 半截 UTF-8 恢复、畸形行与乱序事件的鲁棒处理。本文件不依赖 Flutter。
library;

import 'dart:async';
import 'dart:convert';

import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';

/// 转写后缀哨兵 `⁂`（U+2042）。
const String kSentinel = '⁂';

/// conjuring 指令左括号 `⟦`（U+27E6）。
const String kShowOpen = '⟦';

/// conjuring 指令右括号 `⟧`（U+27E7）。
const String kShowClose = '⟧';

/// 逐行增量解析器：把模型「到目前为止的完整回复文本」路由为墨灵事件。
///
/// 直接移植自 oracle.rs：在 [advance] 中累积全文，按句切分输出 [InkEvent]、
/// 检测并路由 `⟦show:N⟧` 为 [ShowEvent]、在 `⁂` 后提取 [TranscriptEvent]。
/// [catalog] 用于把指令中的目录编号 N 解析为本地的记忆 hint。
class StreamParser {
  /// 创建解析器。
  StreamParser({
    this.catalog = const [],
    this.lang = 'zh',
  });

  /// 记忆目录（newest-first，编号 1-based），`⟦show:N⟧` 中的 N 即其下标 + 1。
  final List<MemoryCatalogItem> catalog;

  /// 输出 [InkEvent] 时的语言标签（OpenAI 直连模式下无显式 lang）。
  final String lang;

  int _delivered = 0;
  int? _sentinel;
  bool _routeChecked = false;
  bool _emittedAny = false;

  /// 喂入到目前为止的完整累积文本；[done] 为 true 表示流结束，做尾段 flush。
  ///
  /// 返回本批次新增的 [OracleEvent]。解析错误以 [ErrorEvent] 形式返回
  /// （对齐 oracle.rs 的 `Result<Event, String>`）。
  List<OracleEvent> advance(String full, {required bool done}) {
    final out = <OracleEvent>[];

    _sentinel ??= full.indexOf(kSentinel);
    // indexOf 在未找到时返回 -1；归一化为 null，使下面的 `?? full.length` 生效，
    // 否则 effective 会变成 -1，导致 full.substring(_delivered, -1) 抛 RangeError。
    if (_sentinel != null && _sentinel! < 0) _sentinel = null;
    // 回复正文是 ⁂ 转写后缀之前的所有内容。
    final effective = _sentinel ?? full.length;

    // 路由：本回复是 conjuring 指令（⟦show:N⟧）还是普通散文？
    // 仅当指令 LEAD 回复时才采纳（已输出的散文无法撤回），与 oracle.rs 一致。
    if (!_routeChecked) {
      final lead = full.substring(_delivered, effective).trimLeft();
      if (lead.startsWith(kShowOpen)) {
        final closeRel = lead.indexOf(kShowClose);
        if (closeRel < 0) {
          // 指令尚未收齐：没结束就先不决策。
          if (!done) { return out; }
          out.add(const ErrorEvent(
            code: 'protocol',
            reason: '未完成的 conjuring 指令',
          ));
          return out;
        }
        final inner = lead.substring(kShowOpen.length, closeRel);
        final n = _parseShowNumber(inner);
        _routeChecked = true;
        _emittedAny = true;
        _delivered = effective; // 指令独占整段正文
        if (n != null && n >= 1 && n <= catalog.length) {
          // 把编号解析为可被记忆仓库检索的 hint（用目录摘要）。
          out.add(ShowEvent(memoryHint: catalog[n - 1].summary));
        } else {
          out.add(ErrorEvent(
            code: 'memory_lost',
            reason: 'the diary lost that page ($inner)',
          ));
        }
      } else if (lead.isEmpty) {
        // 目前只有空白：继续等，除非已经结束。
        if (!done) { return out; }
        _routeChecked = true;
      } else {
        // 散文 LEAD：普通回复。
        _routeChecked = true;
      }
    }

    // 按句切分散文，绝不越过 ⁂ 转写后缀。
    // 出现在散文之后的散落指令（模型失常）在此被剥离，绝不原样书写。
    if (_delivered < effective) {
      final cut = _sentenceCut(full, _delivered, effective);
      if (cut != null) {
        final chunk = stripDirectives(_clean(full.substring(_delivered, cut)));
        if (chunk.isNotEmpty) {
          _emittedAny = true;
          out.add(InkEvent(text: chunk, lang: lang));
        }
        _delivered = cut;
      }
    }

    if (done) {
      if (_delivered < effective) {
        final rest = stripDirectives(
          _clean(full.substring(_delivered, effective).trim()),
        );
        if (rest.isNotEmpty) {
          _emittedAny = true;
          out.add(InkEvent(text: rest, lang: lang));
        }
        _delivered = effective;
      }
      if (_sentinel != null) {
        final t = full.substring(_sentinel! + kSentinel.length).trim();
        if (t.isNotEmpty) {
          out.add(TranscriptEvent(text: t));
        }
      }
      if (!_emittedAny) {
        out.add(const ErrorEvent(code: 'empty_reply', reason: 'empty reply'));
      }
    }
    return out;
  }

  /// 消费原始 SSE 字节流，输出 [OracleEvent]。
  ///
  /// - 原生墨灵 SSE（`event: ink|show|transcript|done|error`）逐块映射。
  /// - OpenAI 兼容 SSE（`data: {"choices":[{"delta":{"content":...}}]}`）累积
  ///   delta 后再喂给 [advance] 按句切分；`[DONE]` 触发收尾并补一个 [DoneEvent]。
  /// - 半截 UTF-8 由 `Utf8Decoder(allowMalformed: true)` 在分块边界处恢复；
  ///   畸形行 / 空或缺失 data 被降级或转 [ErrorEvent]；乱序事件按到达顺序透传。
  Stream<OracleEvent> parse(Stream<List<int>> rawBytes) async* {
    final lines = rawBytes
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());

    String? pendingEvent;
    final pendingData = StringBuffer();
    var sawData = false;
    // OpenAI 直连模式的累积缓冲与收尾标记。
    final openAiBuf = StringBuffer();
    var openAiMode = false;
    var openAiFlushed = false;

    List<OracleEvent> processBlock() {
      if (!sawData && pendingEvent == null) { return const []; }
      final data = pendingData.toString();
      if (pendingEvent != null) {
        return _dispatchNative(pendingEvent, data);
      }
      final trimmed = data.trim();
      if (trimmed == '[DONE]') {
        // OpenAI 流结束：flush 语义解析并补 done。
        openAiMode = true;
        openAiFlushed = true;
        final events = advance(openAiBuf.toString(), done: true);
        return [...events, const DoneEvent()];
      }
      if (_looksLikeOpenAi(data)) {
        openAiMode = true;
        final frag = sseDeltaContent(data);
        if (frag != null && frag.isNotEmpty) {
          openAiBuf.write(frag);
          return advance(openAiBuf.toString(), done: false);
        }
        return const [];
      }
      // 无 event 且无法识别为 OpenAI 的 data-only 块：忽略。
      return const [];
    }

    await for (final line in lines) {
      if (line.isEmpty) {
        // 空行 = 块边界。
        yield* Stream.fromIterable(processBlock());
        pendingEvent = null;
        pendingData.clear();
        sawData = false;
      } else if (line.startsWith(':')) {
        // SSE 注释行，忽略。
      } else if (line.startsWith('event:')) {
        pendingEvent = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        if (sawData) { pendingData.write('\n'); } // 多 data 行用 \n 拼接
        pendingData.write(line.substring(5).trim());
        sawData = true;
      }
      // 其它前缀（未知字段）忽略。
    }
    // 收尾：处理缺少尾随空行的最后一块。
    yield* Stream.fromIterable(processBlock());
    // 若 OpenAI 模式且未收到 [DONE]，按流结束 flush。
    if (openAiMode && !openAiFlushed) {
      yield* Stream.fromIterable(advance(openAiBuf.toString(), done: true));
      yield const DoneEvent();
    }
  }

  List<OracleEvent> _dispatchNative(String event, String data) {
    final json = _tryJson(data);
    switch (event) {
      case 'ink':
        final text = json?['text'];
        if (text == null) {
          return const [
            ErrorEvent(code: 'protocol', reason: 'ink 事件缺少 text 字段'),
          ];
        }
        final langVal = json?['lang'];
        return [
          InkEvent(
            text: text.toString(),
            lang: langVal is String ? langVal : 'zh',
          ),
        ];
      case 'show':
        final hint = json?['memory_hint'];
        if (hint == null) {
          return const [
            ErrorEvent(code: 'protocol', reason: 'show 事件缺少 memory_hint 字段'),
          ];
        }
        return [ShowEvent(memoryHint: hint.toString())];
      case 'transcript':
        final text = json?['text'];
        return [TranscriptEvent(text: text?.toString() ?? '')];
      case 'done':
        int? usage;
        int? pagesLeft;
        final u = json?['usage'];
        if (u is int) {
          usage = u;
        } else if (u is Map) {
          // 契约：{"usage": {"pages_left": 42}}
          final pl = u['pages_left'];
          if (pl is int) { pagesLeft = pl; }
        }
        return [DoneEvent(usage: usage, pagesLeft: pagesLeft)];
      case 'error':
        final code = json?['code'];
        final reason = json?['reason'];
        return [
          ErrorEvent(
            code: code is String ? code : 'unknown',
            reason: reason is String ? reason : 'unknown error',
          ),
        ];
      default:
        // 未知事件名：忽略。
        return const [];
    }
  }
}

/// 解析 `⟦show:N⟧` 内层为目录编号；失败返回 null。
int? _parseShowNumber(String inner) {
  var s = inner.toLowerCase();
  if (!s.startsWith('show')) { return null; }
  s = s.substring('show'.length);
  while (s.startsWith(':') || s.startsWith(' ')) {
    s = s.substring(1);
  }
  s = s.trim();
  return int.tryParse(s);
}

/// 去除首尾空白与包裹的引号（对齐 oracle.rs `clean`）。
String _clean(String s) {
  var t = s.trim();
  if (t.startsWith('"')) t = t.substring(1);
  if (t.endsWith('"')) t = t.substring(0, t.length - 1);
  return t;
}

/// 剥离任何 `⟦…⟧` 指令片段，使失常模型不会把指令原样书写（对齐 oracle.rs）。
///
/// 公开以便单元测试覆盖（见 oracle.rs 的 `strip_directives_removes_spans`）。
String stripDirectives(String s) {
  if (!s.contains(kShowOpen)) return s;
  final out = StringBuffer();
  var rest = s;
  while (rest.contains(kShowOpen)) {
    final open = rest.indexOf(kShowOpen);
    out.write(rest.substring(0, open));
    final after = rest.substring(open);
    final close = after.indexOf(kShowClose);
    if (close < 0) {
      rest = '';
      break;
    }
    rest = after.substring(close + kShowClose.length);
  }
  out.write(rest);
  return out
      .toString()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .join(' ');
}

/// 返回 [text] 在 [from],[effective]) 区间内最后一个完整句号的绝对下标
/// （句号后接空白或文末；句长不足 4 字符不值得提前投递）。无则 null。
int? _sentenceCut(String text, int from, int effective) {
  final tail = text.substring(from, effective);
  int? cut;
  var cuIndex = 0;
  for (final rune in tail.runes) {
    final ch = String.fromCharCode(rune);
    if (ch == '.' || ch == '!' || ch == '?' || ch == '…' ||
        ch == '。' || ch == '！' || ch == '？') {
      final endCu = cuIndex + ch.length;
      final nextIsEnd = endCu >= tail.length;
      final nextIsSpace = !nextIsEnd && _isWhitespace(tail.codeUnitAt(endCu));
      if ((nextIsEnd || nextIsSpace) && endCu >= 4) {
        cut = from + endCu;
      }
    }
    cuIndex += ch.length;
  }
  return cut;
}

bool _isWhitespace(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0a ||
    codeUnit == 0x0d;

/// 从一段 OpenAI SSE `data:` JSON 中提取 `choices[0].delta.content`。
///
/// 轻量字段扫描，避免每次 delta 都做完整 JSON 解析（对齐 oracle.rs）。
/// 公开以便单元测试覆盖（见 oracle.rs 的 `sse_delta_extraction`）。
String? sseDeltaContent(String s) {
  final d = s.indexOf('"delta"');
  if (d < 0) { return null; }
  return _jsonStringField(s.substring(d), 'content');
}

/// 提取 JSON 字符串字段值（首个匹配，处理转义与 \uXXXX）。
String? _jsonStringField(String s, String key) {
  final pat = '"$key":"';
  final start = s.indexOf(pat);
  if (start < 0) { return null; }
  final sb = StringBuffer();
  var i = start + pat.length;
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (c == 0x5c) {
      // '\'
      if (i + 1 >= s.length) { break; }
      final n = s.codeUnitAt(i + 1);
      if (n == 0x75) {
        // \uXXXX
        final hexEnd = (i + 6).clamp(0, s.length);
        final hex = s.substring(i + 2, hexEnd);
        final code = int.tryParse(hex, radix: 16);
        if (code != null) sb.write(String.fromCharCode(code));
        i += 6;
        continue;
      }
      sb.write(_escapeReplacement(n));
      i += 2;
      continue;
    }
    if (c == 0x22) { break; } //  closing quote
    sb.writeCharCode(c);
    i += 1;
  }
  return sb.toString();
}

bool _looksLikeOpenAi(String data) =>
    data.contains('"delta"') || data.contains('"choices"');

/// JSON 反斜杠转义的简单替换（\uXXXX 已在调用处单独处理）。
String _escapeReplacement(int n) {
  switch (n) {
    case 0x6e: // n
      return '\n';
    case 0x74: // t
      return '\t';
    case 0x72: // r
      return '\r';
    case 0x22: // "
      return '"';
    case 0x5c: // \
      return r'\';
    case 0x2f: // /
      return '/';
    default:
      return String.fromCharCode(n);
  }
}

Map<String, dynamic>? _tryJson(String s) {
  try {
    final v = jsonDecode(s);
    return v is Map<String, dynamic> ? v : null;
  } on Object {
    return null;
  }
}
