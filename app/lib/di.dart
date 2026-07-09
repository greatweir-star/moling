import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/core/animation_director/animation_director.dart';
import 'package:moling_app/core/ink_engine/ink_engine.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/core/state_machine/session_state_machine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';

/// 全局 Provider 容器。
final ProviderContainer providerContainer = ProviderContainer();

/// 状态机 Provider。
final sessionStateMachineProvider = Provider<SessionStateMachine>(
  (ref) => SessionStateMachine(),
);

/// 书写引擎 Provider。
final inkEngineProvider = Provider<InkEngine>(
  (ref) => InkEngine(),
);

/// 合成引擎 Provider。
final scriptEngineProvider = Provider<ScriptEngine>(
  (ref) => const StubScriptEngine(),
);

/// 动画导演 Provider。
final animationDirectorProvider = Provider<AnimationDirector>(
  (ref) => const AnimationDirector(),
);

/// 记忆仓库 Provider。
final memoryRepositoryProvider = Provider<MemoryRepository>(
  (ref) => MemoryRepository(),
);

/// Oracle 客户端 Provider。
final oracleClientProvider = Provider<OracleClient>(
  (ref) => const OracleClient(),
);
