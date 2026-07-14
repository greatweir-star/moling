/// ScenarioOracleClient 有状态场景测试。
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

/// 快捷调用 commit。
Stream<OracleEvent> _commit(OracleClient c) =>
    c.commit(pngBase64: '', recentPages: _emptyPages, catalog: _emptyCatalog);

void main() {
  group('ScenarioOracleClient', () {
    test('normal 场景始终返回一句回复 + Transcript + Done', () async {
      final client = ScenarioOracleClient(scenario: 'normal');
      final e1 = await _collect(_commit(client));
      expect(e1.whereType<InkEvent>().single.text, '请先配置 AI 密钥以获取智能回复');
      expect(e1.whereType<TranscriptEvent>().single.text, contains('暂未接入'));
      expect(e1.whereType<DoneEvent>(), hasLength(1));
      final e2 = await _collect(_commit(client));
      expect(e2.whereType<InkEvent>().single.text, '请先配置 AI 密钥以获取智能回复');
    });

    test('interrupt 场景始终返回三句 A/B/C', () async {
      final client = ScenarioOracleClient(scenario: 'interrupt');
      final events = await _collect(_commit(client));
      final inks = events.whereType<InkEvent>().toList();
      expect(inks, hasLength(3));
      expect(inks[0].text, '句子A。');
      expect(inks[1].text, '句子B。');
      expect(inks[2].text, '句子C。');
      expect(events.whereType<DoneEvent>(), hasLength(1));
    });

    test('memory 首轮返回一句归档，次轮返回 ShowEvent + DoneEvent', () async {
      final client = ScenarioOracleClient(scenario: 'memory');
      final e1 = await _collect(_commit(client));
      expect(e1.whereType<InkEvent>().single.text, contains('雨'));
      expect(e1.whereType<DoneEvent>(), hasLength(1));
      expect(client.callCount, 1);

      final e2 = await _collect(_commit(client));
      expect(e2.whereType<ShowEvent>().single.memoryHint, '昨天的雨');
      expect(e2.whereType<DoneEvent>(), hasLength(1));
      expect(client.callCount, 2);
    });

    test('error 场景返回 ErrorEvent', () async {
      final client = ScenarioOracleClient(scenario: 'error');
      final events = await _collect(_commit(client));
      expect(events.whereType<ErrorEvent>().single.code, '500');
    });

    test('unknown 场景回退默认 normal', () async {
      final client = ScenarioOracleClient(scenario: 'unknown');
      final events = await _collect(_commit(client));
      expect(events.whereType<InkEvent>().single.text, '请先配置 AI 密钥以获取智能回复');
    });
  });
}
