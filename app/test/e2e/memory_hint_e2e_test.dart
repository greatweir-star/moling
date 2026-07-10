import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/state_machine/ink_bounds.dart';
import 'package:moling_app/core/state_machine/session_state_machine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';

/// T1.6 memory_hint 端到端联调（T1.5 修复后补齐）。
///
/// 链路：状态机 thinking 收到 `MemoryHintReceived` → 发出 `ResolveMemoryHint`
/// → presentation 层用 hint 调 `MemoryRepository.search` 取 newest-first top1
/// → 把 pageId 以 `MemoryHintResolved` 回灌状态机 → 进入 `conjuring` +
/// `ShowMemoryPage`。本测试不依赖设备/字体，纯 Dart 串联 T1.3 状态机与 T1.6 仓库。
const _b = InkBounds(left: 0, top: 0, right: 100, bottom: 50);

MemoryPage _page(
  String id, {
  required String transcript,
  required String reply,
  DateTime? createdAt,
}) =>
    MemoryPage(
      id: id,
      createdAt: createdAt ?? DateTime.utc(2024),
      transcript: transcript,
      reply: reply,
      strokes: const [],
    );

void main() {
  group('memory_hint 端到端联调', () {
    late Directory dir;
    late MemoryRepository repo;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('moling_e2e_');
      repo = MemoryRepository(directory: dir);
    });

    tearDown(() async {
      await repo.close();
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });

    test('ShowEvent(memoryHint) → MemoryRepository.search → MemoryHintResolved',
        () async {
      // 1. 预置本地记忆：一页命中、一页不命中；命中页更新（newest-first 取它）。
      await repo.append(_page(
        'old',
        transcript: '无关的旧记忆',
        reply: '嗯',
        createdAt: DateTime.utc(2024),
      ));
      await repo.append(_page(
        'garden-page',
        transcript: '今天在 garden 种了花',
        reply: '愿你记得这片 garden 的春天',
        createdAt: DateTime.utc(2024, 6),
      ));

      // 2. 驱动状态机到 thinking（一轮正常饮墨后的思考态）。
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b)); // listening -> drinking
      sm.send(const DrinkStageDone()); // drinking -> thinking
      expect(sm.state, SessionState.thinking);

      // 3. 上游发来 memory_hint：状态机只发 ResolveMemoryHint，仍留 thinking。
      final resolveCmds = sm.send(const MemoryHintReceived('garden'));
      expect(sm.state, SessionState.thinking);
      expect(resolveCmds, [isA<ResolveMemoryHint>()]);
      expect(
        (resolveCmds.single as ResolveMemoryHint).hint,
        'garden',
      );

      // 4. presentation 层用 hint 检索本地记忆（newest-first top1）。
      final pages = await repo.search('garden');
      expect(pages, isNotEmpty);
      expect(pages.first.id, 'garden-page'); // 更新页排前
      // 不命中页不被带回。
      expect(pages.where((p) => p.id == 'old'), isEmpty);

      // 5. 回灌 pageId → 进入 conjuring + ShowMemoryPage(pageId)。
      final pageId = pages.first.id;
      final conjureCmds = sm.send(MemoryHintResolved(pageId));
      expect(sm.state, SessionState.conjuring);
      expect(conjureCmds, [
        isA<SavePageSnapshot>(),
        isA<ShowMemoryPage>(),
      ]);
      expect((conjureCmds.last as ShowMemoryPage).pageId, pageId);
    });

    test('search 未命中时回灌空 pageId 仍安全（不崩溃）', () async {
      // 仓库为空：search 返回空，presentation 层不应回灌非法 pageId。
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      sm.send(const MemoryHintReceived('不存在的内容'));
      final pages = await repo.search('不存在的内容');
      expect(pages, isEmpty);
      // 未命中：状态机停留在 thinking，不进入 conjuring（由 presentation 层决定不回灌）。
      expect(sm.state, SessionState.thinking);
    });
  });
}
