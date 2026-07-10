import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';

const List<OracleEvent> _fullSet = [
  InkEvent(text: '看，', lang: 'zh'),
  ShowEvent(memoryHint: '关于花园的那页'),
  TranscriptEvent(text: '今天写了花'),
  DoneEvent(usage: 3, pagesLeft: 41),
];

const List<OracleEvent> _withError = [
  ErrorEvent(code: 'quota_exceeded', reason: '没额度了'),
  DoneEvent(),
];

Stream<OracleEvent> _commit(MockOracleClient client) => client.commit(
      pngBase64: '',
      recentPages: const [],
      catalog: const [],
    );

void main() {
  group('MockOracleClient', () {
    test('全事件集回放（Ink+Show+Transcript+Done）', () async {
      const client = MockOracleClient(events: _fullSet);
      final got = await _commit(client).toList();
      expect(got, _fullSet);
    });

    test('可含 ErrorEvent', () async {
      const client = MockOracleClient(events: _withError);
      final got = await _commit(client).toList();
      expect(got, _withError);
    });

    test('连续 5 次 commit 输出稳定', () async {
      const client = MockOracleClient(events: _fullSet);
      for (var i = 0; i < 5; i++) {
        final got = await _commit(client).toList();
        expect(got, _fullSet, reason: '第 $i 次不一致');
      }
    });

    test('默认行为向后兼容（状态机测试依赖）', () async {
      const client = MockOracleClient();
      final got = await _commit(client).toList();
      expect(got, hasLength(2));
      expect(got[0], const InkEvent(text: '我听见你了。', lang: 'zh'));
      expect(got[1], const DoneEvent(usage: 0, pagesLeft: 100));
    });
  });
}
