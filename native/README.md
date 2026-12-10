# 原生代码

本目录只剩 Linux 桌面侧的 GTK / Speech Dispatcher 桥，Android 不再编译任何 C。

## 目录

- `linux/`：`fqapp_linux_bridge` 静态库（GTK 窗口与系统朗读），由 `linux/CMakeLists.txt`
  在桌面构建时链接进 runner。
- `tests/linux_tts_lifetime.cc`、`tests/linux_unwind.c`：上面那份桥的主机侧用例。

## 已删除的部分（2026-12-10）

- `crypto_core/`、`android/jni_bridge.c`、`third_party/tiny_aes/`：CENC MP4 流式解密库
  `libshortplay_crypto.so`。它只服务于在线短剧/有声的加密播放，随联网播放栈一起下线；
  对应的 `com.example.shortplay.CryptoNative`、`HttpBridge` 与 OkHttp 依赖已一并移除。
- `audio_tempo/`、`android/tempo_jni_bridge.c`、`third_party/kissfft/`：WSOLA 时伸缩库
  `libshortplay_tempo.so`（issue #129 的 ExoPlayer `AudioProcessor`），只被
  `SpeechTempoProcessor` / `WsolaProcessorChain` 调用，同样随播放器一起删除。
- `native/CMakeLists.txt`：原本是上面两个库的 Android 构建入口，Gradle 里的
  `externalNativeBuild` 也已一并移除。

APK 里保留的 `.so` 现在只有 Flutter 引擎、`libapp.so` 与插件带来的
`libdartjni.so`、`libdatastore_shared_counter.so`。NDK 仍固定在
`android/app/build.gradle.kts` 里，用于 strip 这些预编译库。
