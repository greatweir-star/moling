import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';
import 'package:moling_app/data/oracle_client/stream_parser.dart';

MemoryCatalogItem _cat(int n, String summary, [String pageId = 'p']) =>
    MemoryCatalogItem(
      number: n,
      dateGist: '2026-07-0$n',
      summary: summary,
      pageId: pageId,
    );

/// 把 SSE 文本切成字节块流（可指定位点拆分，用于测试分块边界）。
Stream<List<int>> _bytes(String sse, {int? splitAt}) {
  final all = utf8.encode(sse);
  if (splitAt == null) { return Stream.value(all); }
  return Stream.fromIterable([
    all.sublist(0, splitAt),
    all.sublist(splitAt),
  ]);
}

void main() {
  group('StreamParser 语义（移植自 oracle.rs）', () {
    test('散文按句切分并在 ⁂ 后提取转写', () {
      final p = StreamParser();
      expect(p.advance('Hello', done: false), isEmpty);
      expect(
        p.advance('Hello. Who wri', done: false),
        [const InkEvent(text: 'Hello.', lang: 'zh')],
      );
      const full = 'Hello. Who writes to me? ⁂ it rained all night';
      expect(
        p.advance(full, done: true),
        const [
          InkEvent(text: 'Who writes to me?', lang: 'zh'),
          TranscriptEvent(text: 'it rained all night'),
        ],
      );
    });

    test('⟦show:N⟧ 指令路由（含收集中/收齐）', () {
      final p = StreamParser(
        catalog: [_cat(1, 'a'), _cat(2, 'b'), _cat(3, 'c')],
      );
      expect(p.advance('⟦sho', done: false), isEmpty);
      expect(
        p.advance('⟦show:2⟧', done: false),
        [const ShowEvent(memoryHint: 'b')],
      );
    });

    test('⟦show:N⟧ 容忍空白与大小写', () {
      final p = StreamParser(catalog: [_cat(1, 'garden')]);
      expect(
        p.advance('  ⟦Show: 1⟧', done: true),
        [const ShowEvent(memoryHint: 'garden')],
      );
    });

    test('⟦show:N⟧ 越界为错误', () {
      final p = StreamParser(catalog: [_cat(1, 'garden')]);
      final ev = p.advance('⟦show:7⟧', done: true);
      expect(ev, hasLength(1));
      expect(ev.first, isA<ErrorEvent>());
    });

    test('空回复为错误', () {
      final p = StreamParser();
      final ev = p.advance('', done: true);
      expect(ev.first, isA<ErrorEvent>());
    });

    test('无 ⁂ 也能 flush 散文', () {
      final p = StreamParser();
      expect(
        p.advance('A reply without postscript', done: true),
        const [InkEvent(text: 'A reply without postscript', lang: 'zh')],
      );
    });

    test('LEAD 指令 conjure 且独占正文', () {
      final p = StreamParser(catalog: [_cat(1, 'a'), _cat(2, 'rain')]);
      const full = '⟦show:2⟧\n⁂ show me the rain';
      expect(
        p.advance(full, done: true),
        const [
          ShowEvent(memoryHint: 'rain'),
          TranscriptEvent(text: 'show me the rain'),
        ],
      );
    });

    test('散文后的指令被剥离而非书写', () {
      final p = StreamParser(catalog: [_cat(1, 'a'), _cat(2, 'rain')]);
      const full = 'Of course, let me show you. ⟦show:2⟧\n⁂ show me the rain';
      final ev = p.advance(full, done: true);
      expect(
        ev,
        const [
          InkEvent(text: 'Of course, let me show you.', lang: 'zh'),
          TranscriptEvent(text: 'show me the rain'),
        ],
      );
      expect(
        ev.any((e) => e is InkEvent && e.text.contains('⟦')),
        isFalse,
      );
    });

    test('stripDirectives 移除指令片段', () {
      expect(stripDirectives('a ⟦show:1⟧ b'), 'a b');
      expect(stripDirectives('plain text'), 'plain text');
      expect(stripDirectives('tail ⟦show:2'), 'tail');
    });
  });

  group('OpenAI delta 提取', () {
    test('提取 content，role-only delta 返回 null', () {
      const line = '{"choices":[{"delta":{"content":"Hello"},"index":0}]}';
      expect(sseDeltaContent(line), 'Hello');
      const role = '{"choices":[{"delta":{"role":"assistant"},"index":0}]}';
      expect(sseDeltaContent(role), isNull);
    });

    test('解码转义与 unicode', () {
      const line = '{"choices":[{"delta":{"content":"Déjà vu — oui"}}]}';
      expect(sseDeltaContent(line), 'Déjà vu — oui');
      const nl = r'{"choices":[{"delta":{"content":"line\nbreak"}}]}';
      expect(sseDeltaContent(nl), 'line\nbreak');
    });
  });

  group('StreamParser.parse 原生墨灵 SSE', () {
    test('完整五事件序列（ink/show/transcript/done）', () async {
      const sse = '''
event: ink
data: {"text":"我听见你了。","lang":"zh"}

event: show
data: {"memory_hint":"关于花园的那页"}

event: transcript
data: {"text":"今天下了一场雨"}

event: done
data: {"usage":{"pages_left":42}}

''';
      final events = await StreamParser().parse(_bytes(sse)).toList();
      expect(events, hasLength(4));
      expect(events[0], const InkEvent(text: '我听见你了。', lang: 'zh'));
      expect(events[1], const ShowEvent(memoryHint: '关于花园的那页'));
      expect(events[2], const TranscriptEvent(text: '今天下了一场雨'));
      final done = events[3] as DoneEvent;
      expect(done.pagesLeft, 42);
    });

    test('error 事件带 code/reason', () async {
      const sse =
          'event: error\ndata: {"code":"quota_exceeded","reason":"没额度了"}\n\n';
      final events = await StreamParser().parse(_bytes(sse)).toList();
      expect(events, [
        const ErrorEvent(code: 'quota_exceeded', reason: '没额度了'),
      ]);
    });

    test('畸形 SSE（非法 JSON data）降级为 ErrorEvent', () async {
      const sse = 'event: ink\ndata: not-json\n\n';
      final events = await StreamParser().parse(_bytes(sse)).toList();
      expect(events, hasLength(1));
      expect(events.first, isA<ErrorEvent>());
    });

    test('空/缺 data（有 event 无 data）降级为 ErrorEvent', () async {
      const sse = 'event: ink\n\n';
      final events = await StreamParser().parse(_bytes(sse)).toList();
      expect(events, hasLength(1));
      expect(events.first, isA<ErrorEvent>());
    });

    test('乱序事件（done 先于 ink）按到达顺序透传', () async {
      const sse = '''
event: done
data: {"usage":{"pages_left":1}}

event: ink
data: {"text":"迟到的回复","lang":"zh"}

''';
      final events = await StreamParser().parse(_bytes(sse)).toList();
      expect(events, hasLength(2));
      expect(events[0], isA<DoneEvent>());
      expect(events[1], const InkEvent(text: '迟到的回复', lang: 'zh'));
    });

    test('半截 UTF-8 跨分块恢复', () async {
      // '你' = [0xE4,0xBD,0xA0]，在字节 1 处切断。
      const sse = 'event: ink\ndata: {"text":"你","lang":"zh"}\n\n';
      final bytes = utf8.encode(sse);
      final split = bytes.indexOf(0xBD); // 处于多字节序列中间
      final events = await StreamParser()
          .parse(
            Stream.fromIterable(
              [bytes.sublist(0, split), bytes.sublist(split)],
            ),
          )
          .toList();
      expect(events, [const InkEvent(text: '你', lang: 'zh')]);
    });

    test('行被分块切断也能正确重组', () async {
      const sse = 'event: ink\ndata: {"text":"跨块行","lang":"zh"}\n\n';
      final all = utf8.encode(sse);
      final middle = all.length ~/ 2;
      final events =
          await StreamParser().parse(_bytes(sse, splitAt: middle)).toList();
      expect(events, [const InkEvent(text: '跨块行', lang: 'zh')]);
    });
  });

  group('StreamParser.parse OpenAI 兼容流', () {
    test('delta 累积 + 按句切分 + [DONE] 收尾补 Done', () async {
      const sse = '''
data: {"choices":[{"delta":{"content":"你好"}}]}

data: {"choices":[{"delta":{"content":"世界。"}}]}

data: {"choices":[{"delta":{"content":" 今天好吗？"}}]}

data: [DONE]

''';
      final events = await StreamParser().parse(_bytes(sse)).toList();
      expect(events, hasLength(3));
      expect(events[0], const InkEvent(text: '你好世界。', lang: 'zh'));
      expect(events[1], const InkEvent(text: '今天好吗？', lang: 'zh'));
      expect(events[2], const DoneEvent());
    });

    test('role-only delta 被跳过', () async {
      const sse = '''
data: {"choices":[{"delta":{"role":"assistant"}}]}

data: {"choices":[{"delta":{"content":"在的。"}}]}

data: [DONE]

''';
      final events = await StreamParser().parse(_bytes(sse)).toList();
      expect(events, const [InkEvent(text: '在的。', lang: 'zh'), DoneEvent()]);
    });
  });
}
