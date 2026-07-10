import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';

void main() {
  group('OracleClient contract', () {
    test('InkEvent carries lang', () {
      const event = InkEvent(text: '你好', lang: 'zh');
      expect(event.lang, 'zh');
    });

    test('DoneEvent carries usage and pagesLeft', () {
      const event = DoneEvent(usage: 10, pagesLeft: 5);
      expect(event.usage, 10);
      expect(event.pagesLeft, 5);
    });

    test('ErrorEvent carries code and reason', () {
      const event = ErrorEvent(code: 'TIMEOUT', reason: 'timed out');
      expect(event.code, 'TIMEOUT');
      expect(event.reason, 'timed out');
    });

    test('ShowEvent carries memoryHint', () {
      const event = ShowEvent(memoryHint: 'garden');
      expect(event.memoryHint, 'garden');
    });

    test('MockOracleClient emits InkEvent with lang and DoneEvent', () async {
      const client = MockOracleClient();
      final events = await client
          .commit(pngBase64: '', recentPages: [], catalog: [])
          .toList();
      expect(events.length, 2);
      expect(events[0], isA<InkEvent>());
      expect((events[0] as InkEvent).lang, 'zh');
      expect(events[1], isA<DoneEvent>());
      expect((events[1] as DoneEvent).pagesLeft, 100);
    });

    test('Proxy and Direct clients exist and implement OracleClient', () {
      const config = OracleConfig(
        baseUrl: 'https://example.com',
        apiKey: 'test',
        model: 'model',
      );
      expect(const ProxyOracleClient(config: config), isA<OracleClient>());
      expect(
        const DirectOpenAiOracleClient(config: config),
        isA<OracleClient>(),
      );
    });
  });
}
