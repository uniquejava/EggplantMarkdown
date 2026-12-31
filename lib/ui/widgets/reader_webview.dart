import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;

import '../../domain/link_resolver.dart';
import '../../domain/models.dart';
import '../../services/local_asset_server.dart';
import '../../services/window_chrome.dart';
import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';

class ReaderWebView extends StatefulWidget {
  const ReaderWebView({super.key, required this.controller, this.topInset = 0});
  final ReaderController controller;

  /// Height of a toolbar overlaying the top of the web view. The page reserves
  /// it as padding so the view itself never resizes when the toolbar toggles.
  final double topInset;

  @override
  State<ReaderWebView> createState() => _ReaderWebViewState();
}

class _ReaderWebViewState extends State<ReaderWebView> implements ReaderBridge {
  ReaderController get reader => widget.controller;
  late final _server = LocalAssetServer(() => reader.fs);
  late final _web = WebViewController();
  final _windows = Platform.isWindows ? win.WebviewController() : null;
  final _commands = <(int, String)>[];
  bool _ready = false, _failed = false;
  int _rendered = -1;
  double _availableWidth = 0;
  Size _window = Size.zero;
  (double, double, double)? _layout;
  ReaderPreferences? _preferences;

  void _syncNativeWebViewBackground(bool isDark) {
    unawaited(WindowChrome.syncAppearance(isDark: isDark, expectWebView: true));
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final bg = isDark
          ? ReaderColors.dark.readerBg
          : ReaderColors.light.readerBg;
      unawaited(_web.setBackgroundColor(bg));
    }
  }

  @override
  void initState() {
    super.initState();
    reader.bridge = this;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncNativeWebViewBackground(reader.preferences.isDark);
    });
    _start();
  }

  Future<void> _start() async {
    try {
      await _server.start();
      if (!mounted) {
        await _server.close();
        return;
      }
      final readerUrl = _server.readerUrl.toString();
      final windows = _windows;
      if (windows != null) {
        await windows.initialize();
        if (!mounted) return;
        await windows.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.deny);
        await windows.setDefaultContextMenusEnabled(false);
        await windows.setZoomControlEnabled(false);
        // WebView2 runs document-created scripts on every navigation. Expose
        // the channel only to this instance's local reader page.
        await windows.addScriptToExecuteOnDocumentCreated('''
          if (window === top && location.href === ${jsonEncode(readerUrl)}) {
            window.EggplantChannel = {
              postMessage: message => window.chrome.webview.postMessage(message)
            };
            window.navigation?.addEventListener('navigate', e => {
              if (!e.hashChange && e.cancelable) e.preventDefault();
            });
          }
        ''');
        if (!mounted) return;
        windows.onLoadError.listen((_) => _fail());
        windows.url.listen((url) {
          if (url != 'about:blank' && url.split('#').first != readerUrl) {
            unawaited(windows.stop());
            _fail();
          }
        });
        windows.webMessage.listen((message) {
          if (message is String) _receive(message);
        });
        setState(() {});
        await windows.loadUrl(readerUrl);
        return;
      }
      await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await _web.setBackgroundColor(
          reader.preferences.isDark
              ? ReaderColors.dark.readerBg
              : ReaderColors.light.readerBg,
        );
      }
      await _web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final url = request.url;
            if (url == 'about:blank' ||
                url == readerUrl ||
                url.startsWith('$readerUrl?') ||
                url.startsWith('$readerUrl#')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _fail();
          },
        ),
      );
      await _web.addJavaScriptChannel(
        'EggplantChannel',
        onMessageReceived: (message) => _receive(message.message),
      );
      await _web.loadRequest(_server.readerUrl);
    } catch (error) {
      debugPrint('Reader WebView startup failed: $error');
      _fail();
    }
  }

  void _fail() {
    if (mounted) setState(() => _failed = true);
  }

  void _receive(String message) {
    if (!mounted || _failed) return;
    final data = jsonDecode(message) as Json;
    if (data['type'] == 'ready') {
      _ready = true;
      _rendered = -1;
      _syncNativeWebViewBackground(reader.preferences.isDark);
      _sync();
    } else if (data['revision'] == reader.revision) {
      reader.handleMessage(data);
    }
  }

  // Coalesce layout, appearance and document changes while the shell loads.
  void _sync() {
    if (!mounted || !_ready || reader.atHome || _availableWidth <= 0) return;
    final prefs = reader.preferences;
    final layout = (_window.width, _availableWidth, widget.topInset);
    final gutter = ReaderMetrics.gutter(_window, _availableWidth);
    final opts = <String, dynamic>{
      'theme': prefs.isDark ? 'dark' : 'light',
      'fontSize': prefs.effectiveFontSize(_window.width),
      'maxWidth': prefs.maxPageWidth(
        _window.width,
        gutter: gutter,
        isSource: reader.isSource,
      ),
      if (ReaderMetrics.windows) 'windows': true,
      'topInset': widget.topInset,
      'gutter': gutter,
    };
    if (_rendered != reader.revision) {
      _rendered = reader.revision;
      opts.addAll({
        'revision': _rendered,
        'restoreState': reader.history.current?.state?.toJson(),
      });
      if (reader.isSource) {
        opts.addAll({
          'code': reader.content,
          'fileName': reader.relPath,
          'language': sourceLanguage(reader.relPath),
        });
        _send('renderSourceCode', opts);
      } else {
        opts.addAll({
          'markdown': reader.content,
          'baseUrl': _server.mediaBase(reader.relPath).toString(),
          'targetAnchor': reader.targetAnchor,
        });
        _send('renderDocument', opts);
      }
    } else if (_layout != layout || _preferences != prefs) {
      if (_preferences?.isDark != prefs.isDark) {
        _syncNativeWebViewBackground(prefs.isDark);
      }
      opts['resized'] = _layout != layout;
      _send('setAppearance', opts);
    }
    _layout = layout;
    _preferences = prefs;
    for (final (revision, script) in _commands) {
      if (revision == _rendered) unawaited(_run(script));
    }
    _commands.clear();
  }

  void _send(String action, [Object? value]) {
    final script = 'window.EggplantBridge.$action(${jsonEncode(value)});';
    if (!_ready || _rendered != reader.revision) {
      _commands.add((reader.revision, script));
    } else {
      unawaited(_run(script));
    }
  }

  Future<Object?> _run(String script, {bool result = false}) async {
    if (_failed) return null;
    final windows = _windows;
    if (windows != null) {
      return windows.executeScript(
        'location.href.split("#")[0] === ${jsonEncode(_server.readerUrl.toString())} && $script',
      );
    }
    if (result) return _web.runJavaScriptReturningResult(script);
    await _web.runJavaScript(script);
    return null;
  }

  @override
  void find(String action, [String? query]) => _send(action, query);

  @override
  Future<bool> scrollToHeading(String id) async {
    if (!_ready || _rendered != reader.revision) {
      _send('scrollToHeading', id);
      return true;
    }
    return await _run(
          'window.EggplantBridge.scrollToHeading(${jsonEncode(id)})',
          result: true,
        ) ==
        true;
  }

  @override
  Future<ReadingState?> capture() async {
    if (!_ready || _rendered != reader.revision) return null;
    try {
      final raw = await _run(
        'JSON.stringify(window.EggplantBridge.captureReadingState())',
        result: true,
      );
      final decoded = jsonDecode(raw as String);
      // Android wraps the JSON string once more than WebKit.
      return ReadingState.fromJson(
        decoded is String ? jsonDecode(decoded) : decoded,
      );
    } catch (_) {
      return null; // The last debounced snapshot survives platform teardown.
    }
  }

  @override
  void dispose() {
    if (identical(reader.bridge, this)) reader.bridge = null;
    unawaited(_windows?.dispose());
    unawaited(_server.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final size = MediaQuery.sizeOf(context);
    _window = size;
    return ColoredBox(
      color: c.readerBg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _availableWidth = constraints.maxWidth;
          if (_failed) {
            return Center(
              child: Text(
                '阅读视图加载失败，请重新打开文档',
                style: TextStyle(color: c.danger),
              ),
            );
          }
          if (_rendered != reader.revision ||
              _layout != (_window.width, _availableWidth, widget.topInset) ||
              _preferences != reader.preferences) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
          }
          final windows = _windows;
          return windows == null
              ? WebViewWidget(controller: _web)
              : win.Webview(windows);
        },
      ),
    );
  }
}
