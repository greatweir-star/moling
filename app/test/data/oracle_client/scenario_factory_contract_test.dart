/// ScenarioOracleClient 自定义工厂契约测试。
///
/// 验证注入自定义 [ScenarioEventFactory] 时，client 能正确传递 scenario
/// 与递增的 callCount，且两次 commit 的事件流互不干扰。
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';
import 'package:moling_app/data/oracle_client/scenario_oracle_client.dart';

/// 收集事件流。
Future<List<OracleEvent>> _collect(Stream<OracleEvent> stream) async {
  final events = <OracleEvent>[];
  await for (final e in stream) {
    events.add(e);
  }
  return events;
}

/// 空列表用于 commit 调用。
const _emptyPages = <MemoryPage>[];
const _emptyCatalog = <MemoryCatalogItem>[];

void main() {
  test('自定义工厂两次收到同一 scenario，callCount 依次为 1、2，事件文本不同且顺序正确', () async {
    // 记录工厂每次收到的 scenario 与 callCount。
    final receivedScenarios = <String>[];
    final receivedCallCounts = <int>[];

    // 自定义工厂：第 1 次返回 'first'，第 2 次返回 'second'。
    List<OracleEvent> factory(String scenario, int callCount) {
      receivedScenarios.add(scenario);
      receivedCallCounts.add(callCount);
      return [
        InkEvent(
          text: callCount == 1 ? 'first' : 'second',
          lang: 'zh',
        ),
        const DoneEvent(usage: 0, pagesLeft: 100),
      ];
    }

    final client = ScenarioOracleClient(
      scenario: 'contract',
      factory: factory,
    );

    // 第一次 commit。
    final events1 = await _collect(
      client.commit(
        pngBase64: '',
        recentPages: _emptyPages,
        catalog: _emptyCatalog,
      ),
    );
    // 第二次 commit（同一 client 实例）。
    final events2 = await _collect(
      client.commit(
        pngBase64: '',
        recentPages: _emptyPages,
        catalog: _emptyCatalog,
      ),
    );

    // 工厂两次都收到同一个 scenario。
    expect(receivedScenarios, ['contract', 'contract']);

    // 工厂收到的 callCount 依次为 1、2。
    expect(receivedCallCounts, [1, 2]);

    // 两次事件文本不同且顺序正确。
    final ink1 = events1.whereType<InkEvent>().single;
    final ink2 = events2.whereType<InkEvent>().single;
    expect(ink1.text, 'first');
    expect(ink2.text, 'second');
    expect(ink1.text, isNot(equals(ink2.text)));

    // client.callCount 最终为 2。
    expect(client.callCount, 2);
  });
}
