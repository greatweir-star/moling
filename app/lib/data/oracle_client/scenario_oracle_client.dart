/// 有状态 Mock Oracle 客户端：按 commit 次数返回不同事件序列。
///
/// 用于 `MOLING_SCENARIO` 场景，特别是 memory 场景的首轮归档 → 次轮
/// ShowEvent + DoneEvent 的跨轮记忆唤回闭环。
library;

import 'dart:async';

import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';

/// 场景事件工厂：根据场景名和 commit 次数返回当次事件列表。
typedef ScenarioEventFactory =
    List<OracleEvent> Function(String scenario, int callCount);

/// 默认工厂：各场景的行为定义。
///
/// - normal: 始终一句回复 + Transcript + Done
/// - interrupt: 始终 A/B/C 三句 + Transcript + Done
/// - memory: 首轮一句归档，次轮 ShowEvent + DoneEvent
/// - error: 始终 ErrorEvent
List<OracleEvent> _defaultFactory(String scenario, int callCount) =>
    switch (scenario) {
      'interrupt' => const [
        InkEvent(text: '句子A。', lang: 'zh'),
        InkEvent(text: '句子B。', lang: 'zh'),
        InkEvent(text: '句子C。', lang: 'zh'),
        TranscriptEvent(text: '多句测试转写'),
        DoneEvent(usage: 0, pagesLeft: 100),
      ],
      'memory' when callCount == 1 => const [
        InkEvent(text: '昨天的雨下了一整天', lang: 'zh'),
        TranscriptEvent(text: '昨天的雨下了一整天'),
        DoneEvent(usage: 0, pagesLeft: 100),
      ],
      'memory' => const [
        ShowEvent(memoryHint: '昨天的雨'),
        DoneEvent(usage: 0, pagesLeft: 100),
      ],
      'error' => const [ErrorEvent(code: '500', reason: '服务暂不可用')],
      _ => const [
        InkEvent(text: '请先配置 AI 密钥以获取智能回复', lang: 'zh'),
        TranscriptEvent(text: '本页文字暂未接入真实识别'),
        DoneEvent(usage: 0, pagesLeft: 100),
      ],
    };

/// 有状态 Mock Oracle 客户端。
///
/// 通过 [ScenarioEventFactory] 按 commit 次数选择事件序列，实现跨轮
/// 场景（如 memory 首轮归档 → 次轮 ShowEvent + DoneEvent）。
class ScenarioOracleClient implements OracleClient {
  /// 创建客户端。
  ScenarioOracleClient({
    required this.scenario,
    this.factory = _defaultFactory,
  });

  /// 场景名（normal / interrupt / memory / error）。
  final String scenario;

  /// 事件工厂。
  final ScenarioEventFactory factory;

  int _callCount = 0;

  @override
  Stream<OracleEvent> commit({
    required String pngBase64,
    required List<MemoryPage> recentPages,
    required List<MemoryCatalogItem> catalog,
    String? locale,
    String? authToken,
  }) async* {
    _callCount++;
    for (final event in factory(scenario, _callCount)) {
      yield event;
    }
  }

  /// 已执行的 commit 次数（供测试断言）。
  int get callCount => _callCount;
}
