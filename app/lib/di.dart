import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/core/ink_engine/ink_engine.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:path_provider/path_provider.dart';

/// 全局依赖注入桶。
final inkEngineProvider = Provider<InkEngine>(
  (ref) => InkEngine(),
);

/// Oracle 客户端（P1 先用 mock）。
final oracleClientProvider = Provider<OracleClient>(
  (ref) => const MockOracleClient(),
);

/// 手写合成引擎（P1 先用 stub）。
final scriptEngineProvider = Provider<ScriptEngine>(
  (ref) => const StubScriptEngine(),
);

/// 本地记忆仓库。
final memoryRepoProvider = FutureProvider<MemoryRepository>(
  (ref) async {
    final dir = await getApplicationDocumentsDirectory();
    final memoryDir = Directory('${dir.path}/moling_memory');
    return MemoryRepository(directory: memoryDir);
  },
);
