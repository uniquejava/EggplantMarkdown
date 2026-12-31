import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ui/theme/reader_theme.dart';

/// Bridges macOS frameless window chrome actions and native view appearance.
abstract final class WindowChrome {
  static const channel = MethodChannel('com.eggplant.markdown/window');
  static final ValueNotifier<bool> alwaysOnTop = ValueNotifier<bool>(false);

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  static Future<void> titleBarDoubleClick() async {
    if (!_supported) return;
    try {
      await channel.invokeMethod<void>('titleBarDoubleClick');
    } on MissingPluginException {
      // Widget tests without a native host ignore window chrome messages.
    } on PlatformException {
      // Best-effort native chrome action.
    }
  }

  static Future<void> setAlwaysOnTop(bool enabled) async {
    if (!_supported) return;
    alwaysOnTop.value = enabled;
    try {
      await channel.invokeMethod<void>('setAlwaysOnTop', enabled);
    } on MissingPluginException {
      // Widget tests without a native host ignore window level messages.
    } on PlatformException {
      // Best-effort native window level update.
    }
  }

  static Future<void> toggleAlwaysOnTop() => setAlwaysOnTop(!alwaysOnTop.value);

  static Future<void> syncAppearance({
    required bool isDark,
    bool expectWebView = false,
  }) async {
    if (!_supported) return;
    final colors = isDark ? ReaderColors.dark : ReaderColors.light;
    try {
      await channel.invokeMethod<void>('syncAppearance', {
        'isDark': isDark,
        'canvasColor': colors.canvasBg.toARGB32(),
        'readerColor': colors.readerBg.toARGB32(),
        if (expectWebView) 'expectWebView': true,
      });
    } on MissingPluginException {
      // Widget tests without a native host ignore native appearance sync.
    } on PlatformException {
      // Best-effort native appearance sync.
    }
  }
}
