# Android Debug APK Build Evidence

## 环境
- Flutter: 3.44.5 (Dart 3.12.2)
- Java: OpenJDK 17.0.19 (Homebrew)
- Android SDK: /Users/a1-6/.local/android-sdk
- NDK: 28.2.13676358
- Gradle: 9.1.0 / AGP 9.0.1
- 模拟器: sdk gphone64 arm64 (Android 14, API 34)

## 修复内容
1. **创建 `android/local.properties`**: 指定 sdk.dir 和 flutter.sdk 路径
2. **修复 `AndroidManifest.xml`**: MainActivity 类名从 `.MainActivity`（解析为 com.moling.app.MainActivity）改为 `dev.moling.moling_app.MainActivity`（与 Kotlin 源实际包名一致）
3. **配置 Aliyun Maven 镜像** (`~/.gradle/init.d/aliyun-mirrors.init.gradle`):
   解决 `relinker-1.4.5.aar` 等依赖从 repo.maven.apache.org 下载时的 TLS 握手失败问题
4. **JAVA_HOME 显式设置**: 系统默认 `/usr/bin/java` 无效；改用 Homebrew openjdk@17

## 构建命令
```bash
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/Users/a1-6/.local/android-sdk
export PATH="$JAVA_HOME/bin:$PATH"
cd app
flutter build apk --debug
# → ✓ Built build/app/outputs/flutter-apk/app-debug.apk
```

## APK 安装
```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
# → Success
```

## 应用启动
```bash
adb shell am start -n com.moling.app/dev.moling.moling_app.MainActivity
# → topResumedActivity=... com.moling.app/dev.moling.moling_app.MainActivity
# 进程 PID 5243 持续运行，无 FATAL/AndroidRuntime 错误
```

## 工件
- APK: app/build/app/outputs/flutter-apk/app-debug.apk (约 150 MB)
- 启动截图: app-launched.png
