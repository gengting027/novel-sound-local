# 构建与维护脚本

本项目只交付 Android APK。除单独注明外，命令从仓库根目录执行；脚本路径被 CI 或 Gradle 引用，调整位置时同步更新调用方。

| 脚本 | 用途 | 依赖与输出 |
| --- | --- | --- |
| format_all.sh / format_all.ps1 | 格式化 Dart 与 `scripts/` 中的 JavaScript，支持只检查与按改动范围执行 | Git、Node.js 22+、Dart、锁定的 Prettier |
| verify_android_apk.py | 检查 APK 签名、原生库、版本、资源及 16 KiB 对齐；按 `FORBIDDEN_*` 拒绝已删除的死重条目（转码器 `.so`、BouncyCastle Picnic 查找表、联网栈遗留美术资源） | Python 3、Android Build-Tools；报告目录由参数指定 |
| check_native_alignment.cjs | 检查一个或多个 ELF 库（ARM64/ARM）的 LOAD 段对齐 | Node.js；只读指定 `.so` |
| check_line_budget.sh | 源码行数报告，无上限、不阻塞 CI | Bash、Python 3、Git |
| generate_app_icons.py | 从品牌源图生成 Android 图标及应用 Logo | Python 3、Pillow ≥ 9.1 |
| make_test_media.py | 用 ffmpeg 内置信号源合成测试媒体夹具 | Python 3、ffmpeg/ffprobe；输出到 `build/test-media/` |
| verify_audio_cenc.cjs | 检查播放响应与加密 AAC 样本（在线诊断） | Node.js |

## 统一代码格式

首次安装运行 `npm ci --ignore-scripts`，并执行 `flutter pub get --enforce-lockfile`，让 Dart 格式器读到与包一致的语言版本。CI 固定 Flutter 3.50.0 / Dart 3.14.0 与 Node.js 22；Prettier 3.10.0 由 `package.json` / `package-lock.json` 锁定。
