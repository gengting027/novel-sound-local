import 'package:flutter/services.dart';

import 'desktop_platform.dart';

bool get supportsSystemTts => !isWindowsDesktop;

const windowsSystemTtsUnavailableMessage = 'Windows 版暂不支持系统朗读，请使用智能朗读';

void requireSystemTtsSupport() {
  if (!supportsSystemTts) {
    throw PlatformException(
      code: 'unsupported_platform',
      message: windowsSystemTtsUnavailableMessage,
    );
  }
}
